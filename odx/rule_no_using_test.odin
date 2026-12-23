package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
no_using_positions :: proc(source: string) -> [dynamic][2]u32 {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    positions := make([dynamic][2]u32, context.allocator)
    for f in findings {
        if f.rule == .No_Using {
            _, _ = append(&positions, [2]u32{f.line, f.col})
        }
    }
    return positions
}

@(test)
no_using_reports_using_on_a_field_or_parameter :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:   string,
        source: string,
        want:   [][2]u32,
    } {
        {"field", "S :: struct {\n    using a: A,\n}", {{4, 11}}},
        {
            "anonymous nested struct",
            "S :: struct {\n    b: struct {\n        using a: A,\n    },\n}",
            {{5, 15}},
        },
        {"param", "f :: proc(using a: A) {}", {{3, 17}}},
        {"blank name", "S :: struct {\n    using _: A,\n}", {{4, 11}}},
        {"proc type param", "P :: proc(using a: A)", {{3, 17}}},
        {"no using", "S :: struct {\n    a: A,\n}\n\nf :: proc(a: A) {}", {}},
    }
    for c in cases {
        source := strings.concatenate({"package a\n\n", c.source, "\n"}, context.temp_allocator)
        got := no_using_positions(source)
        testing.expectf(t, slice.equal(got[:], c.want), "%s: got %v, want %v", c.name, got, c.want)
    }
}
