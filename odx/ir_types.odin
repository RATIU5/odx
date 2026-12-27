package odx

import "core:odin/ast"

@(require_results)
is_pointer_type :: proc(type: ^ast.Expr) -> bool {
    if type == nil {
        return false
    }
    #partial switch _ in type.derived {
    case ^ast.Pointer_Type, ^ast.Multi_Pointer_Type:
        return true
    }
    return false
}

@(require_results)
is_polymorphic_name :: proc(field: ^ast.Field) -> bool {
    if len(field.names) == 0 || field.names[0] == nil {
        return false
    }
    _, polymorphic := field.names[0].derived.(^ast.Poly_Type)
    return polymorphic
}

@(require_results)
strip_pointer :: proc(type: ^ast.Expr) -> ^ast.Expr {
    if type != nil {
        if pointer, is_pointer := type.derived.(^ast.Pointer_Type);
           is_pointer && pointer.elem != nil {
            return pointer.elem
        }
    }
    return type
}

IR_Range :: struct {
    from, to: u32,
}

add_callback_literal :: proc(low: ^Lowering, lit: ^ast.Proc_Lit) {
    assert(len(low.open) > 0)
    at := len(low.open) - 2
    if at < 0 {
        return
    }
    if _, named := low.open[at].derived.(^ast.Field_Value); named && at > 0 {
        at -= 1
    }
    call, is_call := low.open[at].derived.(^ast.Call_Expr)
    if is_call && call.expr != &lit.node {
        _, _ = append(&low.ir.callbacks, IR_Range{u32(lit.pos.offset), u32(lit.end.offset)})
    }
}
