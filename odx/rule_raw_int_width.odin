package odx

import "core:fmt"
import "core:odin/ast"
import "core:strings"

Cast_Target :: enum u8 {
    Param,
    Field,
    Element,
    Array_Field,
    Bytes_View,
}

Boundary_Cast :: struct {
    finding:       Finding,
    type:          string,
    label:         string,
    target_offset: u32,
    arg:           u32,
    into:          Cast_Target,
    allowed:       bool,
}

check_raw_int_name :: proc(w: ^File_Walk, ident: ^ast.Ident, parent: ^ast.Node) {
    message, is_raw := raw_int_message(ident.name)
    if !is_raw || u32(ident.pos.offset) in w.boundary_casts || names_something(parent, ident) {
        return
    }
    if is_type_switch_case(w, parent, ident) || inside_allocator_proc(w) {
        return
    }
    report(w, .Raw_Int_Width, ident.pos, message)
}

@(private = "file", require_results)
inside_allocator_proc :: proc(w: ^File_Walk) -> bool {
    for ancestor in w.ancestors {
        lit, is_lit := ancestor.node.derived.(^ast.Proc_Lit)
        if is_lit && takes_allocator_mode(lit) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
takes_allocator_mode :: proc(lit: ^ast.Proc_Lit) -> bool {
    if lit.type == nil || lit.type.params == nil {
        return false
    }
    for param in lit.type.params.list {
        if param.type == nil {
            continue
        }
        #partial switch type in param.type.derived {
        case ^ast.Ident:
            if type.name == "Allocator_Mode" {
                return true
            }
        case ^ast.Selector_Expr:
            if type.field != nil && type.field.name == "Allocator_Mode" {
                return true
            }
        }
    }
    return false
}

defer_call_casts :: proc(w: ^File_Walk, call: ^ast.Call_Expr) {
    callee := named_ident_offset(call)
    for arg, i in call.args {
        value, label := arg, ""
        if pair, is_pair := arg.derived.(^ast.Field_Value); is_pair {
            value = pair.value
            if name, is_name := pair.field.derived.(^ast.Ident); is_name {
                label = name.name
            }
        }
        defer_cast(w, value, .Param, callee, u32(i), label)
    }
}

defer_literal_casts :: proc(w: ^File_Walk, lit: ^ast.Comp_Lit) {
    type_offset := NO_OFFSET
    if lit.type != nil {
        ident, is_ident := lit.type.derived.(^ast.Ident)
        type_offset = u32(ident.pos.offset) if is_ident else named_ident_offset(lit.type)
    }
    for elem, i in lit.elems {
        if pair, is_pair := elem.derived.(^ast.Field_Value); is_pair {
            if name, is_name := pair.field.derived.(^ast.Ident); is_name {
                defer_cast(w, pair.value, .Field, u32(name.pos.offset), u32(i))
            }
        } else {
            defer_cast(w, elem, .Element, type_offset, u32(i))
        }
    }
}

defer_assign_casts :: proc(w: ^File_Walk, stmt: ^ast.Assign_Stmt) {
    if stmt.op.kind != .Eq || len(stmt.lhs) != len(stmt.rhs) {
        return
    }
    for target, i in stmt.lhs {
        lhs := ast.unparen_expr(target)
        if index, is_index := lhs.derived.(^ast.Index_Expr); is_index {
            lhs = ast.unparen_expr(index.expr)
            defer_array_field_cast(w, lhs, stmt.rhs[i], u32(i))
            continue
        }
        selector, is_selector := lhs.derived.(^ast.Selector_Expr)
        if !is_selector || selector.field == nil {
            continue
        }
        at := u32(selector.field.pos.offset)
        lit, is_lit := ast.unparen_expr(stmt.rhs[i]).derived.(^ast.Comp_Lit)
        if !is_lit || lit.type != nil {
            defer_cast(w, stmt.rhs[i], .Field, at, u32(i))
            continue
        }
        for elem, j in lit.elems {
            defer_cast(w, elem, .Array_Field, at, u32(j))
        }
    }
}

@(private = "file")
defer_array_field_cast :: proc(w: ^File_Walk, array: ^ast.Expr, value: ^ast.Expr, at: u32) {
    selector, is_selector := array.derived.(^ast.Selector_Expr)
    if is_selector && selector.field != nil {
        defer_cast(w, value, .Array_Field, u32(selector.field.pos.offset), at)
    }
}

@(private = "file")
defer_cast :: proc(
    w: ^File_Walk,
    value: ^ast.Expr,
    into: Cast_Target,
    target_offset, arg: u32,
    label := "",
) {
    if w.casts == nil || target_offset == NO_OFFSET {
        return
    }
    type := cast_type_name(value)
    if type == nil {
        return
    }
    message, is_raw := raw_int_message(type.name)
    if !is_raw {
        return
    }
    _, _ = append(
        w.casts,
        Boundary_Cast {
            finding = walk_finding(w, .Raw_Int_Width, type.pos, message),
            type = type.name,
            label = label,
            target_offset = target_offset,
            arg = arg,
            into = into,
        },
    )
    w.boundary_casts[u32(type.pos.offset)] = {}
}

mark_allowed_casts :: proc(
    pkg: ^Package,
    sem: Semantics,
    root, odin_root: string,
    sources: ^Source_Cache,
) {
    params := make([dynamic]string, context.temp_allocator)
    for &file in pkg.files {
        if len(file.casts) == 0 {
            continue
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        for &c in file.casts {
            c.allowed ||= cast_is_allowed(sem, sources, index, c, odin_root, &params)
        }
    }
}

add_raw_int_casts :: proc(found: ^[dynamic]Finding, pkg: ^Package) {
    for file in pkg.files {
        for c in file.casts {
            if !c.allowed {
                _, _ = append(found, c.finding)
            }
        }
    }
}

add_raw_int_aliases :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
    sources: ^Source_Cache,
) {
    homes := make(map[u32]u32, context.temp_allocator)
    for file, i in pkg.files {
        if index, mapped := sem_file_index(sem, root, file); mapped {
            homes[index] = u32(i)
        }
    }
    for e, i in sem.entities {
        home, in_package := homes[e.file]
        if in_package && e.kind == .Type && is_unspelled_raw_alias(sem, sources, u32(i)) {
            finding := alias_finding(sem, sources, pkg.files[home].path, u32(i))
            _, _ = append(found, finding)
        }
    }
}

@(private = "file", require_results)
alias_finding :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    path: string,
    entity: u32,
) -> Finding {
    e := sem.entities[entity]
    assert(e.type != NO_SEMANTIC)
    text := source_text(sem, sources, e.file)
    message, _ := raw_int_message(sem.types[e.type].text)
    return finding_at(path, text, e.offset, .Raw_Int_Width, message)
}

@(private = "file", require_results)
is_unspelled_raw_alias :: proc(sem: Semantics, sources: ^Source_Cache, entity: u32) -> bool {
    e := sem.entities[entity]
    type, typed := entity_type(sem, entity)
    if !typed || strings.has_suffix(e.name, "_t") {
        return false
    }
    if _, is_raw := raw_int_message(sem.types[type].text); !is_raw {
        return false
    }
    tree := source_tree(sem, sources, e.file)
    if tree == nil || maps_c_types(tree) {
        return false
    }
    value := decl_value(tree, sources, sem.files[e.file], e.offset)
    if value == nil {
        return false
    }
    if _, copies_a_name := value.derived.(^ast.Ident); copies_a_name {
        return false
    }
    spelled := false
    visitor := ast.Visitor {
        visit = spells_raw_int,
        data  = &spelled,
    }
    ast.walk(&visitor, value)
    return !spelled
}

@(private = "file")
spells_raw_int :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    if ident, is_ident := node.derived.(^ast.Ident); is_ident {
        _, is_raw := raw_int_message(ident.name)
        (^bool)(v.data)^ ||= is_raw
    }
    return v
}

@(private = "file", require_results)
maps_c_types :: proc(tree: ^ast.File) -> bool {
    for stmt in tree.decls {
        #partial switch d in stmt.derived {
        case ^ast.Foreign_Block_Decl, ^ast.Foreign_Import_Decl:
            return true
        }
    }
    return false
}

@(private = "file", require_results)
raw_int_message :: proc(name: string) -> (string, bool) {
    switch name {
    case "int":
        return "`int` changes width with the target", true
    case "uint":
        return "`uint` changes width with the target", true
    case "uintptr":
        return "`uintptr` changes width with the target", true
    }
    return "", false
}

@(private = "file", require_results)
names_something :: proc(parent: ^ast.Node, node: ^ast.Node) -> bool {
    if parent == nil {
        return false
    }
    #partial switch p in parent.derived {
    case ^ast.Selector_Expr:
        return p.field == node
    case ^ast.Implicit_Selector_Expr:
        return true
    case ^ast.Field_Value:
        return p.field == node
    case ^ast.Field:
        return contains_node(p.names, node)
    case ^ast.Value_Decl:
        return contains_node(p.names, node)
    case ^ast.Enum_Type:
        return p.base_type != node
    case ^ast.Bit_Field_Field:
        return p.name == node
    case ^ast.Poly_Type:
        return p.type == node
    case ^ast.Type_Assertion:
        return p.type == node
    }
    return false
}

@(private = "file", require_results)
is_type_switch_case :: proc(w: ^File_Walk, parent, node: ^ast.Node) -> bool {
    if parent == nil || len(w.ancestors) < 3 {
        return false
    }
    clause, is_clause := parent.derived.(^ast.Case_Clause)
    if !is_clause || !contains_node(clause.list, node) {
        return false
    }
    _, is_type_switch := w.ancestors[len(w.ancestors) - 3].node.derived.(^ast.Type_Switch_Stmt)
    return is_type_switch
}

@(private = "file", require_results)
contains_node :: proc(exprs: []^ast.Expr, node: ^ast.Node) -> bool {
    for expr in exprs {
        if expr == node {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
cast_type_name :: proc(value: ^ast.Expr) -> ^ast.Ident {
    type: ^ast.Expr
    #partial switch n in ast.unparen_expr(value).derived {
    case ^ast.Call_Expr:
        if len(n.args) == 1 {
            type = n.expr
        }
    case ^ast.Type_Cast:
        if n.tok.kind == .Cast {
            type = n.type
        }
    }
    if type == nil {
        return nil
    }
    ident, _ := ast.unparen_expr(type).derived.(^ast.Ident)
    return ident
}

@(private = "file", require_results)
cast_is_allowed :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    file: u32,
    c: Boundary_Cast,
    odin_root: string,
    params: ^[dynamic]string,
) -> bool {
    entity, resolved := resolve_at(sem, file, c.target_offset)
    if !resolved {
        return false
    }
    if c.into == .Bytes_View {
        return has_string_type(sem, entity, c.arg == 1)
    }
    if c.into != .Param {
        return fills_library_field(sem, sources, entity, c, odin_root)
    }
    if entity_kind(sem, entity) != .Procedure {
        return false
    }
    type, typed := entity_type(sem, entity)
    if !typed || !proc_params(sem.types[type].text, params) {
        return false
    }
    callee, has_source := find_callee(sem, sources, entity)
    is_foreign := has_source && callee.lit.body == nil
    if !is_foreign && !is_odin_library(sem, entity, odin_root) {
        return false
    }
    at := c.arg
    if c.label != "" {
        if !has_source {
            return false
        }
        named: bool
        at, named = param_index(callee, c.label)
        if !named {
            return false
        }
    }
    for param, i in params {
        variadic := strings.has_prefix(strings.trim_prefix(param, "#c_vararg "), "..")
        if u32(i) == at || variadic && u32(i) < at {
            return param_type(param) == c.type
        }
    }
    return false
}

@(private = "file", require_results)
has_string_type :: proc(sem: Semantics, entity: u32, behind_pointer: bool) -> bool {
    type, typed := entity_type(sem, entity)
    return typed && sem.types[type].text == ("^string" if behind_pointer else "string")
}

@(private = "file", require_results)
fills_library_field :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    entity: u32,
    c: Boundary_Cast,
    odin_root: string,
) -> bool {
    if !is_odin_library(sem, entity, odin_root) &&
       !declared_under(sem, entity, odin_root, "vendor") {
        return false
    }
    target := sem.entities[entity]
    tree := source_tree(sem, sources, target.file)
    if tree == nil {
        return false
    }
    if c.into == .Element {
        return(
            target.kind == .Type &&
            element_declares(sources, sem.files[target.file], tree, target.offset, c.arg, c.type) \
        )
    }
    if c.into == .Array_Field {
        return target.kind == .Field && field_declares(tree, target.offset, c.type, true)
    }
    return target.kind == .Field && field_declares(tree, target.offset, c.type, false)
}

@(private = "file", require_results)
element_declares :: proc(
    sources: ^Source_Cache,
    path: string,
    tree: ^ast.File,
    offset, element: u32,
    type: string,
) -> bool {
    value := decl_value(tree, sources, path, offset)
    if value == nil {
        return false
    }
    record, is_struct := value.derived.(^ast.Struct_Type)
    if !is_struct || record.fields == nil {
        return false
    }
    index := element
    for field in record.fields.list {
        count := u32(len(field.names))
        if index < count {
            return is_type_named(field.type, type)
        }
        index -= count
    }
    return false
}

@(private = "file")
Field_Search :: struct {
    offset: u32,
    type:   string,
    array:  bool,
    found:  bool,
}

@(private = "file", require_results)
field_declares :: proc(tree: ^ast.File, offset: u32, type: string, array: bool) -> bool {
    search := Field_Search {
        offset = offset,
        type   = type,
        array  = array,
    }
    visitor := ast.Visitor {
        visit = find_field,
        data  = &search,
    }
    for stmt in tree.decls {
        ast.walk(&visitor, stmt)
    }
    return search.found
}

@(private = "file")
find_field :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    search := (^Field_Search)(v.data)
    field, is_field := node.derived.(^ast.Field)
    if !is_field || !declares_type(field.type, search) {
        return v
    }
    for name in field.names {
        search.found ||= u32(name.pos.offset) == search.offset
    }
    return v
}

@(private = "file", require_results)
declares_type :: proc(expr: ^ast.Expr, search: ^Field_Search) -> bool {
    if !search.array || expr == nil {
        return is_type_named(expr, search.type)
    }
    fixed, is_array := expr.derived.(^ast.Array_Type)
    if !is_array || fixed.len == nil {
        return false
    }
    _, is_inferred := fixed.len.derived.(^ast.Unary_Expr)
    return !is_inferred && is_type_named(fixed.elem, search.type)
}

@(private = "file", require_results)
is_type_named :: proc(expr: ^ast.Expr, name: string) -> bool {
    if expr == nil {
        return false
    }
    ident, is_ident := expr.derived.(^ast.Ident)
    return is_ident && ident.name == name
}

@(private = "file", require_results)
is_odin_library :: proc(sem: Semantics, entity: u32, odin_root: string) -> bool {
    return(
        declared_under(sem, entity, odin_root, "core") ||
        declared_under(sem, entity, odin_root, "base") \
    )
}

@(private = "file", require_results)
declared_under :: proc(sem: Semantics, entity: u32, odin_root, collection: string) -> bool {
    file := sem.entities[entity].file
    if odin_root == "" || file >= u32(len(sem.files)) {
        return false
    }
    return strings.has_prefix(sem.files[file], fmt.tprintf("%s/%s/", odin_root, collection))
}

@(private = "file", require_results)
param_type :: proc(param: string) -> string {
    type := param
    if colon := strings.index_byte(type, ':'); colon >= 0 {
        type = strings.trim_space(type[colon + 1:])
    }
    for strings.has_prefix(type, "#") {
        space := strings.index_byte(type, ' ')
        if space < 0 {
            break
        }
        type = type[space + 1:]
    }
    return strings.trim_prefix(type, "..")
}
