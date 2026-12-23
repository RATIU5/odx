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
