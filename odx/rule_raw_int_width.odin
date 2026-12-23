package odx

import "core:fmt"
import "core:odin/ast"
import "core:strings"

Boundary_Cast :: struct {
    finding:       Finding,
    type:          string,
    label:         string,
    callee_offset: u32,
    arg:           u32,
    allowed:       bool,
}

check_raw_int_name :: proc(w: ^File_Walk, ident: ^ast.Ident, parent: ^ast.Node) {
    message, is_raw := raw_int_message(ident.name)
    if !is_raw || u32(ident.pos.offset) in w.boundary_casts || names_something(parent, ident) {
        return
    }
    report(w, .Raw_Int_Width, ident.pos, message)
}

defer_boundary_casts :: proc(w: ^File_Walk, call: ^ast.Call_Expr) {
    callee := named_ident_offset(call)
    if w.casts == nil || callee == NO_OFFSET {
        return
    }
    for arg, i in call.args {
        value, label := arg, ""
        if pair, is_pair := arg.derived.(^ast.Field_Value); is_pair {
            value = pair.value
            if name, is_name := pair.field.derived.(^ast.Ident); is_name {
                label = name.name
            }
        }
        type := cast_type_name(value)
        if type == nil {
            continue
        }
        message, is_raw := raw_int_message(type.name)
        if !is_raw {
            continue
        }
        _, _ = append(
            w.casts,
            Boundary_Cast {
                finding = walk_finding(w, .Raw_Int_Width, type.pos, message),
                type = type.name,
                label = label,
                callee_offset = callee,
                arg = u32(i),
            },
        )
        w.boundary_casts[u32(type.pos.offset)] = {}
    }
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
    entity, resolved := resolve_at(sem, file, c.callee_offset)
    if !resolved || entity_kind(sem, entity) != .Procedure {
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
is_odin_library :: proc(sem: Semantics, entity: u32, odin_root: string) -> bool {
    file := sem.entities[entity].file
    if odin_root == "" || file >= u32(len(sem.files)) {
        return false
    }
    path := sem.files[file]
    return(
        strings.has_prefix(path, fmt.tprintf("%s/core/", odin_root)) ||
        strings.has_prefix(path, fmt.tprintf("%s/base/", odin_root)) \
    )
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
