package odx

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
rule_lines :: proc(t: ^testing.T, rule: Rule, files: []Fixture_File) -> []string {
    fx, _ := checked_fixture(t, files)
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    apply_ignores(fx.packages[:], &result)
    sort_and_dedupe_findings(&result.findings)
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        if f.rule == rule {
            _, _ = append(&lines, fmt.tprintf("%s:%d:%d %s", f.path, f.line, f.col, f.message))
        }
    }
    return lines[:]
}

@(private = "file")
tangle :: proc(path: string, line: u32, names: []string) -> string {
    quoted := make([]string, len(names), context.temp_allocator)
    for name, i in names {
        quoted[i] = fmt.tprintf("`%s`", name)
    }
    return fmt.tprintf(
        "%s:%d:1 %d declarations know each other in a circle: %s",
        path,
        line,
        len(names),
        strings.join(quoted, ", ", context.temp_allocator),
    )
}

@(private = "file")
expect_lines :: proc(t: ^testing.T, got, want: []string, loc := #caller_location) {
    testing.expectf(t, slice.equal(got, want), "got %#v", got, loc = loc)
}

@(private = "file")
ring :: proc(first, last: u32, closed: bool) -> string {
    text := strings.builder_make(context.temp_allocator)
    for i in first ..= last {
        next := first if i == last else i + 1
        if i == last && !closed {
            fmt.sbprintf(&text, "\np%d :: proc() {{\n}}\n", i)
        } else {
            fmt.sbprintf(&text, "\np%d :: proc() {{\n    p%d()\n}}\n", i, next)
        }
    }
    return strings.to_string(text)
}

@(private = "file")
source :: proc(parts: ..string) -> Fixture_File {
    return {path = "a.odin", text = strings.concatenate(parts, context.temp_allocator)}
}

@(private = "file")
RING_NAMES :: []string{"p1", "p2", "p3", "p4", "p5", "p6", "p7", "p8"}

@(test)
a_circle_of_eight_across_files_is_one_finding_at_its_first_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head :=
        "package fx\n\np1 :: proc() {\n    p2()\n}\n" +
        "p2 :: proc() {\n    p3()\n}\np3 :: proc() {\n    p4()\n}\np4 :: proc() {\n    p5()\n}\n"
    tail :=
        "package fx\n\np5 :: proc() {\n    p6()\n}\np6 :: proc() {\n    p7()\n}\n" +
        "p7 :: proc() {\n    p8()\n}\np8 :: proc() {\n    p1()\n}\n"
    got := rule_lines(t, .Tangle, {{path = "a.odin", text = head}, {path = "b.odin", text = tail}})
    expect_lines(t, got, {tangle("a.odin", 3, RING_NAMES)})
}

@(test)
a_circle_of_seven_and_an_open_chain_of_eight_pass :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := rule_lines(t, .Tangle, {source("package fx\n", ring(1, 7, true), ring(11, 18, false))})
    expect_lines(t, got, {})
}

@(test)
a_proc_is_one_node_with_the_type_of_its_first_parameter :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    merged := `
Box :: struct {
    n: int,
}

p1 :: proc() {
    p2()
}
p2 :: proc() {
    p3()
}
p3 :: proc() {
    p4()
}
p4 :: proc() {
    p5()
}
p5 :: proc() {
    p6()
}
p6 :: proc() {
    enter(nil)
}

enter :: proc(b: ^Box) {
    leave(b^)
}
leave :: proc(b: Box) {
    p1()
}
`
    got := rule_lines(t, .Tangle, {source("package fx\n", merged)})
    expect_lines(t, got, {})
}

@(test)
accumulator_first_parameters_put_their_procs_in_the_type_and_close_the_circle :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    text := `
@(private)
Result :: struct {
    n: int,
}

add :: proc(r: ^Result) {
    p1()
}

p1 :: proc() {
    p2()
}
p2 :: proc() {
    p3()
}
p3 :: proc() {
    p4()
}
p4 :: proc() {
    p5()
}
p5 :: proc() {
    p6()
}
p6 :: proc() {
    p7()
}
p7 :: proc() {
    r: Result
    _ = r
}
`
    got := rule_lines(t, .Tangle, {source("package fx\n", text)})
    names := []string{"Result", "p1", "p2", "p3", "p4", "p5", "p6", "p7"}
    expect_lines(t, got, {tangle("a.odin", 4, names)})
}

@(test)
types_fields_members_values_and_groups_are_all_edges :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    text := `
A :: struct {
    b: ^B(int),
}
B :: struct($T: typeid) {
    c: map[int]^C,
    t: T,
}
C :: union {
    ^D,
}
D :: struct {
    e: proc(x: E),
}
E :: enum {
    Zero = SIZE,
    One,
}
SIZE :: len(F{})

F :: distinct [hook_size]int

hook_size :: size_of(G)

G :: struct {
    h: [size_of(Last)]u8,
}
Last :: struct {
    a: ^A,
}
`
    got := rule_lines(t, .Tangle, {source("package fx\n", text)})
    names := []string{"A", "B", "C", "D", "E", "F", "G", "Last", "SIZE", "hook_size"}
    expect_lines(t, got, {tangle("a.odin", 3, names)})
}

@(test)
a_group_call_a_proc_value_an_implicit_member_and_a_field_read_are_edges :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    text := `
Kind :: enum {
    None,
    Some,
}
Holder :: struct {
    n: int,
}

p1 :: proc(x: int) {
    both(f32(x))
}
p2 :: proc(x: f32) {
    f := p3
    f()
}
other :: proc(x: int) {
}
both :: proc {
    p2,
    other,
}

p3 :: proc() {
    take(0, .Some)
}
take :: proc(n: int, k: Kind) {
}

step :: proc(k: Kind) {
    p4()
}
p4 :: proc() {
    _ = make_holder().n
}
make_holder :: proc() -> (h: Holder) {
    return
}

hold :: proc(h: Holder) {
    p5()
}
p5 :: proc() {
    p6()
}
p6 :: proc() {
    p1(0)
}
`
    got := rule_lines(t, .Tangle, {source("package fx\n", text)})
    names := []string{"Holder", "Kind", "make_holder", "p1", "p2", "p3", "p4", "p5", "p6", "take"}
    expect_lines(t, got, {tangle("a.odin", 7, names)})
}

@(test)
a_proc_in_a_test_file_adds_no_edge :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := strings.concatenate(
        {
            "package fx\n\nState :: struct {\n    n: int,\n}\n",
            ring(1, 6, false),
            "\np7 :: proc() {\n    s: State\n    _ = s\n}\n",
        },
        context.allocator,
    )
    head, _ = strings.replace(
        head,
        "p6 :: proc() {\n}",
        "p6 :: proc() {\n    p7()\n}",
        1,
        context.allocator,
    )
    back := "package fx\n\nback :: proc(s: ^State) {\n    p1()\n}\n"
    in_test := rule_lines(
        t,
        .Tangle,
        {{path = "a.odin", text = head}, {path = "back_test.odin", text = back}},
    )
    expect_lines(t, in_test, {})
    in_source := rule_lines(
        t,
        .Tangle,
        {{path = "a.odin", text = head}, {path = "back.odin", text = back}},
    )
    names := []string{"State", "p1", "p2", "p3", "p4", "p5", "p6", "p7"}
    expect_lines(t, in_source, {tangle("a.odin", 3, names)})
}

@(test)
one_ignore_with_a_reason_on_the_anchor_covers_the_circle :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    text := strings.concatenate(
        {"package fx\n\n// odx:ignore tangle the steps of one machine", ring(1, 8, true)},
        context.allocator,
    )
    fx, _ := checked_fixture(t, {{path = "a.odin", text = text}})
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    apply_ignores(fx.packages[:], &result)
    for f in result.findings {
        testing.expectf(t, f.rule != .Tangle && f.rule != .Ignore_Unused, "got %v", f)
    }
    testing.expect_value(t, result.ignored, 1)
}
