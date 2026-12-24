package odx

import "base:runtime"
import "core:odin/ast"
import "core:slice"
import "core:strings"

Assert_Kind :: enum u8 {
    None,
    Assert,
    Ensure,
    Static,
}

@(private = "file")
Assert_Proc :: struct {
    pkg:  string,
    name: string,
    kind: Assert_Kind,
}

@(private = "file", rodata)
ASSERT_PROCS := [?]Assert_Proc {
    {"runtime", "assert", .Assert},
    {"runtime", "assert_contextless", .Assert},
    {"runtime", "ensure", .Ensure},
    {"runtime", "ensure_contextless", .Ensure},
    {"fmt", "assertf", .Assert},
    {"fmt", "ensuref", .Ensure},
    {"log", "assert", .Assert},
    {"log", "assertf", .Assert},
    {"log", "ensure", .Ensure},
    {"log", "ensuref", .Ensure},
}

@(private = "file", rodata)
REAL_ASSERT_IMPORTS := [?]string{"base:runtime", "core:fmt", "core:log"}

Assert_Scope :: struct {
    imports:  []^ast.Stmt,
    shadowed: map[u32]struct{},
}

@(private = "file")
Binding :: struct {
    name:        string,
    proc_depth:  u32,
    is_constant: bool,
}

@(private = "file")
Open_Node :: struct {
    node: ^ast.Node,
    mark: u32,
}

@(private = "file")
Shadow_Walk :: struct {
    imports:       []^ast.Stmt,
    bound:         [dynamic]Binding,
    open:          [dynamic]Open_Node,
    proc_depth:    u32,
    shadowed:      map[u32]struct{},
    exported_only: bool,
}

@(require_results)
assert_proc_kind :: proc(pkg, name: string) -> Assert_Kind {
    for p in ASSERT_PROCS {
        if p.pkg == pkg && p.name == name {
            return p.kind
        }
    }
    return .None
}

@(require_results)
assert_callee_kind :: proc(scope: Assert_Scope, callee: ^ast.Expr) -> Assert_Kind {
    if callee == nil {
        return .None
    }
    #partial switch c in callee.derived {
    case ^ast.Basic_Directive:
        if c.name == "assert" {
            return .Static
        }
    case ^ast.Ident:
        if u32(c.pos.offset) not_in scope.shadowed {
            return assert_proc_kind("runtime", c.name)
        }
    case ^ast.Selector_Expr:
        base, is_ident := c.expr.derived.(^ast.Ident)
        if is_ident && c.field != nil && is_assert_name(c.field.name) {
            return assert_proc_kind(imported_package(scope.imports, base.name), c.field.name)
        }
    }
    return .None
}

@(private = "file", require_results)
is_assert_name :: proc(name: string) -> bool {
    for p in ASSERT_PROCS {
        if p.name == name {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
imported_package :: proc(decls: []^ast.Stmt, local: string) -> string {
    for decl in decls {
        import_decl, is_import := decl.derived.(^ast.Import_Decl)
        if !is_import {
            continue
        }
        path := strings.trim_right(strings.trim(import_decl.relpath.text, "\"`"), "/")
        name := unaliased_import_name(path)
        alias := import_decl.name.text if import_decl.name.kind == .Ident else name
        if alias == local {
            return name if slice.contains(REAL_ASSERT_IMPORTS[:], path) else ""
        }
    }
    return ""
}

add_package_assert_names :: proc(file: ^ast.File, names: ^[dynamic]string) {
    if is_private_file(file) {
        return
    }
    w := Shadow_Walk {
        imports       = file.decls[:],
        bound         = make([dynamic]Binding, context.allocator),
        exported_only = true,
    }
    defer delete(w.bound)
    bind_hoisted(&w, file.decls[:], true)
    for binding in w.bound {
        for p in ASSERT_PROCS {
            if p.pkg == "runtime" && p.name == binding.name {
                _, _ = append(names, p.name)
            }
        }
    }
}

@(require_results)
may_declare_assert :: proc(source: string) -> bool {
    for p in ASSERT_PROCS {
        if p.pkg != "runtime" {
            continue
        }
        rest := source
        for at := strings.index(rest, p.name); at >= 0; at = strings.index(rest, p.name) {
            rest = rest[at + len(p.name):]
            after := strings.trim_left_space(rest)
            is_loop_value := strings.has_prefix(after, "in ")
            if is_loop_value || (len(after) > 0 && (after[0] == ':' || after[0] == ',')) {
                return true
            }
        }
    }
    return false
}

@(require_results)
assert_scope :: proc(
    file: ^ast.File,
    package_names: []string,
    allocator: runtime.Allocator,
) -> Assert_Scope {
    scope := Assert_Scope {
        imports = file.decls[:],
    }
    if len(package_names) == 0 && !may_declare_assert(file.src) {
        return scope
    }
    w := Shadow_Walk {
        imports  = file.decls[:],
        bound    = make([dynamic]Binding, allocator),
        open     = make([dynamic]Open_Node, allocator),
        shadowed = make(map[u32]struct{}, allocator),
    }
    defer {
        delete(w.bound)
        delete(w.open)
    }
    for name in package_names {
        _, _ = append(&w.bound, Binding{name, 0, true})
    }
    bind_hoisted(&w, file.decls[:], true)
    visitor := ast.Visitor {
        visit = visit_shadow,
        data  = &w,
    }
    for decl in file.decls {
        ast.walk(&visitor, decl)
    }
    scope.shadowed = w.shadowed
    return scope
}

@(private = "file")
bind_hoisted :: proc(w: ^Shadow_Walk, stmts: []^ast.Stmt, is_file_scope: bool) {
    pending := make([dynamic]^ast.Stmt, context.temp_allocator)
    _, _ = append(&pending, ..stmts)
    for i := 0; i < len(pending); i += 1 {
        #partial switch n in pending[i].derived {
        case ^ast.Value_Decl:
            is_hidden := w.exported_only && is_file_private(n)
            if (is_file_scope || !n.is_mutable) && !is_hidden {
                bind_value_decl(w, n, true)
            }
        case ^ast.When_Stmt:
            append_block(&pending, n.body)
            append_block(&pending, n.else_stmt)
        case ^ast.Foreign_Block_Decl:
            append_block(&pending, n.body)
        }
    }
}

@(private = "file")
append_block :: proc(pending: ^[dynamic]^ast.Stmt, stmt: ^ast.Stmt) {
    if stmt == nil {
        return
    }
    #partial switch n in stmt.derived {
    case ^ast.Block_Stmt:
        _, _ = append(pending, ..n.stmts)
    case ^ast.When_Stmt:
        _, _ = append(pending, stmt)
    }
}

@(private = "file", require_results)
is_file_private :: proc(decl: ^ast.Value_Decl) -> bool {
    for attribute in decl.attributes {
        for elem in attribute.elems {
            field, is_field := elem.derived.(^ast.Field_Value)
            if !is_field {
                continue
            }
            key, is_ident := field.field.derived.(^ast.Ident)
            value, is_literal := field.value.derived.(^ast.Basic_Lit)
            if is_ident && is_literal && key.name == "private" && value.tok.text == `"file"` {
                return true
            }
        }
    }
    return false
}

@(private = "file")
bind_value_decl :: proc(w: ^Shadow_Walk, decl: ^ast.Value_Decl, is_constant: bool) {
    for name, i in decl.names {
        ident, is_ident := name.derived.(^ast.Ident)
        if !is_ident || assert_proc_kind("runtime", ident.name) == .None {
            continue
        }
        if i < len(decl.values) {
            _, is_selector := decl.values[i].derived.(^ast.Selector_Expr)
            imports := Assert_Scope {
                imports = w.imports,
            }
            if is_selector && assert_callee_kind(imports, decl.values[i]) != .None {
                continue
            }
        }
        _, _ = append(&w.bound, Binding{ident.name, w.proc_depth, is_constant})
    }
}

@(private = "file")
bind_fields :: proc(w: ^Shadow_Walk, list: ^ast.Field_List) {
    if list == nil {
        return
    }
    for field in list.list {
        bind_exprs(w, field.names)
    }
}

@(private = "file")
bind_exprs :: proc(w: ^Shadow_Walk, exprs: []^ast.Expr) {
    for expr in exprs {
        if expr == nil {
            continue
        }
        name := expr
        #partial switch n in expr.derived {
        case ^ast.Unary_Expr:
            name = n.expr
        case ^ast.Poly_Type:
            name = n.type
        }
        ident, is_ident := name.derived.(^ast.Ident)
        if is_ident && assert_proc_kind("runtime", ident.name) != .None {
            _, _ = append(&w.bound, Binding{ident.name, w.proc_depth, false})
        }
    }
}

@(private = "file", require_results)
is_transparent_block :: proc(open: []Open_Node) -> bool {
    if len(open) == 0 {
        return false
    }
    #partial switch _ in open[len(open) - 1].node.derived {
    case ^ast.When_Stmt, ^ast.Foreign_Block_Decl:
        return true
    }
    return false
}

@(private = "file")
visit_shadow :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    w := (^Shadow_Walk)(v.data)
    if node == nil {
        close_shadow_node(w)
        return nil
    }
    mark := u32(len(w.bound))
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        w.proc_depth += 1
        bind_fields(w, n.type.params)
        bind_fields(w, n.type.results)
    case ^ast.Block_Stmt:
        if !is_transparent_block(w.open[:]) {
            bind_hoisted(w, n.stmts, false)
        }
    case ^ast.Case_Clause:
        bind_hoisted(w, n.body, false)
    case ^ast.Range_Stmt:
        bind_exprs(w, n.vals)
    case ^ast.Unroll_Range_Stmt:
        bind_exprs(w, {n.val0, n.val1})
    case ^ast.Type_Switch_Stmt:
        if n.tag != nil {
            tag, is_assign := n.tag.derived.(^ast.Assign_Stmt)
            if is_assign {
                bind_exprs(w, tag.lhs)
            }
        }
    case ^ast.Ident:
        if is_bound(w, n.name) {
            w.shadowed[u32(n.pos.offset)] = {}
        }
    }
    _, _ = append(&w.open, Open_Node{node, mark})
    return v
}

@(private = "file")
close_shadow_node :: proc(w: ^Shadow_Walk) {
    closed := pop(&w.open)
    #partial switch n in closed.node.derived {
    case ^ast.Value_Decl:
        if n.is_mutable {
            bind_value_decl(w, n, false)
        }
    case ^ast.Proc_Lit:
        resize(&w.bound, int(closed.mark))
        w.proc_depth -= 1
    case ^ast.Block_Stmt:
        if !is_transparent_block(w.open[:]) {
            resize(&w.bound, int(closed.mark))
        }
    case ^ast.Case_Clause,
         ^ast.If_Stmt,
         ^ast.For_Stmt,
         ^ast.Switch_Stmt,
         ^ast.Range_Stmt,
         ^ast.Unroll_Range_Stmt,
         ^ast.Type_Switch_Stmt:
        resize(&w.bound, int(closed.mark))
    }
}

@(private = "file", require_results)
is_bound :: proc(w: ^Shadow_Walk, name: string) -> bool {
    for b in w.bound {
        if b.name == name && (b.is_constant || b.proc_depth == w.proc_depth) {
            return true
        }
    }
    return false
}
