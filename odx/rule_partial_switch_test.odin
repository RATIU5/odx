package odx

import "core:fmt"
import "core:testing"

@(private = "file")
PARTIAL_SOURCE :: `package fx

import "core:odin/tokenizer"

Kind :: enum u8 {
    A,
    B,
    C,
}

Shape :: union {
    int,
    f32,
    ^Kind,
}

Holder :: struct {
    kind: Kind,
}

make_kind :: proc() -> Kind {
    return .A
}

use :: proc(k: Kind, s: Shape, h: ^Holder, tk: tokenizer.Token_Kind, out: ^int) {
    #partial switch k {
    case .A:
        out^ = 1
    }
    #partial switch k {
    case .A:
        out^ = 1
    case:
        out^ = 2
    }
    #partial switch k {
    case .A, .B:
        out^ = 1
    case Kind.C:
        out^ = 2
    }
    #partial switch v in s {
    case int:
        out^ = v
    }
    #partial switch h.kind {
    case .B:
        out^ = 1
    }
    #partial switch make_kind() {
    case .C:
        out^ = 1
    }
    #partial switch tk {
    case .EOF:
        out^ = 1
    }
    switch k {
    case .A, .B, .C:
        out^ = 1
    }
    #partial switch k {
    case .A ..= .B:
        out^ = 1
    }
}

main :: proc() {
}
`

@(test)
a_partial_switch_on_a_user_enum_or_union_without_a_default_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = PARTIAL_SOURCE}})
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    sort_and_dedupe_findings(&result.findings)
    got := make([dynamic]string, context.allocator)
    for f in result.findings {
        if f.rule == .Partial_Switch {
            _, _ = append(&got, fmt.tprintf("%d:%d %s", f.line, f.col, f.message))
        }
    }
    want := []string {
        "26:14 `#partial switch` on `Kind` leaves out 2 of 3 variants and has no `case:` default",
        "36:14 `#partial switch` on `Kind` handles all 3 variants, so `#partial` hides a new one",
        "42:14 `#partial switch` on `Shape` leaves out 2 of 3 variants and has no `case:` default",
        "46:14 `#partial switch` on `Kind` leaves out 2 of 3 variants and has no `case:` default",
        "50:14 `#partial switch` on `Kind` leaves out 2 of 3 variants and has no `case:` default",
        "62:14 `#partial switch` on `Kind` has no `case:` default, so a new variant is dropped",
    }
    testing.expectf(t, len(got) == len(want), "got %v", got)
    for line, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], line)
        }
    }
}
