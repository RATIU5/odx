package odx

import "base:runtime"
import "core:fmt"
import "core:mem/virtual"
import "core:odin/ast"
import "core:odin/tokenizer"
import "core:strings"

add_semantic_findings :: proc(
    packages: []Package,
    result: ^Result,
    repo_root: string,
    odin_root: string = "",
) {
    arena: virtual.Arena
    arena_init_or_die(&arena)
    defer virtual.arena_destroy(&arena)
    root := real_root(repo_root, context.temp_allocator)
    library := "" if odin_root == "" else real_root(odin_root, context.temp_allocator)
    kept: virtual.Arena
    arena_init_or_die(&kept)
    defer virtual.arena_destroy(&kept)
    keep := virtual.arena_allocator(&kept)
    source_arena: virtual.Arena
    arena_init_or_die(&source_arena)
    defer virtual.arena_destroy(&source_arena)
    sources := new_source_cache(virtual.arena_allocator(&source_arena))
    owners := file_owners(packages, root, keep)
    shown := make(map[Proc_Ref]struct{}, 0, keep)
    fields := field_facts(packages, keep)
    graph := tangle_graph(packages, keep)
    needed := make(map[Decl_Key]struct{}, 0, keep)
    unused := unused_facts(keep)
    for &pkg, i in packages {
        found: [dynamic]Finding
        defer delete(found)
        recursion := recursion_graph(pkg, keep)
        limits := static_limit_facts(pkg, keep)
        for path, target in pkg.semantics {
            if path == "" {
                continue
            }
            sem, loaded := load_semantics(path, virtual.arena_allocator(&arena))
            if !loaded {
                wrote := "semantic data odx can't read"
                error := semantics_error(pkg.dir, target, wrote, context.allocator)
                _, _ = append(&result.errors, error)
                return
            }
            reset_source_cache_over(&sources, &source_arena, SOURCE_CACHE_BUDGET)
            add_unchecked_errors(&found, &pkg, sem, root, &sources)
            add_raw_int_aliases(&found, &pkg, sem, root, &sources)
            add_temp_escapes(&found, &pkg, sem, root, &sources)
            add_partial_switches(&found, &pkg, sem, root, &sources)
            add_unused_facts(&unused, owners, sem, keep)
            add_assert_findings(&found, &pkg, sem, root)
            add_allocator_findings(&found, &pkg, sem, root, &sources)
            add_resource_findings(&found, &pkg, sem, root, &sources)
            add_shown_procs(&shown, owners, packages, u32(i), sem, root, keep)
            add_field_facts(&fields, owners, packages, u32(i), sem, root)
            add_needed_forwarders(&needed, owners, pkg, sem, root)
            add_tangle_edges(&graph, owners, pkg, sem, root)
            add_recursion_edges(&recursion, pkg, sem, root, virtual.arena_allocator(&arena))
            add_static_limit_refs(&limits, pkg, sem, root, virtual.arena_allocator(&arena))
            mark_allowed_casts(&pkg, sem, root, library, &sources)
            mark_resolved(&pkg, sem, root)
            virtual.arena_free_all(&arena)
        }
        add_raw_int_casts(&found, &pkg)
        add_recursion_findings(&found, pkg, recursion, keep)
        add_static_limit_findings(&found, pkg, &limits)
        sort_and_dedupe_findings(&found)
        for finding in found {
            add_rule_finding(result, &pkg, finding)
        }
    }
    add_unused_proc_findings(packages, result, unused, keep)
    check_pass_through_procs(packages, keep, needed)
    add_shallow_findings(packages, result, shown, keep)
    tangles := find_tangles(graph, fields, keep)
    add_tangle_findings(packages, result, graph, tangles, keep)
    add_field_leak_findings(packages, result, fields, tangled_types(graph, tangles, keep), keep)
}

@(private = "file")
add_shallow_findings :: proc(
    packages: []Package,
    result: ^Result,
    shown: map[Proc_Ref]struct{},
    scratch: runtime.Allocator,
) {
    found := make([dynamic]Finding, scratch)
    for &pkg in packages {
        clear(&found)
        check_shallow_module(&found, &pkg, shown, scratch)
        for finding in found {
            add_rule_finding(result, &pkg, finding)
        }
    }
}

@(private = "file")
Drop :: struct {
    rule:    Rule,
    dropped: bool,
}

@(private = "file")
add_unchecked_errors :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
    sources: ^Source_Cache,
) {
    drops := make(map[u32]Drop, sources.allocator)
    for &file in pkg.files {
        if !file.parsed || file.ir.degraded {
            continue
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        for item in file.ir.items {
            if item.kind != .Call || .Statement not_in item.flags {
                continue
            }
            entity, resolved := resolve_item(sem, index, item)
            if !resolved {
                continue
            }
            #partial switch entity_kind(sem, entity) {
            case .Procedure, .Variable, .Parameter, .Field:
            case:
                continue
            }
            drop, known := drops[entity]
            if !known {
                drop.rule, drop.dropped = dropped_error_rule(sem, entity, sources)
                drops[entity] = drop
            }
            if !drop.dropped {
                continue
            }
            pos := tokenizer.Pos {
                offset = int(item.offset),
                line   = int(item.line),
            }
            line, col := source_position(file.ir.source, pos)
            kind := "an allocator error" if drop.rule == .Unchecked_Allocator_Error else "an error"
            if returns_lone_bool(sem, entity) {
                kind = "a `bool`"
            }
            finding := Finding {
                path    = file.path,
                line    = line,
                col     = col,
                rule    = drop.rule,
                message = fmt.aprintf(
                    "`%s` returns %s that this call drops",
                    item.name,
                    kind,
                    allocator = context.allocator,
                ),
            }
            _, _ = append(found, finding)
        }
    }
}

@(private = "file", require_results)
dropped_error_rule :: proc(
    sem: Semantics,
    entity: u32,
    sources: ^Source_Cache,
) -> (
    rule: Rule,
    dropped: bool,
) {
    if releases_memory(sem.entities[entity]) {
        return .Unchecked_Allocator_Error, false
    }
    required, optional := false, false
    for text in callee_results(sem, entity) {
        if !is_error_result(text) {
            continue
        }
        if !strings.has_suffix(text, "Allocator_Error") {
            required = true
            continue
        }
        callee, found := find_callee(sem, sources, entity)
        if found && .Optional_Allocator_Error in callee.lit.tags {
            optional = true
        } else {
            required = true
        }
    }
    lone_bool := returns_lone_bool(sem, entity) && is_status_proc(sem, sources, entity, 0)
    if (required || lone_bool) && sem.entities[entity].pkg != "runtime" {
        return .Unchecked_Error, true
    }
    return .Unchecked_Allocator_Error, optional
}

@(private = "file")
STATUS_DEPTH :: 3

#assert(STATUS_DEPTH > 0)

@(private = "file")
Return_Scan :: struct {
    sem:     Semantics,
    sources: ^Source_Cache,
    file:    u32,
    path:    string,
    depth:   u32,
    returns: u32,
    status:  bool,
}

@(private = "file", require_results)
is_status_proc :: proc(sem: Semantics, sources: ^Source_Cache, entity: u32, depth: u32) -> bool {
    assert(depth <= STATUS_DEPTH)
    if depth >= STATUS_DEPTH {
        return true
    }
    if is_predicate_name(sem.entities[entity].name) {
        return false
    }
    callee, found := find_callee(sem, sources, entity)
    if !found || callee.lit.body == nil {
        return true
    }
    return lit_signals_failure(sem, sources, callee, sem.files[callee.file], depth)
}

@(private = "file", require_results)
lit_signals_failure :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    callee: Callee,
    path: string,
    depth: u32,
) -> bool {
    if depth >= STATUS_DEPTH {
        return true
    }
    scan := Return_Scan {
        sem     = sem,
        sources = sources,
        file    = callee.file,
        path    = path,
        depth   = depth,
    }
    visitor := ast.Visitor {
        visit = scan_returns,
        data  = &scan,
    }
    ast.walk(&visitor, callee.lit.body)
    return scan.status || scan.returns == 0
}

@(private = "file")
PREDICATE_PREFIXES :: [?]string{"is_", "has_", "can_", "should_"}

@(private = "file", require_results)
is_predicate_name :: proc(name: string) -> bool {
    for prefix in PREDICATE_PREFIXES {
        if strings.has_prefix(name, prefix) {
            return true
        }
    }
    return name == "accept" || strings.has_suffix(name, "_accept")
}

@(private = "file")
scan_returns :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    scan := (^Return_Scan)(v.data)
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        return nil
    case ^ast.Or_Return_Expr:
        scan.status = true
    case ^ast.Assign_Stmt:
        scan.status ||= any_false(n.rhs) && assigns_names(n.lhs)
    case ^ast.Value_Decl:
        scan.status ||= any_false(n.values)
    case ^ast.Return_Stmt:
        scan.returns += 1
        scan.status ||= len(n.results) != 1 || returns_failure(scan, n.results[0])
    }
    return v
}

@(private = "file", require_results)
assigns_names :: proc(exprs: []^ast.Expr) -> bool {
    for expr in exprs {
        _, is_ident := expr.derived.(^ast.Ident)
        if !is_ident {
            return false
        }
    }
    return len(exprs) > 0
}

@(private = "file", require_results)
any_false :: proc(exprs: []^ast.Expr) -> bool {
    for expr in exprs {
        ident, is_ident := expr.derived.(^ast.Ident)
        if is_ident && ident.name == "false" {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
returns_failure :: proc(scan: ^Return_Scan, expr: ^ast.Expr) -> bool {
    ident, is_ident := expr.derived.(^ast.Ident)
    if is_ident {
        return ident.name == "false"
    }
    call, is_call := expr.derived.(^ast.Call_Expr)
    if !is_call {
        return false
    }
    offset: u32
    name: string
    #partial switch callee in call.expr.derived {
    case ^ast.Ident:
        offset = u32(callee.pos.offset)
        name = callee.name
    case ^ast.Selector_Expr:
        offset = u32(callee.field.pos.offset)
    case:
        return false
    }
    entity, resolved := resolve_at(scan.sem, scan.file, offset)
    if !resolved {
        return name == "" || sibling_signals_failure(scan, name)
    }
    kind := entity_kind(scan.sem, entity)
    if kind == .Group {
        return false
    }
    if kind != .Procedure {
        return true
    }
    return is_status_proc(scan.sem, scan.sources, entity, scan.depth + 1)
}

Sibling :: enum {
    Missing,
    Group,
    Procedure,
}

@(private = "file", require_results)
sibling_signals_failure :: proc(scan: ^Return_Scan, name: string) -> bool {
    callee, path, kind := find_sibling(scan.path, name, scan.sources)
    switch kind {
    case .Group:
        return false
    case .Procedure:
        if callee.lit.body == nil || callee.lit.type == nil {
            return true
        }
        return lit_signals_failure(scan.sem, scan.sources, callee, path, scan.depth + 1)
    case .Missing:
        return true
    }
    return true
}

@(private = "file", require_results)
find_sibling :: proc(from, name: string, sources: ^Source_Cache) -> (Callee, string, Sibling) {
    cut := strings.last_index_any(from, "/\\")
    dir := from[:cut] if cut > 0 else "."
    for path in sibling_files(dir, sources) {
        tree := source_tree_at(path, sources)
        if tree == nil {
            continue
        }
        for decl in tree.decls {
            value_decl, is_value := decl.derived.(^ast.Value_Decl)
            if !is_value || len(value_decl.names) != 1 || len(value_decl.values) != 1 {
                continue
            }
            ident, is_ident := value_decl.names[0].derived.(^ast.Ident)
            if !is_ident || ident.name != name {
                continue
            }
            #partial switch value in value_decl.values[0].derived {
            case ^ast.Proc_Lit:
                return {NO_SEMANTIC, tree, value}, path, .Procedure
            case ^ast.Proc_Group:
                return {}, "", .Group
            }
            return {}, "", .Missing
        }
    }
    return {}, "", .Missing
}

@(private = "file", require_results)
returns_lone_bool :: proc(sem: Semantics, entity: u32) -> bool {
    results := callee_results(sem, entity)
    return len(results) == 1 && results[0] == "bool" && sem.entities[entity].pkg != "testing"
}

@(private = "file", require_results)
releases_memory :: proc(e: Sem_Entity) -> bool {
    return e.pkg == "mem" && (frees(e) || strings.has_prefix(e.name, "free"))
}

@(private = "file", require_results)
callee_results :: proc(sem: Semantics, entity: u32) -> []string {
    type, typed := entity_type(sem, entity)
    if !typed {
        return nil
    }
    name := sem.types[type].text
    if strings.has_prefix(name, "proc(") || strings.has_prefix(name, "proc ") {
        return proc_results(sem, entity)
    }
    meaning := u32(NO_SEMANTIC)
    for e in sem.entities {
        if e.kind != .Type || e.name != name || e.type == NO_SEMANTIC {
            continue
        }
        if meaning != NO_SEMANTIC &&
           error_rank(type_results(sem, meaning)) != error_rank(type_results(sem, e.type)) {
            return nil
        }
        meaning = e.type
    }
    return nil if meaning == NO_SEMANTIC else type_results(sem, meaning)
}

@(private = "file", require_results)
error_rank :: proc(results: []string) -> (rank: u8) {
    for text in results {
        if is_error_result(text) {
            rank = max(rank, 1 if strings.has_suffix(text, "Allocator_Error") else 2)
        }
    }
    return rank
}

@(private = "file", rodata)
CONTAINER_PREFIXES := [?]string{"[", "^[", "map[", "bit_set[", "proc"}

@(require_results)
is_error_result :: proc(text: string) -> bool {
    for prefix in CONTAINER_PREFIXES {
        if strings.has_prefix(text, prefix) {
            return false
        }
    }
    return text == "Error" || strings.has_suffix(text, "_Error")
}
