package odx

import "core:fmt"

add_allocator_findings :: proc(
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
        for item, at in file.ir.items {
            if item.kind != .Call {
                continue
            }
            entity, resolved := resolve_item(sem, index, item)
            if !resolved || entity_kind(sem, entity) != .Procedure {
                continue
            }
            type, typed := entity_type(sem, entity)
            if !typed || !proc_params(sem.types[type].text, &params) {
                continue
            }
            named := named_args(file.ir.items[at + 1:])
            positional := item.arg_count - u32(len(named))
            if !may_omit_allocator(params[:], positional) {
                continue
            }
            callee, known := find_callee(sem, sources, entity)
            fallback, omitted := omitted_allocator(params[:], callee, known, positional, named)
            if !omitted {
                continue
            }
            message := fmt.aprintf(
                "`%s` takes an allocator that this call leaves out, so it uses %s",
                item.name,
                fallback if fallback != "" else "context.allocator",
                allocator = context.allocator,
            )
            _, _ = append(found, item_finding(file, item, .Implicit_Allocator, message))
        }
    }
}

@(private = "file", require_results)
named_args :: proc(after: []IR_Item) -> []IR_Item {
    count := 0
    for count < len(after) && after[count].kind == .Named_Arg {
        count += 1
    }
    return after[:count]
}

@(private = "file", require_results)
may_omit_allocator :: proc(params: []string, positional: u32) -> bool {
    variadic_before := false
    for param, i in params {
        allocator, variadic := param_kind(param)
        if allocator && (variadic_before || u32(i) >= positional) {
            return true
        }
        variadic_before ||= variadic
    }
    return false
}

@(private = "file", require_results)
omitted_allocator :: proc(
    params: []string,
    callee: Callee,
    known: bool,
    positional: u32,
    named: []IR_Item,
) -> (
    fallback: string,
    omitted: bool,
) {
    variadic_before := false
    for param, i in params {
        allocator, variadic := param_kind(param)
        defer variadic_before ||= variadic
        if !allocator || !variadic_before && u32(i) < positional {
            continue
        }
        name, default_text := "allocator", ""
        if known {
            name, default_text = declared_param(callee, u32(i))
        }
        if known && default_text == "" || names_param(named, name) {
            continue
        }
        return default_text, true
    }
    return "", false
}

@(private = "file", require_results)
names_param :: proc(named: []IR_Item, name: string) -> bool {
    for arg in named {
        if arg.name == name {
            return true
        }
    }
    return false
}
