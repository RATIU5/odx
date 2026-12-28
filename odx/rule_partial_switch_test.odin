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

@(private = "file", require_results)
partial_switch_lines :: proc(t: ^testing.T, files: []Fixture_File) -> [dynamic]string {
    fx, _ := checked_fixture(t, files)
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
    return got
}

@(private = "file")
expect_partial_lines :: proc(t: ^testing.T, got: [dynamic]string, want: []string) {
    testing.expectf(t, len(got) == len(want), "got %v", got)
    for line, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], line)
        }
    }
}

@(test)
a_partial_switch_on_a_user_enum_or_union_without_a_default_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := partial_switch_lines(t, {{path = "main.odin", text = PARTIAL_SOURCE}})
    want := []string {
        "26:14 `#partial switch` on `Kind` leaves out 2 of 3 variants and has no `case:` default",
        "36:14 `#partial switch` on `Kind` handles all 3 variants, so `#partial` hides a new one",
        "42:14 `#partial switch` on `Shape` leaves out 2 of 3 variants and has no `case:` default",
        "46:14 `#partial switch` on `Kind` leaves out 2 of 3 variants and has no `case:` default",
        "50:14 `#partial switch` on `Kind` leaves out 2 of 3 variants and has no `case:` default",
        "62:14 `#partial switch` on `Kind` has no `case:` default, so a new variant is dropped",
    }
    expect_partial_lines(t, got, want)
}

@(private = "file")
SAME_NAME_SOURCE :: `package fx

import "lib"

Mode :: enum {
    Foo,
    Bar,
}

Both :: enum {
    X,
    Z,
}

use :: proc(a: lib.Mode, b: Mode, e: lib.Both, out: ^int) {
    #partial switch a {
    case .Off:
        out^ = 1
    }
    #partial switch b {
    case .Foo:
        out^ = 1
    }
    #partial switch e {
    case .X:
        out^ = 1
    }
}

main :: proc() {
}
`

@(private = "file")
SAME_NAME_LIB :: `package lib

Mode :: enum {
    Off,
    On,
}

Both :: enum {
    X,
    Y,
}
`

@(test)
two_types_with_one_name_are_told_apart_by_the_cases_and_a_tie_is_left_quiet :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    got := partial_switch_lines(
        t,
        {
            {path = "main.odin", text = SAME_NAME_SOURCE},
            {path = "lib/lib.odin", text = SAME_NAME_LIB},
        },
    )
    want := []string {
        "16:14 `#partial switch` on `Mode` leaves out 1 of 2 variants and has no `case:` default",
        "20:14 `#partial switch` on `Mode` leaves out 1 of 2 variants and has no `case:` default",
    }
    expect_partial_lines(t, got, want)
}

@(private = "file")
INDEX_SOURCE :: `package fx

Kind :: enum {
    A,
    B,
}

Shape :: union {
    int,
    f32,
}

Hold :: struct {
    kinds: [dynamic]Kind,
}

use :: proc(ks: []Kind, ss: [2]Shape, by: map[string]Kind, h: Hold, out: ^int) {
    #partial switch ks[0] {
    case .A:
        out^ = 1
    }
    #partial switch v in ss[1] {
    case int:
        out^ = v
    }
    #partial switch by["x"] {
    case .B:
        out^ = 1
    }
    #partial switch h.kinds[0] {
    case .A, .B:
        out^ = 1
    }
}

main :: proc() {
}
`

@(test)
a_partial_switch_on_an_indexed_element_is_checked_like_one_on_a_plain_value :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    got := partial_switch_lines(t, {{path = "main.odin", text = INDEX_SOURCE}})
    want := []string {
        "18:14 `#partial switch` on `Kind` leaves out 1 of 2 variants and has no `case:` default",
        "22:14 `#partial switch` on `Shape` leaves out 1 of 2 variants and has no `case:` default",
        "26:14 `#partial switch` on `Kind` leaves out 1 of 2 variants and has no `case:` default",
        "30:14 `#partial switch` on `Kind` handles all 2 variants, so `#partial` hides a new one",
    }
    expect_partial_lines(t, got, want)
}
