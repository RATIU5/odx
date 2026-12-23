package odx

import "core:strings"
import "core:testing"

@(private = "file")
assert_split_positions :: proc(src: string) -> [dynamic][2]int {
    file, parse_error := parse_source(src, context.allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    positions := make([dynamic][2]int, context.allocator)
    for f in findings {
        if f.rule == .Assert_Split {
            append(&positions, [2]int{f.line, f.col})
        }
    }
    return positions
}

@(test)
assert_split_reports_a_top_level_and_in_assert_or_ensure :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name: string,
        body: string,
        want: [][2]int,
    } {
        {"assert", "assert(a && b)", {{4, 5}}},
        {"ensure", "ensure(a && b)", {{4, 5}}},
        {"a chain fires once", "assert(a && b && c)", {{4, 5}}},
        {"parentheses are stripped", "assert((a && b))", {{4, 5}}},
        {"a message after the condition", `assert(a && b, "m")`, {{4, 5}}},
        {"a plain condition", "assert(a)", {}},
        {"an or", "assert(a || b)", {}},
        {"an and nested in a call", "assert(f(a && b))", {}},
        {"an and under an or", "assert(a || b && c)", {}},
        {"a selector callee", "x.assert(a && b)", {}},
        {"another callee", "check(a && b)", {}},
        {"no arguments", "assert()", {}},
    }
    for c in cases {
        src := strings.concatenate(
            {"package a\n\nf :: proc(a, b, c: bool) {\n    ", c.body, "\n}\n"},
        )
        got := assert_split_positions(src)
        testing.expectf(t, len(got) == len(c.want), "%s: got %v, want %v", c.name, got, c.want)
        if len(got) == len(c.want) {
            for want, i in c.want {
                testing.expectf(t, got[i] == want, "%s: got %v, want %v", c.name, got[i], want)
            }
        }
    }
}
