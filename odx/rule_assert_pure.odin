package odx

import "core:fmt"
import "core:odin/tokenizer"
import "core:slice"
import "core:strings"

@(private = "file", rodata)
PURE_BUILTINS := [?]string {
    "len",
    "cap",
    "size_of",
    "align_of",
    "type_of",
    "min",
    "max",
    "abs",
    "clamp",
    "raw_data",
    "offset_of",
    "real",
    "imag",
    "jmag",
    "kmag",
    "conj",
    "complex",
    "quaternion",
    "swizzle",
    "typeid_of",
    "type_info_of",
    "count_ones",
    "count_zeros",
    "count_trailing_zeros",
    "count_leading_zeros",
    "reverse_bits",
    "byte_swap",
}

@(private = "file", rodata)
PURE_PREFIXES := [?]string{"is_", "has_", "can_", "valid_", "in_"}

@(private = "file", rodata)
PURE_QUALIFIED := [?]string {
    "slice.contains",
    "slice.equal",
    "strings.has_prefix",
    "strings.has_suffix",
    "strings.contains",
    "strings.equal_fold",
    "math.is_nan",
    "math.is_inf",
    "container_queue.len",
    "container_queue.cap",
    "container_queue.space",
    "runtime.card",
}

add_assert_findings :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
) {
    for &file in pkg.files {
        if !file.parsed || file.ir.degraded {
            continue
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        items := file.ir.items[:]
        for item, i in items {
            if !is_assert_call(sem, index, item) {
                continue
            }
            args := assert_args(items, u32(i))
            for call in args {
                if call.kind == .Call && may_change_state(sem, index, args, call) {
                    message := fmt.aprintf(
                        "`%s` calls `%s`, which may change state, so turning asserts off " +
                        "changes the program",
                        item.name,
                        call.name,
                        allocator = context.allocator,
                    )
                    _, _ = append(found, item_finding(file, call, .Assert_Pure, message))
                }
            }
            if tests_error_result(sem, index, args) {
                message := fmt.aprintf(
                    "`%s` tests an error result",
                    item.name,
                    allocator = context.allocator,
                )
                _, _ = append(found, item_finding(file, item, .Assert_On_Error, message))
            }
        }
    }
}

@(require_results)
item_finding :: proc(file: Source_File, item: IR_Item, rule: Rule, message: string) -> Finding {
    pos := tokenizer.Pos {
        offset = int(item.offset),
        line   = int(item.line),
    }
    line, col := source_position(file.ir.source, pos)
    return Finding{path = file.path, line = line, col = col, rule = rule, message = message}
}

@(require_results)
is_assert_call :: proc(sem: Semantics, file: u32, item: IR_Item) -> bool {
    if item.kind != .Call || item.in_assert != NO_OFFSET {
        return false
    }
    entity, resolved := resolve_item(sem, file, item)
    if !resolved || entity_kind(sem, entity) != .Procedure {
        return false
    }
    e := sem.entities[entity]
    return assert_proc_kind(e.pkg, e.name) == .Assert
}

@(require_results)
assert_args :: proc(items: []IR_Item, assert_at: u32) -> []IR_Item {
    assert(assert_at < u32(len(items)))
    end := assert_at + 1
    for end < u32(len(items)) && items[end].in_assert == items[assert_at].offset {
        end += 1
    }
    return items[assert_at + 1:end]
}

@(private = "file", require_results)
may_change_state :: proc(sem: Semantics, file: u32, args: []IR_Item, call: IR_Item) -> bool {
    entity, resolved := resolve_item(sem, file, call)
    if !resolved {
        return false
    }
    e := sem.entities[entity]
    exempt := false
    #partial switch e.kind {
    case .Type:
        exempt = true
    case .Builtin:
        exempt = slice.contains(PURE_BUILTINS[:], e.name) || strings.has_prefix(e.name, "type_")
    case .Procedure, .Group:
        exempt = has_pure_prefix(e.name) || is_pure_qualified(e)
    case:
    }
    return !exempt || passes_allocator(sem, file, args, call)
}

@(private = "file", require_results)
has_pure_prefix :: proc(name: string) -> bool {
    for prefix in PURE_PREFIXES {
        if strings.has_prefix(name, prefix) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
is_pure_qualified :: proc(e: Sem_Entity) -> bool {
    for qualified in PURE_QUALIFIED {
        dot := strings.index_byte(qualified, '.')
        if qualified[:dot] == e.pkg && qualified[dot + 1:] == e.name {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
passes_allocator :: proc(sem: Semantics, file: u32, args: []IR_Item, call: IR_Item) -> bool {
    end := call.offset + u32(len(call.text))
    for arg in args {
        if arg.kind != .Ident || arg.offset <= call.offset || arg.offset >= end {
            continue
        }
        entity, resolved := resolve_item(sem, file, arg)
        if !resolved {
            continue
        }
        #partial switch entity_kind(sem, entity) {
        case .Variable, .Parameter, .Field:
            type, found := entity_type(sem, entity)
            if strings.contains(sem.entities[entity].name, "allocator") ||
               found && strings.has_suffix(sem.types[type].text, "Allocator") {
                return true
            }
        case:
        }
    }
    return false
}
