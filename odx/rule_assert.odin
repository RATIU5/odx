package odx

import "core:odin/ast"
import "core:strings"

Assert_Kind :: enum u8 {
    None,
    Assert,
    Ensure,
    Static,
}

@(private = "file")
Assert_Proc :: struct {
    pkg:  string,
    name: string,
    kind: Assert_Kind,
}

@(private = "file", rodata)
ASSERT_PROCS := [?]Assert_Proc {
    {"runtime", "assert", .Assert},
    {"runtime", "assert_contextless", .Assert},
    {"runtime", "ensure", .Ensure},
    {"runtime", "ensure_contextless", .Ensure},
    {"fmt", "assertf", .Assert},
    {"fmt", "ensuref", .Ensure},
    {"log", "assert", .Assert},
    {"log", "assertf", .Assert},
    {"log", "ensure", .Ensure},
    {"log", "ensuref", .Ensure},
}

@(require_results)
assert_proc_kind :: proc(pkg, name: string) -> Assert_Kind {
    for p in ASSERT_PROCS {
        if p.pkg == pkg && p.name == name {
            return p.kind
        }
    }
    return .None
}

@(require_results)
assert_callee_kind :: proc(decls: []^ast.Stmt, callee: ^ast.Expr) -> Assert_Kind {
    if callee == nil {
        return .None
    }
    #partial switch c in callee.derived {
    case ^ast.Basic_Directive:
        if c.name == "assert" {
            return .Static
        }
    case ^ast.Ident:
        return assert_proc_kind("runtime", c.name)
    case ^ast.Selector_Expr:
        base, is_ident := c.expr.derived.(^ast.Ident)
        if is_ident && c.field != nil {
            return assert_proc_kind(imported_package(decls, base.name), c.field.name)
        }
    }
    return .None
}

@(private = "file", require_results)
imported_package :: proc(decls: []^ast.Stmt, local: string) -> string {
    for decl in decls {
        import_decl, is_import := decl.derived.(^ast.Import_Decl)
        if !is_import {
            continue
        }
        name := unaliased_import_name(strings.trim(import_decl.relpath.text, "\"`"))
        alias := import_decl.name.text if import_decl.name.kind == .Ident else name
        if alias == local {
            return name
        }
    }
    return local
}
