package odx

import "base:runtime"
import "core:fmt"

check_static_limits :: proc(packages: []Package, allocator: runtime.Allocator) {
    for &pkg in packages {
        constants := make(map[string]IR_Const, allocator)
        conditioned := make(map[string]bool, allocator)
        claimed := make(map[string]bool, allocator)
        for file in pkg.files {
            for c in file.ir.constants {
                constants[c.name] = c
            }
            for m in file.ir.mentions {
                if m.is_claimed {
                    claimed[m.name] = true
                } else if !is_shadowed(file.ir, m) {
                    conditioned[m.name] = true
                }
            }
        }
        for &file in pkg.files {
            if !file.parsed || file.ir.degraded {
                continue
            }
            for c in file.ir.constants {
                if c.name not_in conditioned || c.name in claimed || !is_number(constants, c) {
                    continue
                }
                message := fmt.aprintf(
                    "constant `%s` is used in a condition, so name it in an `assert` or `#assert`",
                    c.name,
                    allocator = file.findings.allocator,
                )
                finding := Finding {
                    path    = file.path,
                    line    = c.line,
                    col     = c.col,
                    rule    = .Static_Limits,
                    message = message,
                }
                add_file_finding(&file, finding)
            }
        }
    }
}

@(private = "file", require_results)
is_shadowed :: proc(ir: IR_File, m: IR_Mention) -> bool {
    d := ir.decls[m.owner]
    for item in ir.items[d.first_item:][:d.item_count] {
        if (item.kind == .Param || item.kind == .Declared) && item.name == m.name {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
is_number :: proc(constants: map[string]IR_Const, constant: IR_Const) -> bool {
    c := constant
    for _ in 0 ..< len(constants) {
        next, found := constants[c.ref]
        if c.is_number || !found {
            break
        }
        c = next
    }
    return c.is_number
}
