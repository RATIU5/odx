package odx

import "core:fmt"
import "core:slice"
import "core:strings"

@(private = "file", rodata)
SCRATCH_NAMES := [?]string{"temp", "arena", "scratch", "stack_allocator", "buddy_allocator"}

@(private = "file", rodata)
OWNING_PREFIXES := [?]string{"$", "^", "[]", "[^]", "[dynamic]", "map["}

@(private = "file", rodata)
VIEW_PACKAGES := [?]string{"strings", "bytes"}

@(private = "file", rodata)
COPIED_RESULTS := [?]string{"string", "cstring", "[]u8", "[]byte"}

@(private = "file")
Release :: enum u8 {
    Missing,
    Done,
    Not_Deferred,
}

@(private = "file", rodata)
SCALAR_RESULTS := [?]string{"bool", "b8", "b16", "b32", "b64", "rune", "byte", "typeid"}

add_resource_findings :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
    sources: ^Source_Cache,
) {
    params := make([dynamic]string, context.temp_allocator)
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
            if item.kind != .Local {
                continue
            }
            at, variadic_before, result := allocating_call(sem, index, item, &params)
            if result == "" {
                continue
            }
            allocator, supplied := allocator_arg(
                items[i + 1:][:item.arg_count],
                at,
                variadic_before,
            )
            if !supplied || is_caller_owned(allocator) {
                continue
            }
            if names_scratch(items[:i], item, allocator) ||
               installs_scratch_context(items[:i], item) ||
               freed_by_free_all(sem, index, items, u32(i), allocator) {
                continue
            }
            release := find_release(sem, sources, index, items, u32(i))
            if release != .Done {
                message := release_message(item, release)
                _, _ = append(found, item_finding(file, item, .Resource_Defer, message))
            }
        }
    }
}

@(private = "file", require_results)
release_message :: proc(local: IR_Item, release: Release) -> string {
    format := "`%s` holds memory from `%s` that nothing frees"
    if release == .Not_Deferred {
        format = "`%s` holds memory from `%s` that is freed without `defer`"
    }
    return fmt.aprintf(format, local.name, local.text, allocator = context.allocator)
}

@(private = "file", require_results)
allocating_call :: proc(
    sem: Semantics,
    file: u32,
    item: IR_Item,
    params: ^[dynamic]string,
) -> (
    at: u32,
    variadic_before: bool,
    result: string,
) {
    entity, resolved := resolve_item(sem, file, item)
    if !resolved || entity_kind(sem, entity) != .Procedure {
        return 0, false, ""
    }
    type, typed := entity_type(sem, entity)
    results := proc_results(sem, entity)
    if !typed || len(results) == 0 || !owns_memory(results[0]) {
        return 0, false, ""
    }
    found: bool
    at, variadic_before, found = allocator_param(sem.types[type].text, params)
    return at, variadic_before, results[0] if found else ""
}

@(private = "file", require_results)
owns_memory :: proc(result: string) -> bool {
    for prefix in OWNING_PREFIXES {
        if strings.has_prefix(result, prefix) {
            return true
        }
    }
    return(
        result == "string" ||
        result == "cstring" ||
        result == "rawptr" ||
        strings.has_suffix(result, "Builder") \
    )
}

@(private = "file", require_results)
allocator_arg :: proc(
    args: []IR_Item,
    at: u32,
    variadic_before: bool,
) -> (
    text: string,
    supplied: bool,
) {
    for arg in args {
        if arg.name == "allocator" {
            return arg.text, true
        }
    }
    if variadic_before || at >= u32(len(args)) {
        return "", false
    }
    return args[at].text, true
}

@(private = "file", require_results)
is_scratch :: proc(allocator: string) -> bool {
    lowered := strings.to_lower(allocator, context.temp_allocator)
    for name in SCRATCH_NAMES {
        if strings.contains(lowered, name) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
names_scratch :: proc(before: []IR_Item, at: IR_Item, allocator: string) -> bool {
    if is_scratch(allocator) {
        return true
    }
    #reverse for item in before {
        if item.kind != .Alias && item.kind != .Local {
            continue
        }
        if item.name == allocator && at.offset < item.scope_end {
            return is_scratch(item.text)
        }
    }
    return false
}

@(private = "file", require_results)
is_caller_owned :: proc(allocator: string) -> bool {
    if allocator == "context.allocator" || strings.contains_any(allocator, "()[]") {
        return false
    }
    last := allocator[strings.last_index_byte(allocator, '.') + 1:]
    return strings.has_suffix(last, "allocator")
}

@(private = "file", require_results)
installs_scratch_context :: proc(before: []IR_Item, local: IR_Item) -> bool {
    assert(local.kind == .Local)
    for i := len(before) - 1; i >= 0 && before[i].owner == local.owner; i -= 1 {
        if before[i].kind == .Context_Allocator &&
           local.offset < before[i].scope_end &&
           names_scratch(before[:i], before[i], before[i].text) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
freed_by_free_all :: proc(
    sem: Semantics,
    file: u32,
    items: []IR_Item,
    at: u32,
    allocator: string,
) -> bool {
    assert(at < u32(len(items)))
    local := items[at]
    first := at
    for first > 0 && items[first - 1].owner == local.owner {
        first -= 1
    }
    for i := first; i < u32(len(items)) && items[i].owner == local.owner; i += 1 {
        item := items[i]
        if item.kind != .Defer_Ident || item.name != allocator {
            continue
        }
        if item.block_start > local.offset || local.offset >= item.scope_end {
            continue
        }
        entity, resolved := resolve_item(sem, file, item)
        if !resolved {
            continue
        }
        if frees_all(sem.entities[entity]) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
frees_all :: proc(e: Sem_Entity) -> bool {
    return e.pkg == "mem" && e.name == "free_all" || e.pkg == "runtime" && e.name == "mem_free_all"
}

@(private = "file", require_results)
find_release :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    file: u32,
    items: []IR_Item,
    at: u32,
) -> Release {
    local := items[at]
    release := Release.Missing
    freed_in_defer := false
    names := make([dynamic]string, context.temp_allocator)
    _, _ = append(&names, local.name)
    stop := overwritten_at(items, at)
    for i := declared_at(items, at); i < stop; i += 1 {
        assert(i < u32(len(items)))
        item := items[i]
        if item.offset >= local.scope_end {
            break
        }
        if item.proc_depth != local.proc_depth || !slice.contains(names[:], item.name) {
            continue
        }
        if i < at && item.kind != .Defer_Ident || i > at && item.offset <= local.offset {
            continue
        }
        #partial switch item.kind {
        case .Handoff_Ident:
            return .Done
        case .Defer_Ident:
            covers := item.block_start <= local.offset && local.offset < item.scope_end
            if covers && releases_deferred(sem, sources, file, item) {
                return .Done
            }
        case .Return_Ident:
            if !names_field(sem, file, item) {
                return .Done
            }
        case .Passed_Ident:
            if !keeps_argument(sem, file, item) {
                continue
            }
            view, bound := view_local(sem, file, items[at + 1:], item)
            if !bound {
                return .Done
            }
            _, _ = append(&names, view)
        case .Sent_Ident:
            entity, resolved := resolve_item(sem, file, item)
            if !resolved {
                continue
            }
            if stores_argument(sem.entities[entity], item.arg_count) {
                return .Done
            }
            if entity_kind(sem, entity) != .Procedure {
                continue
            }
            direct := item.arg_count == 0 && frees(sem.entities[entity])
            if !direct && param_is_stored(sem, sources, entity, item.arg_count, item.text) {
                return .Done
            }
            if direct || param_is_deleted(sem, sources, entity, item.arg_count, item.text) {
                if .Deferred in item.flags {
                    freed_in_defer = true
                } else {
                    release = .Not_Deferred
                }
            }
        case:
        }
    }
    overwritten := stop < u32(len(items))
    freed := release == .Not_Deferred || freed_in_defer
    return .Done if overwritten && freed else release
}

@(private = "file", require_results)
declared_at :: proc(items: []IR_Item, at: u32) -> u32 {
    assert(at < u32(len(items)))
    local := items[at]
    for i := at; i > 0 && items[i - 1].owner == local.owner; i -= 1 {
        if items[i - 1].kind == .Declared && same_variable(items[i - 1], local) {
            return i - 1
        }
    }
    return at
}

@(private = "file", require_results)
overwritten_at :: proc(items: []IR_Item, at: u32) -> u32 {
    local := items[at]
    for i := at + 1; i < u32(len(items)) && items[i].owner == local.owner; i += 1 {
        item := items[i]
        if item.kind == .Local && .Overwrites in item.flags && same_variable(item, local) {
            return i
        }
    }
    return u32(len(items))
}

@(private = "file", require_results)
same_variable :: proc(a, b: IR_Item) -> bool {
    return a.name == b.name && a.proc_depth == b.proc_depth && a.scope_end == b.scope_end
}

@(private = "file", require_results)
releases_deferred :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    file: u32,
    use: IR_Item,
) -> bool {
    entity, resolved := resolve_item(sem, file, use)
    if !resolved {
        return true
    }
    #partial switch entity_kind(sem, entity) {
    case .Builtin:
        return false
    case .Procedure:
        if prints(sem.entities[entity]) {
            return false
        }
        if frees(sem.entities[entity]) {
            return use.arg_count == 0
        }
        return param_may_be_released(sem, sources, entity, use.arg_count, use.text)
    case:
    }
    return true
}

@(require_results)
prints :: proc(e: Sem_Entity) -> bool {
    return e.pkg == "fmt" && strings.contains(e.name, "print")
}

@(private = "file", require_results)
names_field :: proc(sem: Semantics, file: u32, use: IR_Item) -> bool {
    entity, resolved := resolve_item(sem, file, use)
    return resolved && entity_kind(sem, entity) == .Field
}

@(require_results)
frees :: proc(e: Sem_Entity) -> bool {
    if e.pkg != "runtime" && e.pkg != "mem" {
        return false
    }
    return strings.has_prefix(e.name, "delete") || e.name == "free" || e.name == "mem_free"
}

@(private = "file", require_results)
view_local :: proc(
    sem: Semantics,
    file: u32,
    after: []IR_Item,
    passed: IR_Item,
) -> (
    name: string,
    bound: bool,
) {
    entity, resolved := resolve_item(sem, file, passed)
    if !resolved {
        return "", false
    }
    e := sem.entities[entity]
    if !slice.contains(VIEW_PACKAGES[:], e.pkg) || !strings.has_prefix(e.name, "trim") {
        return "", false
    }
    for item in after {
        if item.kind == .Local && item.offset == passed.offset {
            return item.name, true
        }
    }
    return "", false
}

@(private = "file", require_results)
keeps_argument :: proc(sem: Semantics, file: u32, passed: IR_Item) -> bool {
    entity, resolved := resolve_item(sem, file, passed)
    if !resolved || entity_kind(sem, entity) != .Procedure {
        return true
    }
    results := proc_results(sem, entity)
    return(
        len(results) > 0 &&
        !is_value_result(sem, results[0]) &&
        !is_error_result(results[0]) &&
        !returns_copy(sem, entity, results) \
    )
}

@(private = "file", require_results)
is_value_result :: proc(sem: Semantics, result: string) -> bool {
    return is_value_type(result) || every_type_named(sem, result, is_value_type)
}

@(private = "file", require_results)
is_value_type :: proc(text: string) -> bool {
    return(
        slice.contains(SCALAR_RESULTS[:], text) ||
        is_number_type(text) ||
        is_enum_type(text) ||
        strings.has_prefix(text, "bit_set[") \
    )
}

@(private = "file", require_results)
returns_copy :: proc(sem: Semantics, entity: u32, results: []string) -> bool {
    assert(len(results) > 0)
    type, typed := entity_type(sem, entity)
    if !typed || !slice.contains(VIEW_PACKAGES[:], sem.entities[entity].pkg) {
        return false
    }
    may_return_input := len(results) > 1 && results[1] == "bool"
    if may_return_input || !slice.contains(COPIED_RESULTS[:], results[0]) {
        return false
    }
    params := make([dynamic]string, context.temp_allocator)
    _, _, takes_allocator := allocator_param(sem.types[type].text, &params)
    return takes_allocator
}
