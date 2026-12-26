package odx

import "core:fmt"
import "core:odin/ast"
import "core:odin/tokenizer"
import "core:strings"

@(private = "file")
TEMP_ROOT_DEPTH_MAX :: 64
#assert(TEMP_ROOT_DEPTH_MAX > 1)

@(private = "file")
Temp_Shared :: struct {
    sem:     Semantics,
    sources: ^Source_Cache,
    memo:    map[u32]bool,
    busy:    map[u32]struct{},
}

@(private = "file")
Temp_Scan :: struct {
    shared:  ^Temp_Shared,
    callee:  Callee,
    path:    string,
    locals:  map[string]string,
    found:   ^[dynamic]Finding,
    returns: u32,
    temps:   u32,
}

add_temp_escapes :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
    sources: ^Source_Cache,
) {
    shared := Temp_Shared {
        sem     = sem,
        sources = sources,
        memo    = make(map[u32]bool, sources.allocator),
        busy    = make(map[u32]struct{}, sources.allocator),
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
        scan := Temp_Scan {
            shared = &shared,
            callee = {file = index, tree = tree},
            path = file.path,
            found = found,
        }
        visitor := ast.Visitor {
            visit = visit_temp_decl,
            data  = &scan,
        }
        for stmt in tree.decls {
            ast.walk(&visitor, stmt)
        }
    }
}

@(private = "file")
visit_temp_decl :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    outer := (^Temp_Scan)(v.data)
    decl, is_decl := node.derived.(^ast.Value_Decl)
    if !is_decl {
        return v
    }
    for value in decl.values {
        lit, is_proc := value.derived.(^ast.Proc_Lit)
        if !is_proc || lit.body == nil {
            continue
        }
        scan := Temp_Scan {
            shared = outer.shared,
            callee = {file = outer.callee.file, tree = outer.callee.tree, lit = lit},
            path = outer.path,
            locals = make(map[string]string, context.temp_allocator),
            found = outer.found,
        }
        scan_temp_body(&scan)
    }
    return v
}

@(private = "file")
scan_temp_body :: proc(scan: ^Temp_Scan) {
    visitor := ast.Visitor {
        visit = visit_temp_body,
        data  = scan,
    }
    ast.walk(&visitor, scan.callee.lit.body)
}

@(private = "file")
visit_temp_body :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    scan := (^Temp_Scan)(v.data)
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        return nil
    case ^ast.Value_Decl:
        for value, i in n.values {
            origin, temp := temp_origin(scan, value)
            if i >= len(n.names) {
                continue
            }
            name := temp_text(scan.callee.tree, n.names[i])
            if temp {
                scan.locals[name] = origin
            } else {
                delete_key(&scan.locals, name)
            }
        }
    case ^ast.Assign_Stmt:
        if n.op.kind == .Eq {
            check_temp_assign(scan, n)
        }
    case ^ast.Return_Stmt:
        scan.returns += 1
        if len(n.results) > 0 {
            _, temp := temp_origin(scan, n.results[0])
            scan.temps += u32(temp)
        }
    case ^ast.Call_Expr:
        if scan.found != nil {
            check_temp_call(scan, n)
        }
    }
    return v
}

@(private = "file")
check_temp_assign :: proc(scan: ^Temp_Scan, n: ^ast.Assign_Stmt) {
    for target, i in n.lhs {
        origin, temp := temp_origin(scan, n.rhs[min(i, len(n.rhs) - 1)])
        ident, is_ident := target.derived.(^ast.Ident)
        local := is_ident && !is_global(scan, ident)
        if !temp {
            if local {
                delete_key(&scan.locals, ident.name)
            }
            continue
        }
        if local {
            scan.locals[ident.name] = origin
        } else if origin != "" && scan.found != nil && stores_beyond_proc(scan, target) {
            message := fmt.aprintf(
                "`%s` returns temp-allocator memory that this store keeps",
                origin,
                allocator = context.allocator,
            )
            _, _ = append(scan.found, temp_finding(scan, u32(target.pos.offset), message))
        }
    }
}

@(private = "file")
check_temp_call :: proc(scan: ^Temp_Scan, call: ^ast.Call_Expr) {
    entity, resolved := resolve_at(scan.shared.sem, scan.callee.file, named_ident_offset(call))
    if !resolved || entity_kind(scan.shared.sem, entity) != .Procedure {
        return
    }
    for arg, i in call.args {
        value, label := arg, ""
        if pair, named := arg.derived.(^ast.Field_Value); named {
            value, label = pair.value, temp_text(scan.callee.tree, pair.field)
        }
        origin, temp := temp_origin(scan, value)
        if !temp || origin == "" {
            continue
        }
        if !param_is_stored(scan.shared.sem, scan.shared.sources, entity, u32(i), label) {
            continue
        }
        message := fmt.aprintf(
            "`%s` returns temp-allocator memory that `%s` keeps",
            origin,
            temp_callee(call.expr),
            allocator = context.allocator,
        )
        _, _ = append(scan.found, temp_finding(scan, u32(value.pos.offset), message))
    }
}

@(private = "file", require_results)
temp_finding :: proc(scan: ^Temp_Scan, offset: u32, message: string) -> Finding {
    text := scan.callee.tree.src
    assert(offset < u32(len(text)))
    pos := tokenizer.Pos {
        offset = int(offset),
        line   = 1 + strings.count(text[:offset], "\n"),
    }
    line, col := source_position(text, pos)
    return Finding {
        path = scan.path,
        line = line,
        col = col,
        rule = .Temp_Escape,
        message = message,
    }
}

@(private = "file", require_results)
is_global :: proc(scan: ^Temp_Scan, ident: ^ast.Ident) -> bool {
    entity, found := resolve_at(scan.shared.sem, scan.callee.file, u32(ident.pos.offset))
    return found && scan.shared.sem.entities[entity].pkg != ""
}

@(private = "file", require_results)
stores_beyond_proc :: proc(scan: ^Temp_Scan, target: ^ast.Expr) -> bool {
    root := ast.unparen_expr(target)
    for _ in 0 ..< TEMP_ROOT_DEPTH_MAX {
        next: ^ast.Expr
        #partial switch e in root.derived {
        case ^ast.Selector_Expr:
            next = e.expr
        case ^ast.Index_Expr:
            next = e.expr
        case ^ast.Deref_Expr:
            next = e.expr
        }
        if next == nil {
            break
        }
        root = ast.unparen_expr(next)
    }
    ident, is_ident := root.derived.(^ast.Ident)
    if !is_ident {
        return false
    }
    if is_global(scan, ident) {
        return true
    }
    entity, found := resolve_at(scan.shared.sem, scan.callee.file, u32(ident.pos.offset))
    if !found {
        return false
    }
    type, typed := entity_type(scan.shared.sem, entity)
    if !typed {
        return false
    }
    text := scan.shared.sem.types[type].text
    if strings.has_prefix(text, "^") {
        return true
    }
    holds_caller_data :=
        strings.has_prefix(text, "[]") ||
        strings.has_prefix(text, "[dynamic]") ||
        strings.has_prefix(text, "map[")
    return holds_caller_data && entity_kind(scan.shared.sem, entity) == .Parameter
}

@(private = "file", require_results)
temp_origin :: proc(scan: ^Temp_Scan, expr: ^ast.Expr) -> (origin: string, temp: bool) {
    if expr == nil {
        return "", false
    }
    #partial switch e in ast.unparen_expr(expr).derived {
    case ^ast.Ident:
        origin, temp = scan.locals[e.name]
        return origin, temp
    case ^ast.Call_Expr:
        if is_temp_source(scan, e) {
            return "", true
        }
        entity, resolved := resolve_at(scan.shared.sem, scan.callee.file, named_ident_offset(e))
        if resolved && returns_temp(scan.shared, entity) {
            return temp_callee(e.expr), true
        }
    }
    return "", false
}

@(private = "file", require_results)
is_temp_source :: proc(scan: ^Temp_Scan, call: ^ast.Call_Expr) -> bool {
    if strings.has_prefix(temp_callee(call.expr), "tprint") {
        return true
    }
    for arg in call.args {
        if is_temp_allocator(arg) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
is_temp_allocator :: proc(arg: ^ast.Expr) -> bool {
    value := arg
    if pair, named := arg.derived.(^ast.Field_Value); named {
        value = pair.value
    }
    #partial switch e in ast.unparen_expr(value).derived {
    case ^ast.Selector_Expr:
        return e.field != nil && e.field.name == "temp_allocator"
    case ^ast.Ident:
        return e.name == "temp_allocator"
    }
    return false
}

@(private = "file", require_results)
returns_temp :: proc(shared: ^Temp_Shared, entity: u32) -> bool {
    if entity_kind(shared.sem, entity) != .Procedure {
        return false
    }
    if known, cached := shared.memo[entity]; cached {
        return known
    }
    if entity in shared.busy {
        return false
    }
    shared.busy[entity] = {}
    results := proc_results(shared.sem, entity)
    text_like := len(results) == 1 && is_text_result(results[0])
    callee, found := find_callee(shared.sem, shared.sources, entity)
    temp := false
    if text_like && found && callee.lit.body != nil {
        scan := Temp_Scan {
            shared = shared,
            callee = callee,
            locals = make(map[string]string, context.temp_allocator),
        }
        scan_temp_body(&scan)
        temp = scan.returns > 0 && scan.returns == scan.temps
    }
    delete_key(&shared.busy, entity)
    shared.memo[entity] = temp
    return temp
}

@(private = "file", require_results)
is_text_result :: proc(text: string) -> bool {
    return text == "string" || text == "cstring" || strings.has_prefix(text, "[]")
}

@(private = "file", require_results)
temp_text :: proc(tree: ^ast.File, node: ^ast.Node) -> string {
    if node == nil {
        return ""
    }
    return tree.src[node.pos.offset:node.end.offset]
}

@(private = "file", require_results)
temp_callee :: proc(callee: ^ast.Expr) -> string {
    if selector, is_selector := callee.derived.(^ast.Selector_Expr); is_selector {
        return selector.field.name if selector.field != nil else ""
    }
    ident, _ := callee.derived.(^ast.Ident)
    return ident.name if ident != nil else ""
}
