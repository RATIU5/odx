package odx

import "base:runtime"
import "core:fmt"

// A proc group's members are known package-wide, so this runs once the package's files are loaded.
// `scratch` holds the sets of group members.
check_pass_through_procs :: proc(packages: []Package, scratch: runtime.Allocator) {
    for &pkg in packages {
        grouped := make(map[string]struct{}, 0, scratch)
        for file in pkg.files {
            for member in file.ir.members {
                if file.ir.decls[member.owner].kind == .Proc_Group {
                    grouped[member.name] = {}
                }
            }
        }
        for &file in pkg.files {
            if !file.parsed || file.ir.degraded {
                continue
            }
            for d in file.ir.decls {
                callee, forwards := forwarded_callee(file.ir, d)
                if !forwards || d.name in grouped {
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
                    line    = int(d.first_line),
                    col     = int(d.col),
                    rule    = .Pass_Through_Proc,
                    message = message,
                }
                append(&file.findings, finding)
            }
        }
    }
}

@(private = "file", require_results)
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
    assert(call_at + 1 + int(items[call_at].arg_count) <= len(items))
    args := items[call_at + 1:call_at + 1 + int(items[call_at].arg_count)]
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
