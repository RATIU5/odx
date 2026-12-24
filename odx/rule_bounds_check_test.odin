package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
no_type_assert_positions :: proc(source: string) -> [dynamic][2]u32 {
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
        if f.rule == .Bounds_Check_Directive && f.message == NO_TYPE_ASSERT_MESSAGE {
            _, _ = append(&positions, [2]u32{f.line, f.col})
        }
    }
    return positions
}

@(test)
no_type_assert_is_reported_on_a_statement_or_a_procedure :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:   string,
        source: string,
        want:   [][2]u32,
    } {
        {"block", "f :: proc(v: any) {\n    #no_type_assert {\n    }\n}", {{4, 21}}},
        {"if", "f :: proc(v: any) {\n    #no_type_assert if true {\n    }\n}", {{4, 21}}},
        {"file scope", "#no_type_assert x := v.(u32)", {{3, 17}}},
        {"procedure tag", "f :: proc(v: any) #no_type_assert {\n}", {{3, 6}}},
        {"tag after a result", "f :: proc() -> int #no_type_assert {\n}", {{3, 6}}},
        {"tag after where", "f :: proc($N: int) where N > 0 #no_type_assert {\n}", {{3, 6}}},
        {"check turned on", "f :: proc() {\n    #type_assert {\n    }\n}", {}},
        {"named in a comment", "f :: proc() /* #no_type_assert */ {\n}", {}},
        {"in the body only", "f :: proc() {\n    s := \"#no_type_assert\"\n}", {}},
    }
    for c in cases {
        source := strings.concatenate({"package a\n\n", c.source, "\n"}, context.temp_allocator)
        got := no_type_assert_positions(source)
        testing.expectf(t, slice.equal(got[:], c.want), "%s: got %v, want %v", c.name, got, c.want)
    }
}

@(test)
an_ignore_with_a_reason_suppresses_no_type_assert :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source :=
        "package a\n\n// odx:ignore bounds-check-directive the caller checked the type\n" +
        "#no_type_assert x := v.(u32)\n"
    tree, parse_error := parse_source(source, context.allocator)
    testing.expectf(t, parse_error == nil, "%v", parse_error)
    pkg := Package {
        files = make([dynamic]Source_File, context.allocator),
    }
    file := Source_File {
        path     = "a.odin",
        parsed   = true,
        resolved = true,
    }
    package_offset := i64(strings.index(source, "package a"))
    read_ignores(&file, source, tree, package_offset, context.allocator, context.allocator)
    _, _ = append(&pkg.files, file)
    findings := make([dynamic]Finding, context.allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(tree, "a.odin", &findings, &layout)
    result: Result
    for finding in findings {
        if finding.rule == .Bounds_Check_Directive {
            add_rule_finding(&result, &pkg, finding)
        }
    }
    packages := [1]Package{pkg}

    apply_ignores(packages[:], &result)

    testing.expect_value(t, result.ignored, 1)
    testing.expectf(t, len(result.findings) == 0, "%v", result.findings)
}
