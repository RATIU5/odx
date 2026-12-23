package odx

import "core:fmt"
import "core:slice"
import "core:strings"

@(private = "file", rodata)
SCRATCH_NAMES := [?]string{"temp", "arena", "scratch"}

@(private = "file", rodata)
OWNING_PREFIXES := [?]string{"$", "^", "[]", "[^]", "[dynamic]", "map["}

@(private = "file", rodata)
SCALAR_RESULTS := [?]string {
    "bool",
    "b8",
    "b16",
    "b32",
    "b64",
    "int",
    "uint",
    "uintptr",
    "i8",
    "i16",
    "i32",
    "i64",
    "i128",
    "u8",
    "u16",
    "u32",
    "u64",
    "u128",
    "f16",
    "f32",
    "f64",
    "rune",
    "byte",
    "typeid",
}

add_resource_findings :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    sem: Semantics,
    root: string,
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
            at, variadic_before, owns := allocating_call(sem, index, item, &params)
            if !owns {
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
               is_released(sem, index, items[i + 1:], item) {
                continue
            }
            message := fmt.aprintf(
                "`%s` holds memory from `%s` that nothing frees: " +
                "add `defer delete(%s)` or hand it off",
                item.name,
                item.text,
                item.name,
                allocator = context.allocator,
            )
            append(found, item_finding(file, item, .Resource_Defer, message))
        }
    }
}

@(private = "file", require_results)
allocating_call :: proc(
    sem: Semantics,
    file: u32,
    item: IR_Item,
    params: ^[dynamic]string,
) -> (
    at: int,
    variadic_before: bool,
    owns: bool,
) {
    entity, resolved := resolve_item(sem, file, item)
    if !resolved || entity_kind(sem, entity) != .Procedure {
        return 0, false, false
    }
    type, typed := entity_type(sem, entity)
    results := proc_results(sem, entity)
    if !typed || len(results) == 0 || !owns_memory(results[0]) {
        return 0, false, false
    }
    return allocator_param(sem.types[type].text, params)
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
    at: int,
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
    if variadic_before || at >= len(args) {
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
    for i := len(before) - 1; i >= 0 && before[i].owner == local.owner; i -= 1 {
        if before[i].kind == .Context_Allocator &&
           names_scratch(before[:i], before[i], before[i].text) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
is_released :: proc(sem: Semantics, file: u32, after: []IR_Item, local: IR_Item) -> bool {
    for item in after {
        if item.offset >= local.scope_end {
            break
        }
        if item.name != local.name || item.offset <= local.offset {
            continue
        }
        #partial switch item.kind {
        case .Defer_Ident, .Return_Ident, .Handoff_Ident:
            return true
        case .Passed_Ident:
            if keeps_argument(sem, file, item) {
                return true
            }
        }
    }
    return false
}

@(private = "file", require_results)
keeps_argument :: proc(sem: Semantics, file: u32, passed: IR_Item) -> bool {
    entity, resolved := resolve_item(sem, file, passed)
    if !resolved || entity_kind(sem, entity) != .Procedure {
        return true
    }
    results := proc_results(sem, entity)
    return len(results) > 0 && !slice.contains(SCALAR_RESULTS[:], results[0])
}
