package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
raw_int_positions :: proc(source: string) -> [dynamic][2]u32 {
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
        if f.rule == .Raw_Int_Width {
            _, _ = append(&positions, [2]u32{f.line, f.col})
        }
    }
    slice.sort_by(positions[:], proc(a, b: [2]u32) -> bool {
        return a.x < b.x || a.x == b.x && a.y < b.y
    })
    return positions
}

@(private = "file")
Position_Case :: struct {
    name:   string,
    source: string,
    want:   []([2]u32),
}

@(private = "file")
expect_positions :: proc(t: ^testing.T, cases: []Position_Case) {
    for c in cases {
        source := strings.concatenate({"package a\n\n", c.source, "\n"}, context.temp_allocator)
        got := raw_int_positions(source)
        testing.expectf(t, slice.equal(got[:], c.want), "%s: got %v, want %v", c.name, got, c.want)
    }
}

@(test)
raw_int_width_reports_every_written_position_once :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_positions(
        t,
        {
            {"struct field", "S :: struct {\n    a: int,\n}", {{4, 8}}},
            {"two names share a type", "S :: struct {\n    a, b: uint,\n}", {{4, 11}}},
            {"param", "f :: proc(a: uintptr) {}", {{3, 14}}},
            {"result", "f :: proc() -> int {\n    return 0\n}", {{3, 16}}},
            {"named result", "f :: proc() -> (n: uint) {\n    return\n}", {{3, 20}}},
            {"global decl", "x: int", {{3, 4}}},
            {"constant type", "x: uint : 1", {{3, 4}}},
            {"local decl", "f :: proc() {\n    x: int\n    _ = x\n}", {{4, 8}}},
            {"slice element", "x: []int", {{3, 6}}},
            {"dynamic array element", "x: [dynamic]uint", {{3, 13}}},
            {"array element", "x: [4]int", {{3, 7}}},
            {"map key and value", "x: map[int]uint", {{3, 8}, {3, 12}}},
            {"pointer", "x: ^uintptr", {{3, 5}}},
            {"multi pointer", "x: [^]int", {{3, 7}}},
            {"distinct", "Id :: distinct int", {{3, 16}}},
            {"alias", "Id :: uint", {{3, 7}}},
            {"enum backing", "E :: enum int {\n    A,\n}", {{3, 11}}},
            {"union variant", "U :: union {\n    int,\n    string,\n}", {{4, 5}}},
            {"bit set backing", "B :: bit_set[0 ..< 8;uint]", {{3, 22}}},
            {"bit field backing", "B :: bit_field uint {\n    a: u8 | 1,\n}", {{3, 16}}},
            {
                "value switch case",
                "f :: proc(t: typeid) {\n    switch t {\n    case int:\n    }\n}",
                {{5, 10}},
            },
            {
                "type switch case of a pointer or slice",
                "f :: proc(v: any) {\n    switch _ in v {\n    case ^int:\n" +
                "    case []uint:\n    }\n}",
                {{5, 11}, {6, 12}},
            },
            {
                "type switch case body",
                "f :: proc(v: any) {\n    switch _ in v {\n    case i64:\n        x: int\n    }\n}",
                {{6, 12}},
            },
            {"type assertion of a pointer", "f :: proc(v: any) {\n    _ = v.(^int)\n}", {{4, 13}}},
            {"size_of", "n :: size_of(int)", {{3, 14}}},
            {"max", "n :: max(uint)", {{3, 10}}},
            {"cast", "f :: proc(x: i64) {\n    _ = int(x)\n}", {{4, 9}}},
            {"cast keyword", "f :: proc(x: i64) {\n    _ = cast(int)x\n}", {{4, 14}}},
            {"transmute", "f :: proc(x: i64) {\n    _ = transmute(int)x\n}", {{4, 19}}},
            {"proc type", "P :: proc(a: int) -> uint", {{3, 14}, {3, 22}}},
            {"compound literal", "f :: proc() {\n    _ = []int{}\n}", {{4, 11}}},
            {"after a non-ASCII rune", "x: [len(\"é\")]int", {{3, 14}}},
        },
    )
}

@(test)
raw_int_width_skips_names_other_types_strings_and_comments :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_positions(
        t,
        {
            {"c types", "import \"core:c\"\n\nx: c.int\ny: c.uint\nz: c.uintptr_t", {}},
            {"sized types", "x: i32\ny: u64", {}},
            {"string and comment", "x :: \"int\"\n// uint\ny: u8 = 'i'", {}},
            {"field name", "S :: struct {\n    int: u8,\n}", {}},
            {"param name", "f :: proc(uint: u8) {}", {}},
            {"enum member", "E :: enum {\n    int,\n    uint = 2,\n}", {}},
            {"implicit selector", "E :: enum {\n    A,\n}\nx: E = .int", {}},
            {"selector field", "f :: proc(v: V) {\n    _ = v.int\n}", {}},
            {"literal field", "x := S{int = 1}", {}},
            {"named argument", "f :: proc() {\n    g(uint = 1)\n}", {}},
            {"bit field name", "B :: bit_field u8 {\n    int: u8 | 1,\n}", {}},
            {"type assertion", "f :: proc(v: any) {\n    _ = v.(int)\n}", {}},
            {
                "type switch case",
                "f :: proc(v: any) {\n    switch _ in v {\n    case int:\n    }\n}",
                {},
            },
            {
                "type switch case list",
                "f :: proc(v: any) {\n    switch _ in v {\n    case uint, uintptr:\n    }\n}",
                {},
            },
            {
                "checked type assertion",
                "f :: proc(v: any) {\n    _, _ = v.(uint)\n    _, _ = v.(uintptr)\n}",
                {},
            },
        },
    )
}

@(test)
raw_int_width_skips_foreign_blocks :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_positions(
        t,
        {
            {"foreign block", "foreign lib {\n    f :: proc(a: int) -> uint ---\n}", {}},
            {
                "foreign block under when",
                "when ODIN_OS == .Linux {\n    foreign lib {\n        x: int\n    }\n}",
                {},
            },
            {
                "beside a foreign block",
                "foreign lib {\n    f :: proc(a: int) ---\n}\n\nx: int",
                {{7, 4}},
            },
        },
    )
}

@(test)
raw_int_width_leaves_a_cast_passed_straight_to_a_call_to_the_semantic_pass :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package a

f :: proc(x: i64) {
    g(int(x))
    g((uint(x)))
    g(b = cast(uintptr)x)
    g(1 + int(x))
    g(transmute(int)x)
}
`
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    casts := make([dynamic]Boundary_Cast, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout, &casts)
    lines := make([dynamic]u32, context.temp_allocator)
    for f in findings {
        if f.rule == .Raw_Int_Width {
            _, _ = append(&lines, f.line)
        }
    }
    testing.expectf(t, slice.equal(lines[:], []u32{7, 8}), "got %v", lines)
    got := make([dynamic]string, context.temp_allocator)
    for c in casts {
        _, _ = append(
            &got,
            strings.concatenate(
                {c.type, " ", c.label, " ", c.finding.decl.? or_else "?"},
                context.temp_allocator,
            ),
        )
    }
    want := []string{"int  f", "uint  f", "uintptr b f"}
    testing.expectf(t, slice.equal(got[:], want), "got %v", got)
}

@(private = "file")
BOUNDARY_SOURCE :: `package fx

import "core:fmt"
import "core:os"
import "core:sys/posix"

foreign import lib "system:c"

foreign lib {
    odx_one :: proc "c" (x: int) ---
    odx_two :: proc "c" (x: uint, y: uintptr) ---
    odx_many :: proc "c" (#c_vararg xs: ..int) ---
}

own :: proc(x: int) {}

main :: proc() {
    n: i64 = 3
    odx_one(int(n))
    odx_one(x = cast(int)n)
    odx_two(y = uintptr(n), x = (uint(n)))
    odx_many(int(n), int(n))
    _ = posix.read(0, nil, uint(n))
    _ = make([]u8, int(n))
    _ = make([dynamic]u8, 0, int(n))
    own(int(n))
    later := odx_one
    later(int(n))
    fmt.println(int(n))
    _ = max(int(n), 1)
    _ = i32(int(n))
    os.exit(int(n))
}
`

@(private = "file")
checked_raw_int_lines :: proc(t: ^testing.T, source: string) -> [dynamic]u32 {
    fx, _ := checked_fixture(t, {{path = "main.odin", text = source}})
    odin, _, version_error := read_odin_version()
    testing.expect_value(t, version_error, nil)
    odin_root := read_odin_root(odin, context.temp_allocator)
    pkg := package_in(fx, ".")
    testing.expect(t, !pkg.muted, "the package is muted")
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root, odin_root.path)
    for file in pkg.files {
        _, _ = append(&result.findings, ..file.findings[:])
    }
    sort_and_dedupe_findings(&result.findings)
    lines := make([dynamic]u32, context.temp_allocator)
    for f in result.findings {
        if f.rule == .Raw_Int_Width {
            _, _ = append(&lines, f.line)
        }
    }
    return lines
}

@(test)
raw_int_width_allows_a_cast_into_a_foreign_or_core_parameter_of_that_type :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, BOUNDARY_SOURCE)
    testing.expectf(t, slice.equal(lines[:], []u32{15, 26, 28, 29, 30, 31}), "got %v", lines)
}

@(private = "file")
FIELD_SOURCE :: `package fx

import "base:runtime"
import "core:odin/tokenizer"
import mu "vendor:microui"

Own :: struct {
    offset: int,
}

Alias :: tokenizer.Pos

fill :: proc(n: i64, ctx: ^mu.Context) {
    pos := tokenizer.Pos{offset = int(n)}
    pos = tokenizer.Pos{"a", int(n), 1, (int(n))}
    pos = {line = cast(int)n}
    pos.column = int(n)
    pos.offset, pos.line = int(n), int(n)
    aliased := Alias{offset = int(n)}
    nested := []tokenizer.Pos{{offset = int(n)}}
    slice := runtime.Raw_Slice{nil, int(n)}
    info := runtime.Type_Info_Union{tag_offset = uintptr(n)}
    ctx.number_edit_len = int(n)
    own := Own{offset = int(n)}
    own = Own{int(n)}
    own.offset = int(n)
    pos.offset += int(n)
    pos.offset = 1 + int(n)
    pos = tokenizer.Pos{offset = 1 + int(n)}
    _, _, _, _, _, _ = pos, aliased, nested, slice, info, own
}

main :: proc() {
    fill(3, nil)
}
`

@(test)
raw_int_width_allows_a_cast_into_a_library_struct_field_of_that_type :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, FIELD_SOURCE)
    testing.expectf(t, slice.equal(lines[:], []u32{8, 24, 25, 26, 27, 28, 29}), "got %v", lines)
}

@(private = "file")
ARRAY_FIELD_SOURCE :: `package fx

import "core:text/edit"

Own :: struct {
    sel: [2]int,
}

Box :: struct {
    edit: edit.State,
}

fill :: proc(b: ^Box, o: ^Own, h, a: i64) {
    b.edit.selection = {int(h), int(a)}
    b.edit.selection[0] = int(h)
    b.edit.selection = [2]int{int(h), int(a)}
    b.edit.selection = {int(h) + 1, int(a)}
    o.sel = {int(h), int(a)}
    v := int(h)
    b.edit.selection = {v, v}
    b.edit.selection = {0 = int(h)}
}

main :: proc() {
    fill(nil, nil, 0, 0)
}
`

@(test)
raw_int_width_allows_a_cast_into_a_library_fixed_array_field_of_that_type :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, ARRAY_FIELD_SOURCE)
    want := []u32{6, 16, 16, 16, 17, 18, 18, 19, 21}
    testing.expectf(t, slice.equal(lines[:], want), "got %v", lines)
}

@(private = "file")
ARRAY_FIELD_FLAGGED_SOURCE :: `package fx

import "core:encoding/csv"

Unrelated :: struct {
    selection: [2]int,
}

poke :: proc(r: ^csv.Reader, u: ^Unrelated, h, a: i64) {
    r.field_indices[0] = int(h)
    u.selection = {int(h), int(a)}
}

main :: proc() {
    poke(nil, nil, 0, 0)
}
`

@(test)
raw_int_width_flags_casts_into_a_library_dynamic_array_and_a_project_field_named_like_it :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, ARRAY_FIELD_FLAGGED_SOURCE)
    testing.expectf(t, slice.equal(lines[:], []u32{6, 10, 11, 11}), "got %v", lines)
}

@(private = "file")
ALIAS_SOURCE :: `package fx

import "core:c"

data: []u8

Offset :: type_of(len(data))
Copy :: Offset
Plain :: int
Wide :: type_of(i64(0))
size_t :: type_of(len(data))

use :: proc(a: Offset, b: Copy, w: Wide, d: size_t, e: c.int) -> (Plain, Plain) {
    _, _, _, _, _ = a, b, w, d, e
    return 0, 0
}

main :: proc() {
    _, _ = use(0, 0, 0, 0, 0)
}
`

@(test)
raw_int_width_flags_an_alias_of_a_raw_int_once_at_its_declaration :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, ALIAS_SOURCE)
    testing.expectf(t, slice.equal(lines[:], []u32{7, 9}), "got %v", lines)
}

@(private = "file")
ALIAS_KINDS_SOURCE :: `package fx

Count :: uint
Address :: uintptr
Pair :: struct {
    a, b: i32,
}
Pair_Alias :: Pair
Wide_Alias :: i64
Distinct_Count :: distinct int

use :: proc(c: Count, a: Address, p: Pair_Alias, w: Wide_Alias, d: Distinct_Count) {
    _, _, _, _, _ = c, a, p, w, d
}

main :: proc() {
    use(0, 0, {}, 0, 0)
}
`

@(test)
raw_int_width_flags_uint_uintptr_and_distinct_aliases_and_not_struct_or_sized_ones :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, ALIAS_KINDS_SOURCE)
    testing.expectf(t, slice.equal(lines[:], []u32{3, 4, 10}), "got %v", lines)
}

@(private = "file")
C_ALIAS_SOURCE :: `package fx

foreign import lib "system:c"

foreign lib {
    odx_one :: proc "c" (x: i32) ---
}

data: []u8

Length :: type_of(len(data))

main :: proc() {
    odx_one(0)
    _ = Length(0)
}
`

@(test)
raw_int_width_leaves_an_alias_in_a_file_with_foreign_declarations :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    lines := checked_raw_int_lines(t, C_ALIAS_SOURCE)
    testing.expectf(t, len(lines) == 0, "got %v", lines)
}

@(test)
raw_int_width_allows_the_ints_inside_an_allocator_proc :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_positions(
        t,
        {
            {
                "signature and body of an allocator proc",
                "import \"base:runtime\"\n\n" +
                "p :: proc(data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int,\n" +
                "    old: rawptr, old_size: int, loc := #caller_location) ->\n" +
                "    ([]byte, runtime.Allocator_Error) {\n" +
                "    n: uint = 0\n    address := uintptr(old)\n    helper :: proc(x: int) {}\n" +
                "    return nil, nil\n}",
                {},
            },
            {"a bare mode type", "p :: proc(mode: Allocator_Mode, size: int) {}", {}},
            {
                "a proc that only mentions the mode in its body",
                "q :: proc(size: int) {\n    m: runtime.Allocator_Mode\n}",
                {{3, 17}},
            },
            {
                "the next proc is still checked",
                "p :: proc(mode: runtime.Allocator_Mode, size: int) {}\n\nq :: proc(size: int) {}",
                {{5, 17}},
            },
        },
    )
}
