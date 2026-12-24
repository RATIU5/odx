package odx

import "core:odin/ast"
import "core:slice"

@(rodata)
CONVERSIONS := [?]string{"rawptr", "string", "cstring", "raw_data"}

@(private = "file")
Name_Search :: struct {
    name:  string,
    found: bool,
}

add_deferred :: proc(low: ^Lowering, ident: ^ast.Ident) {
    assert(low.defers > 0)
    assert(len(low.open) > 0)
    #reverse for node, i in low.open[:len(low.open) - 1] {
        call, is_call := node.derived.(^ast.Call_Expr)
        if !is_call {
            if !passes_value(low.open[:i + 1], low.open[i + 1]) {
                return
            }
            continue
        }
        child := low.open[i + 1]
        if child == call.expr {
            add_item(low, .Defer_Ident, ident, ident.name, "")
            return
        }
        if is_conversion(call) {
            continue
        }
        for arg, at in call.args {
            if child != arg {
                continue
            }
            label := ""
            if pair, named := arg.derived.(^ast.Field_Value); named {
                label = text_of(low.ir.source, pair.field)
            }
            add_item(low, .Defer_Ident, call, ident.name, label, u32(at))
        }
        return
    }
}

@(private = "file", require_results)
is_conversion :: proc(call: ^ast.Call_Expr) -> bool {
    callee := as_ident(call.expr)
    return callee != nil && len(call.args) == 1 && slice.contains(CONVERSIONS[:], callee.name)
}

@(private = "file", require_results)
passes_value :: proc(above: []^ast.Node, child: ^ast.Node) -> bool {
    #partial switch p in above[len(above) - 1].derived {
    case ^ast.Paren_Expr,
         ^ast.Deref_Expr,
         ^ast.Auto_Cast,
         ^ast.Comp_Lit,
         ^ast.Or_Return_Expr,
         ^ast.Or_Else_Expr:
        return true
    case ^ast.Unary_Expr:
        return p.op.kind == .And
    case ^ast.Selector_Expr:
        return child == p.expr
    case ^ast.Slice_Expr:
        return child == p.expr
    case ^ast.Type_Cast:
        return child == p.expr
    case ^ast.Field_Value:
        return child == p.value
    case ^ast.Ternary_If_Expr:
        return child != p.cond
    case ^ast.Ternary_When_Expr:
        return child != p.cond
    case ^ast.Index_Expr:
        return child == p.expr && is_addressed(above[:len(above) - 1])
    }
    return false
}

@(private = "file", require_results)
is_addressed :: proc(above: []^ast.Node) -> bool {
    #reverse for node in above {
        #partial switch p in node.derived {
        case ^ast.Paren_Expr, ^ast.Selector_Expr, ^ast.Index_Expr:
            continue
        case ^ast.Unary_Expr:
            return p.op.kind == .And
        }
        return false
    }
    return false
}

add_returned :: proc(low: ^Lowering, ident: ^ast.Ident) {
    keeper: ^ast.Call_Expr
    labels := false
    walk: #reverse for node, i in low.open {
        #partial switch n in node.derived {
        case ^ast.Call_Expr:
            if as_ident(n.expr) == ident {
                continue
            }
            if measures(n) {
                if i == len(low.open) - 2 {
                    return
                }
                continue
            }
            if copies(n) {
                return
            }
            keeper = n
        case ^ast.Binary_Expr:
            if keeper == nil && compares(n) {
                return
            }
        case ^ast.Index_Expr:
            if keeper == nil && !is_addressed(low.open[:i]) {
                return
            }
        case ^ast.Field_Value:
            labels ||= i + 1 < len(low.open) && low.open[i + 1] == n.field
        case ^ast.Return_Stmt:
            break walk
        }
    }
    if keeper == nil {
        add_item(low, .Return_Ident, ident, ident.name, "")
    } else if !labels {
        add_item(low, .Passed_Ident, keeper, ident.name, "")
    }
}

@(private = "file", require_results)
compares :: proc(n: ^ast.Binary_Expr) -> bool {
    #partial switch n.op.kind {
    case .Cmp_Eq, .Not_Eq, .Lt, .Gt, .Lt_Eq, .Gt_Eq, .Cmp_And, .Cmp_Or, .In, .Not_In:
        return true
    }
    return false
}

@(require_results)
measures :: proc(call: ^ast.Call_Expr) -> bool {
    callee := as_ident(call.expr)
    return callee != nil && (callee.name == "len" || callee.name == "cap")
}

add_assigned :: proc(low: ^Lowering, n: ^ast.Assign_Stmt) {
    for target, i in n.lhs {
        ident := as_ident(target)
        if ident == nil || ident.name == "_" || i >= len(n.rhs) {
            continue
        }
        if len(n.rhs) != len(n.lhs) && i > 0 {
            continue
        }
        call := unwrap_call(n.rhs[i])
        if call == nil {
            continue
        }
        scope_end, declared := declared_scope(low, ident.name, u32(n.pos.offset))
        if !declared {
            continue
        }
        flags: bit_set[IR_Item_Flag]
        direct := low.defers == 0 && low.scopes[len(low.scopes) - 1] == scope_end
        if direct && !names_ident(n.rhs, ident.name) {
            flags = {.Overwrites}
        }
        at := len(low.ir.items)
        add_local(low, ident.name, call, flags)
        low.ir.items[at].scope_end = scope_end
    }
}

@(private = "file", require_results)
declared_scope :: proc(low: ^Lowering, name: string, at: u32) -> (scope_end: u32, found: bool) {
    #reverse for item in low.ir.items {
        if item.owner != low.owner {
            break
        }
        matches := item.kind == .Declared && item.name == name && item.proc_depth == low.depth
        if matches && item.offset <= at && at < item.scope_end {
            return item.scope_end, true
        }
    }
    return NO_OFFSET, false
}

@(private = "file", require_results)
names_ident :: proc(exprs: []^ast.Expr, name: string) -> bool {
    search := Name_Search {
        name = name,
    }
    visitor := ast.Visitor {
        visit = find_name,
        data  = &search,
    }
    for expr in exprs {
        ast.walk(&visitor, expr)
    }
    return search.found
}

@(private = "file")
find_name :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    search := (^Name_Search)(v.data)
    if ident, is_ident := node.derived.(^ast.Ident); is_ident {
        search.found ||= ident.name == search.name
    }
    return v
}
