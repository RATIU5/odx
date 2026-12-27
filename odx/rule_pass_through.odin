package odx

import "base:runtime"
import "core:fmt"

// TODO-UPDATE-COMMENT: it now runs after the semantic passes, and `scratch` also holds the seams
// ---
// A proc group's members are known package-wide, so this runs once the package's files are loaded.
// `scratch` holds the sets of group members.
check_pass_through_procs :: proc(
    packages: []Package,
    scratch: runtime.Allocator,
    needed: map[Decl_Key]struct{} = nil,
) {
    for &pkg in packages {
        grouped := make(map[string]struct{}, 0, scratch)
        for file in pkg.files {
            for member in file.ir.members {
                if file.ir.decls[member.owner].kind == .Proc_Group {
                    grouped[member.name] = {}
                }
            }
        }
        seams := names_in_two_files(pkg, scratch)
        for &file in pkg.files {
            if !file.parsed || file.ir.degraded {
                continue
            }
            for d in file.ir.decls {
                callee, forwards := forwarded_callee(file.ir, d)
                if !forwards || d.name in grouped {
                    continue
                }
                per_platform := d.privacy != .File && d.name in seams
                if per_platform || (Decl_Key{file.path, d.name_offset}) in needed {
                    continue
                }
                message := fmt.aprintf(
                    "`%s` only forwards its parameters to `%s`",
                    d.name,
                    callee,
                    allocator = file.findings.allocator,
                )
                finding := Finding {
                    path    = file.path,
                    line    = d.first_line,
                    col     = d.col,
                    rule    = .Pass_Through_Proc,
                    message = message,
                }
                add_file_finding(&file, finding)
            }
        }
    }
}

@(private = "file", require_results)
names_in_two_files :: proc(pkg: Package, allocator: runtime.Allocator) -> map[string]struct{} {
    first := make(map[string]string, 0, allocator)
    twice := make(map[string]struct{}, 0, allocator)
    for file in pkg.files {
        for d in file.ir.decls {
            if d.kind != .Proc || d.parent != NO_DECL || d.privacy == .File {
                continue
            }
            if path, seen := first[d.name]; seen && path != file.path {
                twice[d.name] = {}
            } else {
                first[d.name] = file.path
            }
        }
    }
    return twice
}

add_needed_forwarders :: proc(
    needed: ^map[Decl_Key]struct{},
    owners: map[string]File_Owner,
    pkg: Package,
    sem: Semantics,
    root: string,
) {
    for file in pkg.files {
        if !file.parsed || file.ir.degraded {
            continue
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        called := make(map[u32]struct{}, len(file.ir.items), context.temp_allocator)
        for item in file.ir.items {
            if item.kind != .Call && item.kind != .Body_Call {
                continue
            }
            called[item.ident_offset] = {}
            entity, resolved := resolve_item(sem, index, item)
            if resolved && item.kind == .Body_Call && entity_kind(sem, entity) == .Type {
                assert(item.owner < u32(len(file.ir.decls)))
                needed[{file.path, file.ir.decls[item.owner].name_offset}] = {}
            }
        }
        for i := ref_index(sem, index, 0); i < u32(len(sem.refs)); i += 1 {
            ref := sem.refs[i]
            if ref.file != index {
                break
            }
            e := sem.entities[ref.entity]
            defines := e.file == index && e.offset == ref.offset
            if e.kind != .Procedure || e.file == NO_SEMANTIC || defines || ref.offset in called {
                continue
            }
            if owner, owned := owners[sem.files[e.file]]; owned {
                needed[{owner.path, e.offset}] = {}
            }
        }
    }
}

@(require_results)
forwarded_callee :: proc(ir: IR_File, d: IR_Decl) -> (callee: string, forwards: bool) {
    plain := d.kind == .Proc && d.has_body && d.parent == NO_DECL
    plain &&= !d.is_test && !d.has_require_results && !d.has_other_attribute
    plain &&= !d.is_generic && !d.has_convention && !d.has_directive
    if !plain || d.body_stmt_count != 1 {
        return
    }
    items := ir.items[d.first_item:d.first_item + d.item_count]
    call_at := -1
    for item, i in items {
        if item.kind == .Body_Call {
            call_at = i
        }
    }
    if call_at < 0 {
        return
    }
    callee = items[call_at].name
    if is_builtin_type(callee) {
        return "", false
    }
    assert(u64(items[call_at].arg_count) <= u64(len(items) - call_at - 1))
    args := items[call_at + 1:][:items[call_at].arg_count]
    root := callee_root(callee)
    forwarded := 0
    for item in items {
        if item.proc_depth != 0 {
            continue
        }
        #partial switch item.kind {
        case .Result:
            if item.name != "" {
                return "", false
            }
        case .Param:
            named := item.name != "" && item.name != root
            in_order := forwarded < len(args) && args[forwarded].name == item.name
            if !named || !in_order || item.flags != {} {
                return "", false
            }
            forwarded += 1
        case:
        }
    }
    return callee, forwarded > 0 && forwarded == len(args)
}

@(private = "file", require_results)
callee_root :: proc(callee: string) -> string {
    for i in 0 ..< len(callee) {
        switch callee[i] {
        case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '_', 0x80 ..= 0xff:
        case:
            return callee[:i]
        }
    }
    return callee
}

@(private = "file", require_results)
is_builtin_type :: proc(name: string) -> bool {
    switch name {
    case "bool", "b8", "b16", "b32", "b64":
        return true
    case "i8", "i16", "i32", "i64", "i128", "u8", "u16", "u32", "u64", "u128":
        return true
    case "int", "uint", "uintptr", "f16", "f32", "f64", "byte", "rune":
        return true
    case "i16le", "i16be", "i32le", "i32be", "i64le", "i64be", "i128le", "i128be":
        return true
    case "u16le", "u16be", "u32le", "u32be", "u64le", "u64be", "u128le", "u128be":
        return true
    case "f16le", "f16be", "f32le", "f32be", "f64le", "f64be":
        return true
    case "complex32", "complex64", "complex128":
        return true
    case "quaternion64", "quaternion128", "quaternion256":
        return true
    case "string", "cstring", "rawptr", "typeid", "any":
        return true
    }
    return false
}
