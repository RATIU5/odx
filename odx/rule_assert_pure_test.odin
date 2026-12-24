package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
PURE_SOURCE :: `package fx

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"

Stack :: struct {
    n: int,
}

pop_item :: proc(s: ^Stack) -> int {
    return s.n
}

is_ok :: proc(x: int) -> bool {
    return x > 0
}

in_range :: proc(x: int, a: runtime.Allocator) -> bool {
    return x > 0
}

bump :: proc(x: ^int) -> bool {
    x^ += 1
    return true
}

#assert(size_of(int) == 8)

main :: proc() {
    s: Stack
    x: int
    xs: []int
    text: string
    assert(len(xs) > 0)
    assert(is_ok(x))
    assert(x < 5)
    assert(f64(x) > 1)
    assert(min(x, 3) < max(x, 4), "bounds")
    assert(slice.contains(xs, 1))
    assert(strings.has_prefix(text, "a"))
    assert(strings.contains(text, "b"))
    assert(math.is_nan(f64(x)))
    ensure(pop_item(&s) > 0)
    assert(pop_item(&s) > 0)
    assert(bump(&x), "message")
    assert(in_range(x, context.allocator))
}
`

@(private = "file")
BROKEN_PURE_SOURCE :: `package fx

bump :: proc(x: ^int) -> bool {
    x^ += 1
    return true
}

main :: proc() {
    x: int
    assert(bump(&x))
    y: int = "bad"
    _ = y
}
`

rule_lines :: proc(fx: ^Fixture, rule: Rule) -> []string {
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    sort_and_dedupe_findings(&result.findings)
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        if f.rule == rule {
            held := " held back" if f.held_back else ""
            _, _ = append(
                &lines,
                fmt.tprintf("%s:%d:%d %s%s", f.path, f.line, f.col, f.message, held),
            )
        }
    }
    return lines[:]
}

@(private = "file")
pure_line :: proc(line: u32, name: string, held: bool = false) -> string {
    suffix := " held back" if held else ""
    return fmt.tprintf(
        "main.odin:%d:12 `assert` calls `%s`, which may change state, " +
        "so turning asserts off changes the program%s",
        line,
        name,
        suffix,
    )
}

@(test)
an_assert_that_calls_a_proc_that_may_change_state_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = PURE_SOURCE}})
    want := []string{pure_line(46, "pop_item"), pure_line(47, "bump"), pure_line(48, "in_range")}
    got := rule_lines(&fx, .Assert_Pure)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
a_package_that_does_not_compile_gets_no_assert_pure :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BROKEN_PURE_SOURCE}})
    testing.expect_value(t, len(rule_lines(&fx, .Assert_Pure)), 0)
}

@(test)
a_package_without_semantics_gets_no_assert_pure :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = PURE_SOURCE}})
    package_in(fx, ".").semantics = {}
    testing.expect_value(t, len(rule_lines(&fx, .Assert_Pure)), 0)
}

@(test)
a_pending_package_holds_assert_pure_back :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = PURE_SOURCE}})
    package_in(fx, ".").status = .Pending
    want := []string {
        pure_line(46, "pop_item", true),
        pure_line(47, "bump", true),
        pure_line(48, "in_range", true),
    }
    got := rule_lines(&fx, .Assert_Pure)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(private = "file")
READ_ONLY_SOURCE :: `package fx

import "core:container/queue"

Flag :: enum {
    A,
    B,
}

reads :: proc(q: ^queue.Queue(int), flags: bit_set[Flag], z: complex64) {
    assert(queue.len(q^) > 0)
    assert(queue.cap(q^) > 0)
    assert(queue.space(q^) > 0)
    assert(card(flags) > 0)
    assert(real(z) == 0)
    assert(imag(z) == 0)
}

writes :: proc(q: ^queue.Queue(int)) {
    assert(queue.pop_front(q) > 0)
}

with_a_named_message :: proc(q: ^queue.Queue(int), ok: bool, message: string) {
    assert(ok, message)
    assert(queue.pop_front(q) > 0, message)
}
`

@(test)
an_assert_that_only_reads_is_not_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = READ_ONLY_SOURCE}})
    want := []string{pure_line(20, "queue.pop_front"), pure_line(25, "queue.pop_front")}
    got := rule_lines(&fx, .Assert_Pure)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(private = "file")
BUILTIN_SOURCE :: `package fx

import "base:intrinsics"

reads :: proc(z: complex64, x: u64, v: [4]f32) {
    assert(intrinsics.type_is_integer(u64))
    assert(typeid_of(u64) != nil)
    assert(type_info_of(u64) != nil)
    assert(complex(1, 2) != z)
    assert(quaternion(x = 1, y = 0, z = 0, w = 0) != 0)
    assert(swizzle(v, 1, 0).x > 0)
    assert(intrinsics.count_ones(x) > 0)
    assert(intrinsics.count_zeros(x) > 0)
    assert(intrinsics.count_trailing_zeros(x) > 0)
    assert(intrinsics.count_leading_zeros(x) > 0)
    assert(intrinsics.reverse_bits(x) > 0)
    assert(intrinsics.byte_swap(x) > 0)
}

writes :: proc(p: ^u64) {
    assert(intrinsics.atomic_add(p, 1) > 0)
}
`

@(test)
a_builtin_that_cannot_change_state_is_not_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BUILTIN_SOURCE}})
    want := []string{pure_line(21, "intrinsics.atomic_add")}
    got := rule_lines(&fx, .Assert_Pure)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(private = "file")
PURE_FORMS_SOURCE :: `package fx

import rt "base:runtime"
import "core:fmt"
import "core:log"

bump :: proc() -> bool {
    return true
}

main :: proc() {
    assert_contextless(bump())
    fmt.assertf(bump(), "x")
    log.assert(bump())
    log.assertf(bump(), "x")
    rt.assert(bump())
    ensure(bump())
    ensure_contextless(bump())
    fmt.ensuref(bump(), "x")
    log.ensure(bump())
    log.ensuref(bump(), "x")
}
`

@(test)
every_stripped_assert_form_with_an_impure_call_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = PURE_FORMS_SOURCE}})
    calls := [?]struct {
        line, col: u32,
        name:      string,
    } {
        {12, 24, "assert_contextless"},
        {13, 17, "fmt.assertf"},
        {14, 16, "log.assert"},
        {15, 17, "log.assertf"},
        {16, 15, "rt.assert"},
    }
    want := make([dynamic]string, context.temp_allocator)
    for call in calls {
        line := fmt.tprintf(
            "main.odin:%d:%d `%s` calls `bump`, which may change state, " +
            "so turning asserts off changes the program",
            call.line,
            call.col,
            call.name,
        )
        _, _ = append(&want, line)
    }
    got := rule_lines(&fx, .Assert_Pure)
    testing.expectf(t, slice.equal(got, want[:]), "got %v", got)
}
