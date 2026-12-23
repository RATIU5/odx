package odx

import "core:strings"

add_package_types :: proc(types: ^map[string]struct{}, ir: IR_File) {
    for d in ir.decls {
        nominal := d.kind == .Struct || d.kind == .Union || d.kind == .Enum || d.is_distinct
        if nominal && d.parent == NO_DECL && d.kind != .Var {
            types[d.name] = {}
        }
    }
}

@(require_results)
associated_type :: proc(
    ir: IR_File,
    d: IR_Decl,
    types: map[string]struct{},
) -> (
    name: string,
    associated: bool,
) {
    if d.kind != .Proc || d.parent != NO_DECL || d.param_count == 0 {
        return "", false
    }
    assert(d.first_item < u32(len(ir.items)))
    first := ir.items[d.first_item]
    if first.kind != .Param || .Variadic in first.flags || strings.has_prefix(first.name, "$") {
        return "", false
    }
    name = strings.trim_prefix(first.text, "^")
    if name not_in types {
        return "", false
    }
    return name, true
}
