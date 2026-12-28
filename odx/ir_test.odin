package odx

import "core:fmt"
import "core:mem"
import "core:mem/virtual"
import "core:odin/ast"
import "core:odin/parser"
import "core:odin/tokenizer"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
parse_unchecked :: proc(source: string) -> ^ast.File {
    file := new(ast.File, context.allocator)
    file.src = source
    p := parser.default_parser()
    p.warn = nil
    p.err = proc(pos: tokenizer.Pos, message: string, args: ..any) {}
    _ = parser.parse_file(&p, file)
    return file
}

@(private = "file")
parse_in :: proc(arena: ^virtual.Arena, source: string) -> ^ast.File {
    context.allocator = virtual.arena_allocator(arena)
    return parse_unchecked(source)
}

@(private = "file")
lower_source :: proc(source: string) -> IR_File {
    return lower_file(parse_unchecked(source), context.allocator)
}

@(private = "file")
items_of :: proc(ir: IR_File, kind: IR_Item_Kind) -> []IR_Item {
    found := make([dynamic]IR_Item, context.temp_allocator)
    for item in ir.items {
        if item.kind == kind {
            _, _ = append(&found, item)
        }
    }
    return found[:]
}

@(private = "file")
joined_names :: proc(items: []IR_Item) -> string {
    names := make([dynamic]string, context.temp_allocator)
    for item in items {
        _, _ = append(&names, item.name)
    }
    return strings.join(names[:], " ", context.temp_allocator)
}

@(private = "file")
members_of :: proc(ir: IR_File, owner: u32) -> []IR_Member {
    found := make([dynamic]IR_Member, context.temp_allocator)
    for member in ir.members {
        if member.owner == owner {
            _, _ = append(&found, member)
        }
    }
    return found[:]
}

@(private = "file")
decl_text :: proc(ir: IR_File, d: IR_Decl) -> string {
    return ir.source[d.start:d.end]
}

@(private = "file")
borrows :: proc(source, s: string) -> bool {
    if len(s) == 0 {
        return true
    }
    offset := mem.ptr_sub(raw_data(s), raw_data(source))
    return offset >= 0 && offset + len(s) <= len(source)
}

@(test)
a_parameter_or_result_with_only_a_type_has_no_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source("package a\n\nf :: proc(int, bool) -> (int, bool) {}\n")
    for kind in ([]IR_Item_Kind{.Param, .Result}) {
        found := items_of(ir, kind)
        if testing.expect_value(t, len(found), 2) {
            testing.expect_value(t, found[0].name, "")
            testing.expect_value(t, found[0].text, "int")
            testing.expect_value(t, found[1].name, "")
            testing.expect_value(t, found[1].text, "bool")
        }
    }
}

@(test)
a_proc_with_attributes_lowers_to_one_decl_with_its_ranges_and_signature :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

@(private)
@(require_results)
f :: proc(x: int, y, z: ^int) -> (n: int, ok: bool) {
    return 0, true
}
`,
    )
    if !testing.expect_value(t, len(ir.decls), 1) {
        return
    }
    d := ir.decls[0]
    testing.expect_value(t, d.name, "f")
    testing.expect_value(t, d.kind, IR_Decl_Kind.Proc)
    testing.expect_value(t, d.privacy, IR_Privacy.Package)
    testing.expect(t, d.has_require_results)
    testing.expect(t, !d.is_test)
    testing.expect(t, d.has_body)
    testing.expect_value(t, d.param_count, 3)
    testing.expect_value(t, d.result_count, 2)
    testing.expect_value(t, d.first_line, 5)
    testing.expect_value(t, d.last_line, 7)
    testing.expect_value(t, d.attr_first_line, 3)
    testing.expect_value(t, d.parent, NO_DECL)
    text := decl_text(ir, d)
    testing.expect(t, strings.has_prefix(text, "f ::"))
    testing.expect(t, strings.has_suffix(text, "}"))

    params := items_of(ir, .Param)
    testing.expect_value(t, len(params), 3)
    if len(params) == 3 {
        testing.expect_value(t, params[0].name, "x")
        testing.expect_value(t, params[0].text, "int")
        testing.expect_value(t, params[1].name, "y")
        testing.expect_value(t, params[1].text, "^int")
        testing.expect_value(t, params[2].name, "z")
        testing.expect_value(t, params[2].text, "^int")
        testing.expect_value(t, params[2].proc_depth, 0)
    }
    results := items_of(ir, .Result)
    testing.expect_value(t, len(results), 2)
    if len(results) == 2 {
        testing.expect_value(t, results[0].name, "n")
        testing.expect_value(t, results[1].text, "bool")
    }
}

@(test)
a_proc_without_attributes_has_its_attribute_line_on_its_own_line :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source("package a\n\nf :: proc() {}\n")
    if !testing.expect_value(t, len(ir.decls), 1) {
        return
    }
    testing.expect_value(t, ir.decls[0].attr_first_line, 3)
    testing.expect_value(t, ir.decls[0].first_line, 3)
    testing.expect_value(t, ir.decls[0].privacy, IR_Privacy.Public)
}

@(test)
decl_kinds_follow_the_syntax_of_the_value :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

N :: 4
v: int
w := 1
A :: [4]int
D :: distinct int
M :: map[string]int
P :: proc(x: int)
G :: proc{f, g}
S :: distinct struct {}
X, Y :: 1, 2
when true {
}
`,
    )
    want := []struct {
        name: string,
        kind: IR_Decl_Kind,
    } {
        {"N", .Const},
        {"v", .Var},
        {"w", .Var},
        {"A", .Type_Alias},
        {"D", .Type_Alias},
        {"M", .Type_Alias},
        {"P", .Type_Alias},
        {"G", .Proc_Group},
        {"S", .Struct},
        {"X", .Const},
        {"Y", .Const},
        {"", .Other},
    }
    if !testing.expect_value(t, len(ir.decls), len(want)) {
        return
    }
    for w, i in want {
        testing.expectf(t, ir.decls[i].name == w.name, "decl %d is named %q", i, ir.decls[i].name)
        testing.expectf(t, ir.decls[i].kind == w.kind, "%q is %v", w.name, ir.decls[i].kind)
    }
}

@(test)
decls_in_every_branch_of_a_file_level_when_are_file_level_decls :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

when A > 0 {
    @(test)
    f :: proc(t: ^T) {}
} else when B > 0 {
    when C > 0 {
        S :: struct {}
    }
} else {
    f :: proc(t: ^T) {}
}
`,
    )
    want := []struct {
        name:    string,
        kind:    IR_Decl_Kind,
        is_test: bool,
    } {
        {"", .Other, false},
        {"f", .Proc, true},
        {"", .Other, false},
        {"", .Other, false},
        {"S", .Struct, false},
        {"f", .Proc, false},
    }
    if !testing.expect_value(t, len(ir.decls), len(want)) {
        return
    }
    for w, i in want {
        d := ir.decls[i]
        testing.expectf(t, d.name == w.name, "decl %d is named %q", i, d.name)
        testing.expectf(t, d.kind == w.kind, "decl %d is %v", i, d.kind)
        testing.expectf(t, d.is_test == w.is_test, "decl %d is_test is %v", i, d.is_test)
        testing.expectf(t, d.parent == NO_DECL, "decl %d has parent %d", i, d.parent)
    }
    conditions := joined_names(items_of(ir, .Ident))
    testing.expect_value(t, conditions, "")
    mentioned := make([dynamic]string, context.temp_allocator)
    for m in ir.mentions {
        _, _ = append(&mentioned, m.name)
    }
    testing.expect_value(t, strings.join(mentioned[:], " ", context.temp_allocator), "A B C")
}

@(test)
struct_fields_union_variants_enum_values_and_bit_fields_become_members :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

Point :: struct {
    x, y: f32,
    using base: Base,
    name: string,
}

U :: union {
    int,
    ^Foo,
}

E :: enum u8 {
    A,
    B = 2,
}

B :: bit_field u8 {
    lo: u8 | 3,
    on: bool | 1,
}
`,
    )
    if !testing.expect_value(t, len(ir.decls), 4) {
        return
    }
    type_of :: proc(ir: IR_File, m: IR_Member) -> string {
        return ir.source[m.type_start:m.type_end]
    }

    fields := members_of(ir, 0)
    if testing.expect_value(t, len(fields), 4) {
        testing.expect_value(t, fields[0].name, "x")
        testing.expect_value(t, type_of(ir, fields[0]), "f32")
        testing.expect_value(t, fields[1].name, "y")
        testing.expect_value(t, type_of(ir, fields[1]), "f32")
        testing.expect_value(t, fields[2].name, "base")
        testing.expect_value(t, type_of(ir, fields[2]), "Base")
        testing.expect(t, fields[2].is_using)
        testing.expect(t, !fields[0].is_using)
        testing.expect_value(t, fields[3].name, "name")
        testing.expect_value(t, fields[3].line, 6)
    }
    variants := members_of(ir, 1)
    testing.expect_value(t, ir.decls[1].kind, IR_Decl_Kind.Union)
    if testing.expect_value(t, len(variants), 2) {
        testing.expect_value(t, variants[0].name, "")
        testing.expect_value(t, type_of(ir, variants[0]), "int")
        testing.expect_value(t, type_of(ir, variants[1]), "^Foo")
    }
    values := members_of(ir, 2)
    testing.expect_value(t, ir.decls[2].kind, IR_Decl_Kind.Enum)
    if testing.expect_value(t, len(values), 2) {
        testing.expect_value(t, values[0].name, "A")
        testing.expect_value(t, values[1].name, "B")
        testing.expect_value(t, values[1].type_start, values[1].type_end)
    }
    bits := members_of(ir, 3)
    testing.expect_value(t, ir.decls[3].kind, IR_Decl_Kind.Bit_Field)
    if testing.expect_value(t, len(bits), 2) {
        testing.expect_value(t, bits[0].name, "lo")
        testing.expect_value(t, type_of(ir, bits[0]), "u8")
        testing.expect_value(t, bits[1].name, "on")
        testing.expect_value(t, type_of(ir, bits[1]), "bool")
    }
}

@(test)
imports_record_alias_or_default_name_path_and_foreign :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

import "core:fmt"
import str "core:strings"
import "core:path/filepath"
foreign import lib "system:c"
foreign import "system:m"
`,
    )
    want := []IR_Import {
        {name = "fmt", path = "core:fmt", line = 3},
        {name = "str", path = "core:strings", line = 4, aliased = true},
        {name = "filepath", path = "core:path/filepath", line = 5},
        {name = "lib", path = "system:c", line = 6, is_foreign = true, aliased = true},
        {name = "m", path = "system:m", line = 7, is_foreign = true},
    }
    if !testing.expect_value(t, len(ir.imports), len(want)) {
        return
    }
    for w, i in want {
        got := ir.imports[i]
        testing.expectf(t, got.name == w.name, "import %d is named %q", i, got.name)
        testing.expectf(t, got.path == w.path, "import %d has path %q", i, got.path)
        testing.expectf(t, got.line == w.line, "import %d is on line %d", i, got.line)
        testing.expectf(
            t,
            got.is_foreign == w.is_foreign,
            "import %d foreign is %v",
            i,
            got.is_foreign,
        )
        testing.expectf(t, got.aliased == w.aliased, "import %d aliased is %v", i, got.aliased)
        testing.expectf(
            t,
            ir.source[got.offset:got.offset + 6] == "import" ||
            ir.source[got.offset:got.offset + 7] == "foreign",
            "import %d starts at %d",
            i,
            got.offset,
        )
    }
}

@(test)
a_foreign_block_is_a_decl_that_owns_its_procedures :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

foreign lib {
    @(link_name = "c_call")
    call :: proc(x: i32) -> i32 ---
    value: i32
}
`,
    )
    if !testing.expect_value(t, len(ir.decls), 3) {
        return
    }
    testing.expect_value(t, ir.decls[0].kind, IR_Decl_Kind.Foreign_Block)
    testing.expect_value(t, ir.decls[0].name, "lib")
    testing.expect_value(t, ir.decls[1].name, "call")
    testing.expect_value(t, ir.decls[1].kind, IR_Decl_Kind.Proc)
    testing.expect_value(t, ir.decls[1].parent, 0)
    testing.expect(t, !ir.decls[1].has_body)
    testing.expect_value(t, ir.decls[1].param_count, 1)
    testing.expect_value(t, ir.decls[1].result_count, 1)
    testing.expect_value(t, ir.decls[1].attr_first_line, 4)
    testing.expect_value(t, ir.decls[1].first_line, 5)
    testing.expect_value(t, ir.decls[2].name, "value")
    testing.expect_value(t, ir.decls[2].kind, IR_Decl_Kind.Var)
    testing.expect_value(t, ir.decls[2].parent, 0)
}

@(test)
a_nested_proc_literal_is_not_a_decl_and_its_calls_carry_proc_depth :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

f :: proc() {
    a()
    g := proc(p: int) {
        b(1, 2)
        c.d()
    }
    g(0)
}
`,
    )
    testing.expect_value(t, len(ir.decls), 1)
    calls := items_of(ir, .Call)
    want := []struct {
        callee: string,
        args:   u32,
        depth:  u32,
    }{{"a", 0, 0}, {"b", 2, 1}, {"c.d", 0, 1}, {"g", 1, 0}}
    if !testing.expect_value(t, len(calls), len(want)) {
        return
    }
    for w, i in want {
        testing.expectf(t, calls[i].name == w.callee, "call %d is %q", i, calls[i].name)
        testing.expectf(
            t,
            calls[i].arg_count == w.args,
            "%q has %d args",
            w.callee,
            calls[i].arg_count,
        )
        testing.expectf(
            t,
            calls[i].proc_depth == w.depth,
            "%q is at depth %d",
            w.callee,
            calls[i].proc_depth,
        )
        testing.expect_value(t, calls[i].owner, 0)
    }
    selectors := items_of(ir, .Selector)
    if testing.expect_value(t, len(selectors), 1) {
        testing.expect_value(t, selectors[0].text, "c")
        testing.expect_value(t, selectors[0].name, "d")
        testing.expect_value(t, selectors[0].proc_depth, 1)
        testing.expect_value(t, selectors[0].line, 7)
    }
    params := items_of(ir, .Param)
    if testing.expect_value(t, len(params), 1) {
        testing.expect_value(t, params[0].name, "p")
        testing.expect_value(t, params[0].proc_depth, 1)
    }
}

@(test)
a_call_item_records_whether_it_is_a_whole_statement_or_inside_a_defer :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

f :: proc() {
    a()
    x := b()
    _ = c()
    d() or_return
    defer e()
    defer {
        g()
    }
    if h() {}
    i(j())
    k.l()
    m() or_else 0
    for n(); o(); p() {}
}
`,
    )
    S :: bit_set[IR_Item_Flag]{.Statement}
    D :: bit_set[IR_Item_Flag]{.Statement, .Deferred}
    want := []struct {
        callee: string,
        flags:  bit_set[IR_Item_Flag],
    } {
        {"a", S},
        {"b", {}},
        {"c", {}},
        {"d", {}},
        {"e", D},
        {"g", D},
        {"h", {}},
        {"i", S},
        {"j", {}},
        {"k.l", S},
        {"m", {}},
        {"n", S},
        {"o", {}},
        {"p", S},
    }
    calls := items_of(ir, .Call)
    if !testing.expect_value(t, len(calls), len(want)) {
        return
    }
    for w, i in want {
        testing.expectf(t, calls[i].name == w.callee, "call %d is %q", i, calls[i].name)
        testing.expectf(t, calls[i].flags == w.flags, "%q has flags %v", w.callee, calls[i].flags)
    }
}

@(test)
a_call_is_followed_by_the_names_of_its_named_arguments :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

f :: proc() {
    a(1, allocator = x)
    b(1, x)
    c(allocator = y, loc = z)
    d(alloc = x)
    e(f(allocator = x))
}
`,
    )
    got := make([dynamic]string, context.temp_allocator)
    for item in ir.items {
        if item.kind == .Call || item.kind == .Named_Arg {
            _, _ = append(&got, item.name)
        }
    }
    want := []string {
        "a",
        "allocator",
        "b",
        "c",
        "allocator",
        "loc",
        "d",
        "alloc",
        "e",
        "f",
        "allocator",
    }
    testing.expectf(t, slice.equal(got[:], want), "got %v\nwant %v", got, want)
}

@(test)
a_local_bound_to_a_call_records_the_call_and_where_the_local_is_released :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

f :: proc(h: ^H) -> int {
    s := strings.clone(x, allocator = a)
    t, _ := make([]int, 3, b) or_return
    u := 5
    defer delete(s)
    h.name = t
    append(&h.items, s, u)
    _ = s
    return len(h.s)
}
`,
    )
    locals := items_of(ir, .Local)
    if !testing.expect_value(t, len(locals), 2) {
        return
    }
    testing.expect_value(t, locals[0].name, "s")
    testing.expect_value(t, locals[0].text, "strings.clone")
    testing.expect_value(t, locals[0].arg_count, 2)
    testing.expect_value(t, locals[1].name, "t")
    testing.expect_value(t, locals[1].text, "make")
    testing.expect(t, locals[0].scope_end > locals[0].offset, "the scope ends before the local")
    args := items_of(ir, .Arg)
    testing.expect_value(t, len(args), 5)
    testing.expect_value(t, args[1].name, "allocator")
    testing.expect_value(t, args[1].text, "a")
    testing.expect_value(t, joined_names(items_of(ir, .Defer_Ident)), "delete s")
    testing.expect_value(t, joined_names(items_of(ir, .Handoff_Ident)), "t u s")
    testing.expect_value(t, joined_names(items_of(ir, .Return_Ident)), "len h")
}

@(test)
an_assignment_to_context_allocator_is_recorded_and_a_length_does_not_count_as_returned :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

f :: proc(s: string, h: ^H) -> int {
    context.allocator = context.temp_allocator
    h.allocator = a
    context.user_ptr = h
    return len(s) + cap(h.s)
}
`,
    )
    installed := items_of(ir, .Context_Allocator)
    if testing.expect_value(t, len(installed), 1) {
        testing.expect_value(t, installed[0].text, "context.temp_allocator")
    }
    testing.expect_value(t, joined_names(items_of(ir, .Return_Ident)), "len cap h")
}

@(test)
an_argument_of_a_bound_call_and_a_local_alias_are_recorded :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

f :: proc(h: ^H) {
    ta := context.temp_allocator
    h.a = wrap(s, allocator = u, all = xs[:], n = len(m))
    g(v)
    take(rawptr(p))
}
`,
    )
    aliases := items_of(ir, .Alias)
    if testing.expect_value(t, len(aliases), 1) {
        testing.expect_value(t, aliases[0].name, "ta")
        testing.expect_value(t, aliases[0].text, "context.temp_allocator")
    }
    testing.expect_value(t, joined_names(items_of(ir, .Passed_Ident)), "xs u s")
    testing.expect_value(t, joined_names(items_of(ir, .Handoff_Ident)), "p")
}

@(test)
a_call_or_selector_item_records_the_offset_of_the_identifier_it_names :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        stmt:  string,
        kind:  IR_Item_Kind,
        ident: string,
    } {
        {"a(1)", .Call, "a"},
        {"a(1)", .Body_Call, "a"},
        {"c.d()", .Call, "d"},
        {"c.d()", .Body_Call, "d"},
        {"c.d()", .Selector, "d"},
        {"(e)()", .Call, "e"},
        {"g(1)(2)", .Call, ""},
        {"h[0]()", .Call, ""},
        {"x := i.j.k", .Selector, "k"},
    }
    for c in cases {
        ir := lower_source(fmt.tprintf("package a\n\nf :: proc() {{\n    %s\n}}\n", c.stmt))
        found := items_of(ir, c.kind)
        if !testing.expectf(t, len(found) > 0, "%s has no %v item", c.stmt, c.kind) {
            continue
        }
        got := found[0].ident_offset
        if c.ident == "" {
            testing.expectf(t, got == NO_OFFSET, "%s: got offset %d", c.stmt, got)
        } else if testing.expectf(t, got != NO_OFFSET, "%s: no offset", c.stmt) {
            testing.expectf(
                t,
                strings.has_prefix(ir.source[got:], c.ident),
                "%s: offset %d starts %q",
                c.stmt,
                got,
                ir.source[got:][:min(4, len(ir.source[got:]))],
            )
        }
    }
    ir := lower_source("package a\n\nf :: proc(p: int) -> int {}\n")
    for item in ir.items {
        testing.expect_value(t, item.ident_offset, NO_OFFSET)
    }
}

@(test)
privacy_and_test_attributes_set_their_flags :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

@(private)
a :: proc() {}

@(private = "file")
b :: proc() {}

@(private = "package")
c :: proc() {}

@(test)
d :: proc() {}

@private
e :: 1

f :: proc() {}
`,
    )
    want := []struct {
        privacy: IR_Privacy,
        is_test: bool,
    } {
        {.Package, false},
        {.File, false},
        {.Package, false},
        {.Public, true},
        {.Package, false},
        {.Public, false},
    }
    if !testing.expect_value(t, len(ir.decls), len(want)) {
        return
    }
    for w, i in want {
        testing.expectf(
            t,
            ir.decls[i].privacy == w.privacy,
            "%q is %v",
            ir.decls[i].name,
            ir.decls[i].privacy,
        )
        testing.expectf(
            t,
            ir.decls[i].is_test == w.is_test,
            "%q is_test is %v",
            ir.decls[i].name,
            ir.decls[i].is_test,
        )
    }
}

@(private = "file")
decl_items :: proc(ir: IR_File, d: IR_Decl, kind: IR_Item_Kind) -> []IR_Item {
    found := make([dynamic]IR_Item, context.temp_allocator)
    for item in ir.items[d.first_item:d.first_item + d.item_count] {
        if item.kind == kind {
            _, _ = append(&found, item)
        }
    }
    return found[:]
}

@(test)
proc_decls_record_their_name_column_and_body_statement_count :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

é, bb :: proc() {}, proc() { g() }
h :: proc() {
    a()
    b()
}
n :: 1
foreign lib {
    c :: proc() ---
}
`,
    )
    want := []struct {
        name:  string,
        col:   u32,
        count: u32,
    }{{"é", 1, 0}, {"bb", 4, 1}, {"h", 1, 2}, {"n", 1, 0}, {"lib", 0, 0}, {"c", 5, 0}}
    if !testing.expect_value(t, len(ir.decls), len(want)) {
        return
    }
    for w, i in want {
        d := ir.decls[i]
        testing.expectf(t, d.name == w.name, "decl %d is %q", i, d.name)
        testing.expectf(t, d.col == w.col, "%q is at column %d", w.name, d.col)
        testing.expectf(
            t,
            d.body_stmt_count == w.count,
            "%q has %d statements",
            w.name,
            d.body_stmt_count,
        )
    }
    testing.expect(t, !ir.decls[5].has_body)
}

@(private = "file")
BODY_CALL_SOURCE :: `package a

f :: proc(a: int, b: int) -> int {
    return g(a, b)
}
h :: proc(x: ^T) {
    pkg.destroy(x)
}
k :: proc(a: int) {
    g(a, 1, c = d)
    g(a)
}
m :: proc(a: int) {
    x := g(a)
}
n :: proc(a: []int) {
    g(..a)
}
o :: proc(a: int) {
    #force_inline g(a)
}
p :: proc(a: int) -> (int, int) {
    return a, g(a)
}
q :: proc() {
    g()
}
r :: proc(a: int) {
    inner := proc() {
        g(a)
    }
}
`

@(test)
the_first_statement_that_is_a_plain_call_or_returns_one_records_its_callee_and_arguments :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    ir := lower_source(BODY_CALL_SOURCE)
    want := []struct {
        name:   string,
        callee: string,
        args:   []string,
        count:  u32,
    } {
        {"f", "g", {"a", "b"}, 1},
        {"h", "pkg.destroy", {"x"}, 1},
        {"k", "g", {"a", "1", "c = d"}, 2},
        {"m", "", {}, 1},
        {"n", "", {}, 1},
        {"o", "", {}, 1},
        {"p", "", {}, 1},
        {"q", "g", {}, 1},
        {"r", "", {}, 1},
    }
    if !testing.expect_value(t, len(ir.decls), len(want)) {
        return
    }
    for w, i in want {
        d := ir.decls[i]
        testing.expect_value(t, d.name, w.name)
        testing.expectf(
            t,
            d.body_stmt_count == w.count,
            "%q has %d statements",
            w.name,
            d.body_stmt_count,
        )
        calls := decl_items(ir, d, .Body_Call)
        if w.callee == "" {
            testing.expectf(t, len(calls) == 0, "%q has a body call %v", w.name, calls)
            continue
        }
        if !testing.expectf(t, len(calls) == 1, "%q has %d body calls", w.name, len(calls)) {
            continue
        }
        testing.expect_value(t, calls[0].name, w.callee)
        testing.expect_value(t, calls[0].arg_count, u32(len(w.args)))
        args := decl_items(ir, d, .Arg)
        if testing.expectf(t, len(args) == len(w.args), "%q has args %v", w.name, args) {
            for arg, j in w.args {
                testing.expectf(t, args[j].name == arg, "%q arg %d is %q", w.name, j, args[j].name)
                testing.expect_value(t, args[j].proc_depth, 0)
            }
        }
    }
}

@(test)
a_proc_group_is_a_decl_whose_members_are_the_names_it_lists :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source("package a\n\nG :: proc{f, pkg.g}\nH :: distinct proc{h}\n")
    if !testing.expect_value(t, len(ir.decls), 2) {
        return
    }
    testing.expect_value(t, ir.decls[0].kind, IR_Decl_Kind.Proc_Group)
    testing.expect_value(t, ir.decls[1].kind, IR_Decl_Kind.Proc_Group)
    members := members_of(ir, 0)
    if testing.expect_value(t, len(members), 2) {
        testing.expect_value(t, members[0].name, "f")
        testing.expect_value(t, members[1].name, "pkg.g")
    }
    members = members_of(ir, 1)
    if testing.expect_value(t, len(members), 1) {
        testing.expect_value(t, members[0].name, "h")
    }
}

@(test)
proc_decls_record_the_signature_and_attribute_facts_that_make_a_proc_more_than_a_forward :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    Facts :: struct {
        has_other_attribute: bool,
        is_generic:          bool,
        has_convention:      bool,
        has_directive:       bool,
        param_flags:         bit_set[IR_Item_Flag],
    }
    cases := []struct {
        source: string,
        want:   Facts,
    } {
        {"f :: proc(a: int) {}", {}},
        {"@(private)\nf :: proc(a: int) {}", {}},
        {"@(private = \"file\")\nf :: proc(a: int) {}", {}},
        {"@(require_results)\nf :: proc(a: int) {}", {}},
        {"@(test)\nf :: proc(a: int) {}", {}},
        {"@(export)\nf :: proc(a: int) {}", {has_other_attribute = true}},
        {"@(link_name = \"x\")\nf :: proc(a: int) {}", {has_other_attribute = true}},
        {"@(private)\n@(deprecated = \"x\")\nf :: proc(a: int) {}", {has_other_attribute = true}},
        {"f :: proc \"c\" (a: int) {}", {has_convention = true}},
        {"f :: proc \"contextless\" (a: int) {}", {has_convention = true}},
        {"f :: #force_inline proc(a: int) {}", {has_directive = true}},
        {"f :: #force_no_inline proc(a: int) {}", {has_directive = true}},
        {"f :: proc(a: $T) {}", {is_generic = true}},
        {"f :: proc($N: int, a: [N]int) {}", {is_generic = true}},
        {"f :: proc(a: int = 1) {}", {param_flags = {.Default}}},
        {"f :: proc(a := 1) {}", {param_flags = {.Default}}},
        {"f :: proc(a: ..int) {}", {param_flags = {.Variadic}}},
        {"f :: proc(#by_ptr a: int) {}", {param_flags = {.Flagged}}},
        {"f :: proc(#any_int a: int) {}", {param_flags = {.Flagged}}},
        {"f :: proc(using a: Foo) {}", {param_flags = {.Flagged}}},
    }
    for c in cases {
        ir := lower_source(
            strings.concatenate({"package a\n\n", c.source, "\n"}, context.temp_allocator),
        )
        if !testing.expectf(
            t,
            len(ir.decls) == 1,
            "%q lowers to %d decls",
            c.source,
            len(ir.decls),
        ) {
            continue
        }
        d := ir.decls[0]
        got := Facts {
            has_other_attribute = d.has_other_attribute,
            is_generic          = d.is_generic,
            has_convention      = d.has_convention,
            has_directive       = d.has_directive,
        }
        params := decl_items(ir, d, .Param)
        if len(params) > 0 {
            got.param_flags = params[0].flags
        }
        testing.expectf(t, got == c.want, "%q: got %v, want %v", c.source, got, c.want)
    }
}

@(test)
struct_decls_record_whether_they_are_packed :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(
        `package a

Plain :: struct {x: u8}
Packed :: struct #packed {x: u8}
Distinct :: distinct struct #packed {x: u8}
Union :: struct #raw_union {x: u8}
Poly :: struct($T: typeid) #packed {x: T}
`,
    )
    want := []struct {
        name:   string,
        packed: bool,
    }{{"Plain", false}, {"Packed", true}, {"Distinct", true}, {"Union", false}, {"Poly", true}}
    if !testing.expect_value(t, len(ir.decls), len(want)) {
        return
    }
    for w, i in want {
        testing.expectf(t, ir.decls[i].name == w.name, "decl %d is %q", i, ir.decls[i].name)
        testing.expectf(
            t,
            ir.decls[i].is_packed == w.packed,
            "%q packed is %v",
            w.name,
            ir.decls[i].is_packed,
        )
    }
    testing.expect(t, ir.decls[4].is_generic)
    testing.expect(t, !ir.decls[1].is_generic)
}

@(test)
an_assert_directive_statement_lowers_to_an_item_with_its_expression :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package a

#assert(size_of(T) == 8)
#assert(size_of( U )  == 2 * 4, "message")
f :: proc() {
    #assert(size_of(V) == 1)
}
`
    ir := lower_source(source)
    found := items_of(ir, .Assert)
    if !testing.expect_value(t, len(found), 2) {
        return
    }
    testing.expect_value(t, found[0].text, "size_of(T) == 8")
    testing.expect_value(t, found[0].line, 3)
    testing.expect_value(t, found[1].text, "size_of( U )  == 2 * 4")
    testing.expect_value(t, found[1].line, 4)
    for item in found {
        testing.expect(t, borrows(source, item.text))
        testing.expect(t, ir.decls[item.owner].parent == NO_DECL)
    }
}

@(test)
items_inside_an_assert_call_carry_its_offset_and_idents_are_recorded :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package a

f :: proc(x: int) {
    assert(g(x) > 0, "m")
    ensure(h(x))
    k(x)
}
`
    ir := lower_source(source)
    assert_at := strings.index(source, "assert(")
    calls := items_of(ir, .Call)
    if !testing.expect_value(t, len(calls), 5) {
        return
    }
    want := []struct {
        name: string,
        at:   u32,
    } {
        {"assert", NO_OFFSET},
        {"g", u32(assert_at)},
        {"ensure", NO_OFFSET},
        {"h", NO_OFFSET},
        {"k", NO_OFFSET},
    }
    for c, i in calls {
        testing.expect_value(t, c.name, want[i].name)
        testing.expectf(t, c.in_assert == want[i].at, "%s: in_assert %d", c.name, c.in_assert)
    }
    testing.expect_value(t, calls[1].text, "g(x)")
    idents := items_of(ir, .Ident)
    names := make([dynamic]string, context.allocator)
    for item in idents {
        testing.expect_value(t, item.in_assert, u32(assert_at))
        testing.expect(t, item.ident_offset != NO_OFFSET)
        _, _ = append(&names, item.name)
    }
    testing.expectf(
        t,
        strings.join(names[:], " ", context.allocator) == "assert g x",
        "got %v",
        names,
    )
}

@(test)
a_syntax_error_degrades_the_file_and_valid_code_does_not :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    sound := lower_source("package a\n\nf :: proc() {}\n")
    testing.expect(t, !sound.degraded)

    broken := lower_source("package a\n\nf :: proc( {\n\ng :: 1\nh := ]\n")
    testing.expect(t, broken.degraded)
}

@(test)
comments_are_a_flat_list_of_lines_columns_and_offsets :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := "package a\n// one\nA :: 1 // two\n\t/* three */\n"
    ir := lower_source(source)
    want := []struct {
        line, col: u32,
        text:      string,
    }{{2, 1, "// one"}, {3, 8, "// two"}, {4, 2, "/* three */"}}
    if !testing.expect_value(t, len(ir.comments), len(want)) {
        return
    }
    for w, i in want {
        c := ir.comments[i]
        testing.expectf(t, c.line == w.line, "comment %d is on line %d", i, c.line)
        testing.expectf(t, c.col == w.col, "comment %d is at column %d", i, c.col)
        testing.expectf(
            t,
            source[c.offset:c.end] == w.text,
            "comment %d is %q",
            i,
            source[c.offset:c.end],
        )
    }
}

@(test)
strings_borrow_the_source_without_copying :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package a

import str "core:strings"

Point :: struct {
    x: [4]f32,
}

f :: proc(p: Point) -> int {
    return len(str.to_lower(p.name))
}
`
    ir := lower_source(source)
    at := strings.index(source, "Point")
    testing.expect_value(t, ir.decls[0].name, "Point")
    testing.expect(t, raw_data(ir.decls[0].name) == raw_data(source[at:]))

    for imp in ir.imports {
        testing.expect(t, borrows(source, imp.name) && borrows(source, imp.path))
    }
    for d in ir.decls {
        testing.expect(t, borrows(source, d.name))
    }
    for m in ir.members {
        testing.expect(t, borrows(source, m.name))
    }
    testing.expect(t, len(ir.items) > 0)
    for item in ir.items {
        testing.expectf(
            t,
            borrows(source, item.name) && borrows(source, item.text),
            "item %q",
            item.name,
        )
    }
}

@(test)
the_ir_stays_valid_after_the_ast_is_freed :: proc(t: ^testing.T) {
    source := "package a\n\nP :: struct {\n    x: int,\n}\n\nf :: proc(p: P) {\n    g(p.x)\n}\n"
    arena: virtual.Arena
    if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) {
        return
    }
    file := parse_in(&arena, source)
    ir := lower_file(file, context.allocator)
    defer destroy_ir_file(&ir)
    virtual.arena_destroy(&arena)

    testing.expect_value(t, len(ir.decls), 2)
    testing.expect_value(t, ir.decls[0].name, "P")
    testing.expect_value(t, ir.decls[1].name, "f")
    testing.expect_value(t, len(members_of(ir, 0)), 1)
    calls := items_of(ir, .Call)
    if testing.expect_value(t, len(calls), 1) {
        testing.expect_value(t, calls[0].name, "g")
    }
}

@(test)
every_odx_source_lowers_without_a_panic_and_is_not_degraded :: proc(t: ^testing.T) {
    dir := #directory
    entries, err := os.read_directory_by_path(dir, -1, context.temp_allocator)
    if err != nil {
        return
    }
    lowered := 0
    for entry in entries {
        if entry.type != .Regular || !strings.has_suffix(entry.name, ".odin") {
            continue
        }
        data, read_err := os.read_entire_file(entry.fullpath, context.temp_allocator)
        if read_err != nil {
            continue
        }
        arena: virtual.Arena
        if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) {
            return
        }
        file := parse_in(&arena, string(data))
        ir := lower_file(file, context.allocator)
        testing.expectf(t, len(ir.decls) > 0, "%s lowers to no decls", entry.name)
        testing.expectf(t, !ir.degraded, "%s is degraded", entry.name)
        destroy_ir_file(&ir)
        virtual.arena_destroy(&arena)
        lowered += 1
    }
    testing.expect(t, lowered > 10)
}

@(test)
truncated_sources_lower_without_a_panic :: proc(t: ^testing.T) {
    path := #directory + "/ir.odin"
    data, err := os.read_entire_file(path, context.temp_allocator)
    if err != nil {
        return
    }
    source := string(data)
    step := max(len(source) / 150, 1)
    for cut := 0; cut <= len(source); cut += step {
        arena: virtual.Arena
        if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) {
            return
        }
        ir := lower_file(parse_in(&arena, source[:cut]), virtual.arena_allocator(&arena))
        testing.expect(t, ir.source == source[:cut])
        virtual.arena_destroy(&arena)
    }
}

@(private = "file")
ASSOCIATION_SOURCE :: `package p

import "core:os"
import "core:slice"

T :: struct {}
U :: union {
    int,
}
E :: enum {
    A,
}
D :: distinct u32
DS :: distinct struct {}
DM :: distinct map[string]int
Alias :: map[string]int
Plain :: u32
Gen :: struct($V: typeid) {}
Outer :: struct {
    using inner: T,
}

by_value :: proc(t: T) {}
by_pointer :: proc(t: ^T) {}
by_ptr :: proc(#by_ptr t: T) {}
grouped_names :: proc(a, b: T) {}
on_union :: proc(u: ^U) {}
on_enum :: proc(e: E) -> int {
    inner :: proc(t: T) {}
    return 0
}
on_distinct :: proc(d: D) {}
on_distinct_struct :: proc(d: ^DS) {}
on_distinct_map :: proc(d: ^DM) {}
on_embedder :: proc(o: ^Outer) {}
second_param :: proc(n: int, t: T) {}
on_alias :: proc(a: Alias) {}
on_plain :: proc(p: Plain) {}
on_slice :: proc(t: []T) {}
on_variadic :: proc(t: ..T) {}
on_double_pointer :: proc(t: ^^T) {}
on_generic :: proc(t: $X) {}
on_poly_value :: proc($e: E) {}
on_poly_struct :: proc(g: ^Gen($V)) {}
on_applied_struct :: proc(g: Gen(int)) {}
on_builtin :: proc(s: string) {}
on_other_package :: proc(f: ^os.File) {}
no_params :: proc() -> T {
    return {}
}
`

@(test)
a_proc_belongs_to_the_package_type_of_its_first_parameter :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(ASSOCIATION_SOURCE)
    types := make(map[string]struct{}, context.temp_allocator)
    add_package_types(&types, ir)
    got := make([dynamic]string, context.temp_allocator)
    for d in ir.decls {
        if d.kind != .Proc {
            continue
        }
        type, associated := associated_type(ir, d, types)
        _, _ = append(&got, fmt.tprintf("%s:%s", d.name, type if associated else "-"))
    }
    want := []string {
        "by_value:T",
        "by_pointer:T",
        "by_ptr:T",
        "grouped_names:T",
        "on_union:U",
        "on_enum:E",
        "on_distinct:D",
        "on_distinct_struct:DS",
        "on_distinct_map:DM",
        "on_embedder:Outer",
        "second_param:-",
        "on_alias:-",
        "on_plain:-",
        "on_slice:-",
        "on_variadic:-",
        "on_double_pointer:-",
        "on_generic:-",
        "on_poly_value:-",
        "on_poly_struct:-",
        "on_applied_struct:-",
        "on_builtin:-",
        "on_other_package:-",
        "no_params:-",
    }
    testing.expect_value(t, len(got), len(want))
    for line, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], line)
        }
    }
}

@(test)
selector_writes_record_the_field_the_base_and_the_builtin :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source :=
        "package a\n\nf :: proc(x: ^T) {\n    x.a = 1\n    x.b.c[0] += 1\n    append(&x.d, 1)\n" +
        "    delete(x.e)\n    look(&x.g)\n    _ = x.h\n    x.i^ = 1\n    make_it().j = 1\n}\n"
    ir := lower_source(source)
    got := make([dynamic]string, context.allocator)
    for w in ir.writes {
        base := "-" if w.base == NO_OFFSET else source[w.base:][:1]
        callee := "" if w.callee == NO_OFFSET else source[w.callee:][:1]
        _, _ = append(&got, fmt.tprintf("%s %s %s", source[w.field:][:1], base, callee))
    }
    want := []string{"a x ", "c x ", "d x a", "e x d", "j - "}
    testing.expectf(t, slice.equal(got[:], want), "got %v", got[:])
}

@(test)
locals_a_proc_makes_are_recorded_with_what_they_borrow_from :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source :=
        "package a\n\nf :: proc() -> (r: T, p: ^T) {\n    a: T\n    b: ^T\n    c := T{}\n" +
        "    d := new(T) or_return\n    e := find()\n    g := &a\n    for &h in c.items[1:] {}\n" +
        "    i := e\n}\n"
    ir := lower_source(source)
    got := make([dynamic]string, context.allocator)
    for m in ir.made {
        from := "" if m.from == NO_OFFSET else source[m.from:][:1]
        _, _ = append(&got, fmt.tprintf("%s%s", source[m.name:][:1], from))
    }
    want := []string{"r", "a", "c", "d", "ga", "hc"}
    testing.expectf(t, slice.equal(got[:], want), "got %v", got[:])
}

@(test)
type_uses_record_what_a_type_holds_and_a_proc_takes_returns_and_casts_to :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source :=
        "package a\n\nS :: struct {\n    a: ^A,\n    b: map[B]p.C,\n    c: proc(d: D),\n" +
        "    e: [dynamic]E(F),\n}\n" +
        "f :: proc(l: []^$L/List($V), y: Y) -> (r: ^R, ok: bool) {\n" +
        "    _ = (^G)(nil)\n    _ = cast(^p.H)nil\n    _ = I(1)\n    _ = proc(j: ^J) {}\n}\n"
    ir := lower_source(source)
    got := make([dynamic]string, context.allocator)
    for u in ir.type_uses {
        dot := "." if u.qualified else ""
        nested := " in literal" if u.to > u.from else ""
        _, _ = append(&got, fmt.tprintf("%v %s%s%s", u.role, dot, u.name, nested))
        testing.expect_value(t, source[u.offset:][:len(u.name)], u.name)
    }
    slice.sort(got[:])
    want := []string {
        "Cast .H",
        "Cast G",
        "First_Param J in literal",
        "Held .C",
        "Held A",
        "Held B",
        "Held E",
        "Held F",
        "Returned R",
        "Returned bool",
        "Slice_Param List",
    }
    testing.expectf(t, slice.equal(got[:], want), "got %v", got[:])
}

@(test)
every_name_is_recorded_under_the_declaration_that_writes_it :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source :=
        "package a\n\nS :: struct {\n    a: A,\n}\n" +
        "f :: proc(s: ^S) -> R {\n    x: T\n    x.b = .C\n    return g(x)\n}\n"
    ir := lower_source(source)
    got := make([dynamic]string, context.allocator)
    for n in ir.names {
        word := n.offset
        for word < u32(len(source)) && source[word] >= 'A' && source[word] <= 'z' {
            word += 1
        }
        owner := ir.decls[n.owner]
        testing.expect_value(t, source[owner.name_offset:][:len(owner.name)], owner.name)
        _, _ = append(&got, fmt.tprintf("%s %s", owner.name, source[n.offset:word]))
    }
    for want in ([]string{"S A", "f S", "f R", "f T", "f x", "f b", "f C", "f g"}) {
        testing.expectf(t, slice.contains(got[:], want), "no %s in %v", want, got[:])
    }
}

@(test)
a_named_argument_of_an_assert_does_not_cut_off_what_it_asserts :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    ir := lower_source(`package a

f :: proc() {
    assert(g(), message = "m")
}
`)
    found := false
    for item, i in ir.items {
        if item.kind != .Call || item.name != "assert" {
            continue
        }
        for arg in assert_args(ir.items[:], u32(i)) {
            found ||= arg.kind == .Call && arg.name == "g"
        }
    }
    testing.expect(t, found)
}

destroy_ir_file :: proc(ir: ^IR_File) {
    delete(ir.decls)
    delete(ir.members)
    delete(ir.items)
    delete(ir.imports)
    delete(ir.comments)
    delete(ir.writes)
    delete(ir.made)
    delete(ir.copies)
    delete(ir.type_uses)
    delete(ir.names)
    delete(ir.constants)
    delete(ir.mentions)
    delete(ir.callbacks)
    delete(ir.procs)
    ir^ = {}
}
