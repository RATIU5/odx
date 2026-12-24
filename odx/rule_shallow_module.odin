package odx

import "base:runtime"
import "core:fmt"
import "core:strings"

SHALLOW_LIMIT :: 7
#assert(SHALLOW_LIMIT < max(u32))

Proc_Ref :: struct {
    path: string,
    name: string,
}

File_Owner :: struct {
    package_index: u32,
    path:          string,
}

@(require_results)
file_owners :: proc(
    packages: []Package,
    root: string,
    allocator: runtime.Allocator,
) -> map[string]File_Owner {
    owners := make(map[string]File_Owner, len(packages), allocator)
    for p, i in packages {
        for file in p.files {
            owner := File_Owner{u32(i), file.path}
            owners[fmt.aprintf("%s/%s", root, file.path, allocator = allocator)] = owner
            if file.link_target != "" {
                owners[file.link_target] = owner
            }
        }
    }
    return owners
}

add_shown_procs :: proc(
    shown: ^map[Proc_Ref]struct{},
    owners: map[string]File_Owner,
    packages: []Package,
    caller: u32,
    sem: Semantics,
    root: string,
    allocator: runtime.Allocator,
) {
    assert(caller < u32(len(packages)))
    for file in packages[caller].files {
        if !is_source_to_judge(file) {
            continue
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        for item in file.ir.items {
            if item.kind != .Call || file.ir.decls[item.owner].is_test {
                continue
            }
            entity, resolved := resolve_item(sem, index, item)
            if !resolved || entity_kind(sem, entity) != .Procedure {
                continue
            }
            e := sem.entities[entity]
            if e.file == NO_SEMANTIC {
                continue
            }
            owner, owned := owners[sem.files[e.file]]
            if owned && owner.package_index != caller {
                shown[{owner.path, strings.clone(e.name, allocator)}] = {}
            }
        }
    }
}

@(private = "file")
Shallow_Count :: struct {
    working: u32,
    shown:   u32,
    lone:    u32,
    by_type: map[string]u32,
}

check_shallow_module :: proc(
    found: ^[dynamic]Finding,
    pkg: ^Package,
    shown: map[Proc_Ref]struct{},
    scratch: runtime.Allocator,
) {
    count := count_shown(pkg^, shown, scratch)
    if count.shown <= SHALLOW_LIMIT || count.working - count.shown > count.shown {
        return
    }
    too_long := u32(len(count.by_type)) + count.lone > SHALLOW_LIMIT
    for _, procs in count.by_type {
        too_long ||= procs > SHALLOW_LIMIT
    }
    if !too_long {
        return
    }
    message := fmt.aprintf(
        "package `%s` is shallow: it shows %d of its %d procs",
        pkg.name,
        count.shown,
        count.working,
        allocator = context.allocator,
    )
    _, _ = append(found, package_finding(&pkg.files[0], .Shallow_Module, message))
}

@(private = "file", require_results)
count_shown :: proc(
    pkg: Package,
    shown: map[Proc_Ref]struct{},
    scratch: runtime.Allocator,
) -> (
    count: Shallow_Count,
) {
    types := make(map[string]struct{}, 0, scratch)
    for file in pkg.files {
        if file.parsed && !file.ir.degraded {
            add_package_types(&types, file.ir)
        }
    }
    count.by_type = make(map[string]u32, 0, scratch)
    counted := make(map[Proc_Ref]struct{}, 0, scratch)
    for file in pkg.files {
        if !is_source_to_judge(file) {
            continue
        }
        for d in file.ir.decls {
            if !is_working_proc(file.ir, d) || (Proc_Ref{file.path, d.name}) in counted {
                continue
            }
            counted[{file.path, d.name}] = {}
            count.working += 1
            if (Proc_Ref{file.path, d.name}) not_in shown {
                continue
            }
            count.shown += 1
            if type, associated := associated_type(file.ir, d, types); associated {
                count.by_type[type] += 1
            } else {
                count.lone += 1
            }
        }
    }
    assert(count.shown <= count.working)
    return
}

@(require_results)
is_source_to_judge :: proc(file: Source_File) -> bool {
    test_file := file.is_test || strings.has_suffix(file.path, "_test.odin")
    return file.parsed && !file.ir.degraded && !test_file
}

@(private = "file", require_results)
is_working_proc :: proc(ir: IR_File, d: IR_Decl) -> bool {
    if d.kind != .Proc || !d.has_body || d.parent != NO_DECL || d.is_test {
        return false
    }
    _, forwards := forwarded_callee(ir, d)
    return !forwards
}
