package odx

import "core:strings"
import "core:testing"

@(private = "file")
file_of_source :: proc(path, source: string) -> Source_File {
    tree, parse_error := parse_source(source, context.allocator)
    assert(parse_error == nil)
    return Source_File {
        path = path,
        parsed = true,
        findings = make([dynamic]Finding, context.allocator),
        ir = lower_file(tree, context.allocator),
    }
}

@(private = "file")
package_of_sources :: proc(sources: []string) -> Package {
    pkg := Package {
        dir   = "a",
        files = make([dynamic]Source_File, context.allocator),
    }
    for source, i in sources {
        path := strings.concatenate({"a/", string([]u8{u8('a' + i)}), ".odin"}, context.allocator)
        _, _ = append(
            &pkg.files,
            file_of_source(
                path,
                strings.concatenate({"package a\n\n", source, "\n"}, context.allocator),
            ),
        )
    }
    return pkg
}

@(private = "file")
size_findings :: proc(sources: ..string) -> [dynamic]Finding {
    found := make([dynamic]Finding, context.allocator)
    packages := []Package{package_of_sources(sources)}
    check_struct_size_asserts(packages)
    for f in packages[0].files {
        for finding in f.findings {
            _, _ = append(&found, finding)
        }
    }
    return found
}

@(private = "file")
Packed_Struct_Case :: struct {
    name:  string,
    decls: string,
    line:  u32,
    col:   u32,
    type:  string,
}

@(private = "file")
PACKED_STRUCT_CASES := [?]Packed_Struct_Case {
    {"a packed struct", "Header :: struct #packed {x: u8}", 3, 1, "Header"},
    {"a distinct struct", "Header :: distinct struct #packed {x: u8}", 3, 1, "Header"},
    {
        "the second name of a declaration",
        "é, Header :: 1, struct #packed {x: u8}",
        3,
        4,
        "Header",
    },
    {
        "an assert for another type",
        "Header :: struct #packed {x: u8}\n#assert(size_of(Other) == 1)",
        3,
        1,
        "Header",
    },
    {
        "an assert for a longer name",
        "Header :: struct #packed {x: u8}\n#assert(size_of(Header2) == 1)",
        3,
        1,
        "Header",
    },
    {
        "an assert for a qualified name",
        "Header :: struct #packed {x: u8}\n#assert(size_of(pkg.Header) == 1)",
        3,
        1,
        "Header",
    },
    {
        "a size_of suffix",
        "Header :: struct #packed {x: u8}\n#assert(my_size_of(Header) == 1)",
        3,
        1,
        "Header",
    },
    {
        "an assert in a proc",
        "Header :: struct #packed {x: u8}\nf :: proc() {\n    #assert(size_of(Header) == 1)\n}",
        3,
        1,
        "Header",
    },
}

@(test)
struct_size_assert_reports_a_packed_struct_with_no_assert :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    for c in PACKED_STRUCT_CASES {
        got := size_findings(c.decls)
        if !testing.expectf(t, len(got) == 1, "%s: got %v", c.name, got) {
            continue
        }
        message := strings.concatenate(
            {"packed struct `", c.type, "` has no assert on `size_of(", c.type, ")`"},
            context.temp_allocator,
        )
        testing.expectf(t, got[0].rule == .Struct_Size_Assert, "%s: rule %v", c.name, got[0].rule)
        testing.expectf(t, got[0].path == "a/a.odin", "%s: path %q", c.name, got[0].path)
        testing.expectf(
            t,
            u32(got[0].line) == c.line && u32(got[0].col) == c.col,
            "%s: at %d:%d",
            c.name,
            got[0].line,
            got[0].col,
        )
        testing.expectf(t, got[0].message == message, "%s: message %q", c.name, got[0].message)
    }
}

@(test)
struct_size_assert_accepts_a_package_that_pins_the_size :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    P :: "Header :: struct #packed {x: u8}\n"
    cases := []struct {
        name:  string,
        decls: string,
    } {
        {"an unpacked struct", "Header :: struct {x: u8}"},
        {"a raw union", "Header :: struct #raw_union {x: u8}"},
        {"a generic packed struct", "Header :: struct($T: typeid) #packed {x: T}"},
        {"a packed struct in a proc", "f :: proc() {\n    Header :: struct #packed {x: u8}\n}"},
        {"an assert", P + "#assert(size_of(Header) == 8)"},
        {"an assert with spaces in the parens", P + "#assert(size_of( Header ) == 8)"},
        {"an assert with a message", P + "#assert(size_of(Header) == 8, \"size\")"},
        {"an assert in a larger expression", P + "#assert(size_of(Header) == size_of(u32) * 4)"},
        {"an assert on the right", P + "#assert(8 == size_of(Header))"},
        {
            "an assert that bounds the size",
            P + "#assert(size_of(Header) <= 16 && size_of(Other) > 0)",
        },
    }
    for c in cases {
        got := size_findings(c.decls)
        testing.expectf(t, len(got) == 0, "%s: got %v", c.name, got)
    }
}

@(test)
struct_size_assert_reads_asserts_from_every_file_of_the_package :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    packed := "Header :: struct #packed {x: u8}"
    got := size_findings(packed, "#assert(size_of(Header) == 1)")
    testing.expectf(t, len(got) == 0, "got %v", got)
    got = size_findings(packed, "#assert(size_of(Other) == 1)")
    testing.expectf(t, len(got) == 1, "got %v", got)
    if len(got) == 1 {
        testing.expect_value(t, got[0].path, "a/a.odin")
    }
}

@(test)
struct_size_assert_reads_groups_per_package :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    packages := []Package {
        package_of_sources({"Header :: struct #packed {x: u8}"}),
        package_of_sources({"#assert(size_of(Header) == 1)"}),
    }
    packages[1].dir = "b"
    check_struct_size_asserts(packages)
    testing.expect_value(t, len(packages[0].files[0].findings), 1)
}

@(test)
struct_size_assert_skips_a_file_odx_could_not_read_whole_and_still_reads_its_asserts :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    pkg := package_of_sources(
        {"Header :: struct #packed {x: u8}", "#assert(size_of(Header) == 1)"},
    )
    pkg.files[0].ir.degraded = true
    packages := []Package{pkg}
    check_struct_size_asserts(packages)
    testing.expect_value(t, len(packages[0].files[0].findings), 0)
    packages[0].files[0].ir.degraded = false
    packages[0].files[1].ir.degraded = true
    check_struct_size_asserts(packages)
    testing.expect_value(t, len(packages[0].files[0].findings), 0)
}

@(test)
struct_size_assert_judges_a_packed_struct_and_its_assert_inside_a_when :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    pinned := "when A {\n    H :: struct #packed {x: u8}\n    #assert(size_of(H) == 1)\n}"
    testing.expect_value(t, len(size_findings(pinned)), 0)
    unpinned := "when A {\n} else {\n    H :: struct #packed {x: u8}\n}"
    testing.expect_value(t, len(size_findings(unpinned)), 1)
}
