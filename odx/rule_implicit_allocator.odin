package odx

import "core:fmt"

add_allocator_findings :: proc(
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
        for item in file.ir.items {
            if item.kind != .Call || .Allocator_Named in item.flags {
                continue
            }
            entity, resolved := resolve_item(sem, index, item)
            if !resolved || entity_kind(sem, entity) != .Procedure {
                continue
            }
            type, typed := entity_type(sem, entity)
            if !typed {
                continue
            }
            at, variadic_before, takes := allocator_param(sem.types[type].text, &params)
            if !takes || !variadic_before && at < int(item.arg_count) {
                continue
            }
            message := fmt.aprintf(
                "`%s` takes an allocator that this call leaves out, so it uses context.allocator",
                item.name,
                allocator = context.allocator,
            )
            append(found, item_finding(file, item, .Implicit_Allocator, message))
        }
    }
}
