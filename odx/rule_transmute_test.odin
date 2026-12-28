package odx

import "core:slice"
import "core:testing"

@(private = "file")
TRANSMUTE_SOURCE :: `package fx

Token :: struct {
    text:  string,
    words: []u32,
}

make_text :: proc() -> string {
    return "x"
}

by_literal :: proc() -> []u8 {
    return transmute([]u8)string("ab")
}

by_name :: proc(s: string) -> []u8 {
    return transmute([]u8)s
}

by_slice :: proc(s: string) -> []byte {
    return transmute([]byte)s[1:]
}

by_field :: proc(t: Token) -> []u8 {
    return transmute([]u8)t.text
}

by_deref :: proc(s: ^string) -> []byte {
    return transmute([]byte)s^
}

by_paren :: proc(s: string) -> []u8 {
    return transmute([]u8)(s)
}

from_words :: proc(w: []u32) -> []u8 {
    return transmute([]u8)w
}

from_field :: proc(t: Token) -> []u8 {
    return transmute([]u8)t.words
}

from_call :: proc() -> []u8 {
    return transmute([]u8)make_text()
}

to_bits :: proc(f: f32) -> u32 {
    return transmute(u32)f
}

to_other_slice :: proc(s: string) -> []u16 {
    return transmute([]u16)s
}

main :: proc() {
}
`

@(test)
transmute_allows_a_string_viewed_as_bytes_and_flags_everything_else :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = TRANSMUTE_SOURCE}})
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
        if f.rule == .Transmute {
            _, _ = append(&lines, f.line)
        }
    }
    testing.expectf(t, slice.equal(lines[:], []u32{37, 41, 45, 49, 53}), "got %v", lines)
}
