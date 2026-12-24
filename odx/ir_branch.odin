package odx

import "core:odin/ast"

add_branch_tests :: proc(low: ^Lowering, asserted: ^ast.Expr) {
    literal := as_ident(asserted)
    if literal == nil || literal.name != "false" {
        return
    }
    assert(low.assert_call != nil)
    at := len(low.open) - 2
    for at >= 0 && is_branch_wrapper(low.open[at]) {
        at -= 1
    }
    visitor := ast.Visitor {
        visit = visit_branch_test,
        data  = low,
    }
    for at >= 0 {
        branch, is_if := low.open[at].derived.(^ast.If_Stmt)
        if !is_if {
            return
        }
        ast.walk(&visitor, branch.cond)
        if at == 0 || !is_else_branch(low.open[at - 1], low.open[at]) {
            return
        }
        at -= 1
    }
}

@(private = "file", require_results)
is_branch_wrapper :: proc(node: ^ast.Node) -> bool {
    #partial switch _ in node.derived {
    case ^ast.Expr_Stmt, ^ast.Block_Stmt, ^ast.When_Stmt:
        return true
    }
    return false
}

@(private = "file", require_results)
is_else_branch :: proc(parent, child: ^ast.Node) -> bool {
    branch, is_if := parent.derived.(^ast.If_Stmt)
    return is_if && (^ast.Node)(branch.else_stmt) == child
}

@(private = "file")
visit_branch_test :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    low := (^Lowering)(v.data)
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        return nil
    case ^ast.Ident:
        add_item(low, .Ident, node, n.name, "", flags = {.In_Condition})
    case ^ast.Call_Expr:
        callee := text_of(low.ir.source, n.expr)
        add_item(low, .Branch_Call, node, callee, "", flags = {.In_Condition})
    }
    return v
}
