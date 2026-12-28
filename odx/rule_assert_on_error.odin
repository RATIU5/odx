package odx

@(require_results)
tests_error_result :: proc(sem: Semantics, file: u32, args: []IR_Item) -> bool {
    for item in args {
        if .In_Condition not_in item.flags {
            continue
        }
        entity, resolved := resolve_item(sem, file, item)
        if !resolved {
            continue
        }
        #partial switch item.kind {
        case .Ident:
            #partial switch entity_kind(sem, entity) {
            case .Variable, .Parameter, .Field:
                type, found := entity_type(sem, entity)
                if found && is_error_result(sem.types[type].text) {
                    return true
                }
            case:
            }
        case .Call, .Branch_Call:
            for text in proc_results(sem, entity) {
                if is_error_result(text) {
                    return true
                }
            }
        case:
        }
    }
    return false
}
