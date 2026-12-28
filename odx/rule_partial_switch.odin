package odx

import "base:runtime"
import "core:fmt"
import "core:odin/ast"
import "core:strings"
import "core:unicode"

@(private = "file")
PARTIAL_INDEX_DEPTH_MAX :: 8
#assert(PARTIAL_INDEX_DEPTH_MAX > 0)

@(private = "file")
Partial_Type :: struct {
    is_union: bool,
    variants: []string,
    keys:     []string,
}

@(private = "file")
Partial_Scan :: struct {
    sem:     Semantics,
    sources: ^Source_Cache,
    prefix:  string,
    index:   map[string][dynamic]u32,
    indexed: bool,
    file:    u32,
    path:    string,
    tree:    ^ast.File,
    found:   ^[dynamic]Finding,
}

add_partial_switches :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
    sources: ^Source_Cache,
) {
    scan := Partial_Scan {
        sem     = sem,
        sources = sources,
        prefix  = fmt.aprintf("%s/", root, allocator = sources.allocator),
        index   = make(map[string][dynamic]u32, sources.allocator),
        found   = found,
    }
    for &file in pkg.files {
        if !file.parsed || is_test_file(file) {
            continue
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        tree := source_tree(sem, sources, index)
        if tree == nil {
            continue
        }
        scan.file = index
        scan.path = file.path
        scan.tree = tree
        visitor := ast.Visitor {
            visit = visit_partial_switch,
            data  = &scan,
        }
        for stmt in tree.decls {
            ast.walk(&visitor, stmt)
        }
    }
}

@(private = "file")
visit_partial_switch :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    scan := (^Partial_Scan)(v.data)
    #partial switch n in node.derived {
    case ^ast.Switch_Stmt:
        if n.partial {
            check_partial_switch(scan, n, n.cond, n.body, false)
        }
    case ^ast.Type_Switch_Stmt:
        if n.partial {
            check_partial_switch(scan, n, type_switch_subject(n), n.body, true)
        }
    }
    return v
}

@(private = "file", require_results)
type_switch_subject :: proc(n: ^ast.Type_Switch_Stmt) -> ^ast.Expr {
    assign, is_assign := n.tag.derived.(^ast.Assign_Stmt)
    if !is_assign || len(assign.rhs) != 1 {
        return nil
    }
    return assign.rhs[0]
}

@(private = "file")
check_partial_switch :: proc(
    scan: ^Partial_Scan,
    node: ^ast.Node,
    subject: ^ast.Expr,
    body: ^ast.Stmt,
    by_type: bool,
) {
    block, is_block := body.derived.(^ast.Block_Stmt)
    if !is_block || subject == nil || has_default_case(block) {
        return
    }
    text, typed := subject_type_text(scan, subject)
    if !typed {
        return
    }
    name := strings.trim_left(text, "^")
    declared, found := declared_variants(scan, name, block, by_type)
    if !found || declared.is_union != by_type {
        return
    }
    handled, exact := handled_variants(scan, block, declared)
    message := partial_switch_message(name, i32(len(declared.variants)), handled, exact)
    _, _ = append(
        scan.found,
        finding_at(scan.path, scan.tree.src, u32(node.pos.offset), .Partial_Switch, message),
    )
}

@(private = "file", require_results)
has_default_case :: proc(block: ^ast.Block_Stmt) -> bool {
    for stmt in block.stmts {
        clause, is_clause := stmt.derived.(^ast.Case_Clause)
        if is_clause && len(clause.list) == 0 {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
partial_switch_message :: proc(name: string, total, handled: i32, exact: bool) -> string {
    if !exact {
        return fmt.aprintf(
            "`#partial switch` on `%s` has no `case:` default, so a new variant is dropped",
            name,
            allocator = context.allocator,
        )
    }
    if handled == total {
        return fmt.aprintf(
            "`#partial switch` on `%s` handles all %d variants, so `#partial` hides a new one",
            name,
            total,
            allocator = context.allocator,
        )
    }
    return fmt.aprintf(
        "`#partial switch` on `%s` leaves out %d of %d variants and has no `case:` default",
        name,
        total - handled,
        total,
        allocator = context.allocator,
    )
}

@(private = "file", require_results)
subject_type_text :: proc(scan: ^Partial_Scan, expr: ^ast.Expr) -> (string, bool) {
    subject := ast.unparen_expr(expr)
    if deref, is_deref := subject.derived.(^ast.Deref_Expr); is_deref {
        subject = ast.unparen_expr(deref.expr)
    }
    indexed: i32
    for _ in 0 ..< PARTIAL_INDEX_DEPTH_MAX {
        index, is_index := subject.derived.(^ast.Index_Expr)
        if !is_index {
            break
        }
        subject = ast.unparen_expr(index.expr)
        indexed += 1
    }
    entity := NO_SEMANTIC
    resolved := false
    #partial switch e in subject.derived {
    case ^ast.Ident:
        entity, resolved = resolve_at(scan.sem, scan.file, u32(e.pos.offset))
    case ^ast.Selector_Expr:
        entity, resolved = resolve_at(scan.sem, scan.file, u32(e.field.pos.offset))
    case ^ast.Call_Expr:
        callee, found := resolve_at(scan.sem, scan.file, named_ident_offset(e))
        if !found || entity_kind(scan.sem, callee) != .Procedure {
            return "", false
        }
        results := proc_results(scan.sem, callee)
        if len(results) != 1 {
            return "", false
        }
        return element_after(results[0], indexed)
    }
    if !resolved {
        return "", false
    }
    type, typed := entity_type(scan.sem, entity)
    if !typed {
        return "", false
    }
    return element_after(scan.sem.types[type].text, indexed)
}

@(private = "file", require_results)
element_after :: proc(text: string, indexed: i32) -> (string, bool) {
    assert(indexed >= 0)
    element := text
    for _ in 0 ..< indexed {
        element = strings.trim_left(element, "^")
        open := strings.index_byte(element, '[')
        if open < 0 || !(open == 0 || element[:open] == "map") {
            return "", false
        }
        depth: i32
        close := -1
        for r, i in element[open:] {
            depth += i32(r == '[') - i32(r == ']')
            if depth == 0 {
                close = open + i
                break
            }
        }
        if close < 0 {
            return "", false
        }
        element = element[close + 1:]
    }
    return element, element != ""
}

@(private = "file", require_results)
declared_variants :: proc(
    scan: ^Partial_Scan,
    name: string,
    block: ^ast.Block_Stmt,
    by_type: bool,
) -> (
    Partial_Type,
    bool,
) {
    if !scan.indexed {
        index_partial_types(scan)
    }
    candidates, found := scan.index[name]
    if !found {
        return {}, false
    }
    assert(len(candidates) > 0)
    first := scan.sem.types[scan.sem.entities[candidates[0]].type].text
    survivors := candidates[:]
    for candidate in candidates {
        if scan.sem.types[scan.sem.entities[candidate].type].text != first {
            survivors = covering_candidates(scan, candidates[:], block, by_type)
            break
        }
    }
    if len(survivors) == 0 {
        return {}, false
    }
    chosen := scan.sem.types[scan.sem.entities[survivors[0]].type].text
    for candidate in survivors {
        e := scan.sem.entities[candidate]
        if !strings.has_prefix(scan.sem.files[e.file], scan.prefix) {
            return {}, false
        }
        if scan.sem.types[e.type].text != chosen {
            return {}, false
        }
    }
    declared := partial_type_of(scan, chosen)
    return declared, len(declared.variants) > 0
}

@(private = "file", require_results)
covering_candidates :: proc(
    scan: ^Partial_Scan,
    candidates: []u32,
    block: ^ast.Block_Stmt,
    by_type: bool,
) -> []u32 {
    kept := make([dynamic]u32, scan.sources.allocator)
    for candidate in candidates {
        declared := partial_type_of(scan, scan.sem.types[scan.sem.entities[candidate].type].text)
        _, exact := handled_variants(scan, block, declared)
        if exact && declared.is_union == by_type {
            _, _ = append(&kept, candidate)
        }
    }
    return kept[:]
}

@(private = "file", require_results)
partial_type_of :: proc(scan: ^Partial_Scan, text: string) -> Partial_Type {
    allocator := scan.sources.allocator
    declared := Partial_Type {
        is_union = strings.has_prefix(text, "union"),
        variants = split_variants(text, allocator),
    }
    declared.keys = make([]string, len(declared.variants), allocator)
    for variant, i in declared.variants {
        declared.keys[i] = variant_key(variant, allocator)
    }
    return declared
}

@(private = "file")
index_partial_types :: proc(scan: ^Partial_Scan) {
    scan.indexed = true
    for e, i in scan.sem.entities {
        if e.kind != .Type || e.type == NO_SEMANTIC || e.file == NO_SEMANTIC {
            continue
        }
        text := scan.sem.types[e.type].text
        if !strings.has_prefix(text, "enum ") && !strings.has_prefix(text, "union") {
            continue
        }
        list := scan.index[e.name]
        _, _ = append(&list, u32(i))
        scan.index[e.name] = list
    }
}

@(private = "file", require_results)
split_variants :: proc(text: string, allocator: runtime.Allocator) -> []string {
    open := strings.index_byte(text, '{')
    close := strings.last_index_byte(text, '}')
    if open < 0 || close <= open {
        return nil
    }
    assert(close > open)
    body := text[open + 1:close]
    out := make([dynamic]string, allocator)
    depth: i32
    start := 0
    for r, i in body {
        switch r {
        case '(', '[', '{':
            depth += 1
        case ')', ']', '}':
            depth -= 1
        case ',':
            if depth == 0 {
                _, _ = append(&out, strings.trim_space(body[start:i]))
                start = i + 1
            }
        }
    }
    _, _ = append(&out, strings.trim_space(body[start:]))
    return out[:]
}

@(private = "file", require_results)
variant_key :: proc(text: string, allocator: runtime.Allocator) -> string {
    b := strings.builder_make(allocator)
    ident_start := -1
    for r in text {
        switch {
        case r == ' ' || r == '\t' || r == '\n':
        case r == '.' && ident_start >= 0:
            _ = resize(&b.buf, ident_start)
            ident_start = -1
        case r == '_' || unicode.is_alpha(r) || unicode.is_digit(r):
            if ident_start < 0 {
                ident_start = strings.builder_len(b)
            }
            _, _ = strings.write_rune(&b, r)
        case:
            ident_start = -1
            _, _ = strings.write_rune(&b, r)
        }
    }
    return strings.to_string(b)
}

@(private = "file", require_results)
handled_variants :: proc(
    scan: ^Partial_Scan,
    block: ^ast.Block_Stmt,
    declared: Partial_Type,
) -> (
    count: i32,
    exact: bool,
) {
    allocator := scan.sources.allocator
    seen := make([]bool, len(declared.keys), allocator)
    exact = true
    for stmt in block.stmts {
        clause, is_clause := stmt.derived.(^ast.Case_Clause)
        if !is_clause {
            continue
        }
        for expr in clause.list {
            key := case_key(scan, expr, declared.is_union, allocator)
            if key == "nil" {
                continue
            }
            at, known := index_of_key(declared.keys, key)
            if !known {
                exact = false
            } else if !seen[at] {
                seen[at] = true
                count += 1
            }
        }
    }
    return count, exact
}

@(private = "file", require_results)
case_key :: proc(
    scan: ^Partial_Scan,
    expr: ^ast.Expr,
    is_union: bool,
    allocator: runtime.Allocator,
) -> string {
    if is_union {
        return variant_key(node_text(scan.tree, expr), allocator)
    }
    #partial switch e in expr.derived {
    case ^ast.Implicit_Selector_Expr:
        return e.field.name
    case ^ast.Selector_Expr:
        return e.field.name
    }
    return ""
}

@(private = "file", require_results)
index_of_key :: proc(keys: []string, key: string) -> (at: u32, found: bool) {
    for candidate, i in keys {
        if candidate == key {
            return u32(i), true
        }
    }
    return 0, false
}
