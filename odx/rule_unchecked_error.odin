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
    owners := file_owners(packages, root, keep)
    shown := make(map[Proc_Ref]struct{}, 0, keep)
    fields := field_facts(packages, keep)
    graph := tangle_graph(packages, keep)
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
            sources := Source_Cache {
                texts     = make(map[u32]string, virtual.arena_allocator(&arena)),
                trees     = make(map[u32]^ast.File, virtual.arena_allocator(&arena)),
                allocator = virtual.arena_allocator(&arena),
            }
            add_unchecked_errors(&found, &pkg, sem, root, &sources)
            add_assert_findings(&found, &pkg, sem, root)
            add_allocator_findings(&found, &pkg, sem, root, &sources)
            add_resource_findings(&found, &pkg, sem, root, &sources)
            add_shown_procs(&shown, owners, packages, u32(i), sem, root, keep)
            add_field_facts(&fields, owners, packages, u32(i), sem, root)
            add_tangle_edges(&graph, owners, pkg, sem, root)
            add_recursion_edges(&recursion, pkg, sem, root, virtual.arena_allocator(&arena))
            add_static_limit_refs(&limits, pkg, sem, root, virtual.arena_allocator(&arena))
            mark_allowed_casts(&pkg, sem, root, library, &sources)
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
add_unchecked_errors :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
    sources: ^Source_Cache,
) {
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
            if !resolved || entity_kind(sem, entity) != .Procedure {
                continue
            }
            rule, dropped := dropped_error_rule(sem, entity, sources)
            if !dropped {
                continue
            }
            pos := tokenizer.Pos {
                offset = int(item.offset),
                line   = int(item.line),
            }
            line, col := source_position(file.ir.source, pos)
            kind := "an allocator error" if rule == .Unchecked_Allocator_Error else "an error"
            finding := Finding {
                path    = file.path,
                line    = line,
                col     = col,
                rule    = rule,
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
    required, optional := false, false
    for text in proc_results(sem, entity) {
        if !is_error_result(text) {
            continue
        }
        if !strings.has_suffix(text, "Allocator_Error") {
            required = true
            continue
        }
        e := sem.entities[entity]
        if has_optional_allocator_error(source_text(sem, sources, e.file), e.offset) {
            optional = true
        } else {
            required = true
        }
    }
    if required && sem.entities[entity].pkg != "runtime" {
        return .Unchecked_Error, true
    }
    return .Unchecked_Allocator_Error, optional
}

SIGNATURE_CAP :: 600

@(require_results)
has_optional_allocator_error :: proc(source: string, offset: u32) -> bool {
    if u64(offset) >= u64(len(source)) {
        return false
    }
    head := source[offset:]
    head = head[:min(len(head), SIGNATURE_CAP)]
    end := body_brace(head)
    if dashes := strings.index(head[:end], "---"); dashes >= 0 {
        end = u32(dashes)
    }
    return strings.contains(head[:end], "#optional_allocator_error")
}

@(private = "file", require_results)
body_brace :: proc(head: string) -> u32 {
    depth := i32(0)
    quoted := false
    for i in 0 ..< len(head) {
        switch head[i] {
        case '"':
            quoted = !quoted
        case '(':
            depth += i32(!quoted)
        case ')':
            depth -= i32(!quoted)
        case '{':
            if depth == 0 && !quoted {
                return u32(i)
            }
        }
    }
    return u32(len(head))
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
