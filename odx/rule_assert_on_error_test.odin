package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
ERROR_SOURCE :: `package fx

import "core:os"

Error :: enum {
    None,
    Bad,
}

Outcome :: struct {
    err: Error,
    n:   int,
}

f :: proc() -> Error {
    return nil
}

h :: proc() -> int {
    return 0
}

checked :: proc(e: Error) {
    assert(e == nil)
}

main :: proc() {
    err := f()
    e2: os.Error
    r: Outcome
    n: int
    assert(err == nil)
    assert(e2 != nil, "message")
    assert(f() == nil)
    assert(r.err == .None)
    assert(n > 0)
    assert(h() > 0)
    ensure(err == nil)
    ensure(f() == nil)
    _ = n
}
`

@(private = "file")
BROKEN_ERROR_SOURCE :: `package fx

Error :: enum {
    None,
}

main :: proc() {
    err: Error
    assert(err == nil)
    y: int = "bad"
    _ = y
}
`

@(private = "file")
error_line :: proc(line: u32, held: bool = false) -> string {
    suffix := " held back" if held else ""
    return fmt.tprintf(
        "main.odin:%d:5 `assert` tests an error result; use `ensure` or handle the error%s",
        line,
        suffix,
    )
}

@(test)
an_assert_that_tests_an_error_result_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ERROR_SOURCE}})
    want := []string {
        error_line(24),
        error_line(32),
        error_line(33),
        error_line(34),
        error_line(35),
    }
    got := rule_lines(&fx, .Assert_On_Error)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
a_package_that_does_not_compile_gets_no_assert_on_error :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BROKEN_ERROR_SOURCE}})
    testing.expect_value(t, len(rule_lines(&fx, .Assert_On_Error)), 0)
}

@(test)
a_package_without_semantics_gets_no_assert_on_error :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ERROR_SOURCE}})
    package_in(fx, ".").semantics = {}
    testing.expect_value(t, len(rule_lines(&fx, .Assert_On_Error)), 0)
}

@(test)
a_pending_package_holds_assert_on_error_back :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ERROR_SOURCE}})
    package_in(fx, ".").status = .Pending
    got := rule_lines(&fx, .Assert_On_Error)
    testing.expectf(t, len(got) == 5 && got[0] == error_line(24, true), "got %v", got)
}

@(private = "file")
CONTAINER_SOURCE :: `package fx

Parse_Error :: enum {
    None,
    Bad,
}

errors_fit :: proc(errors: ^[dynamic]Parse_Error, seen: []Parse_Error) {
    assert(len(errors) <= cap(errors))
    assert(len(seen) > 0)
}

counted :: proc(seen: map[string]Parse_Error, flags: bit_set[Parse_Error]) {
    assert(len(seen) > 0)
    assert(flags != {})
}

report :: proc(err: Parse_Error, last: ^Parse_Error) {
    assert(err != .None)
    assert(last != nil)
}

collect :: proc() -> []Parse_Error {
    return nil
}

parse :: proc() -> Parse_Error {
    return .None
}

caller :: proc() {
    collect()
    parse()
}
`

@(test)
a_container_of_errors_is_no_error_result :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = CONTAINER_SOURCE}})
    got := rule_lines(&fx, .Assert_On_Error)
    want := []string{error_line(19), error_line(20)}
    testing.expectf(t, slice.equal(got, want), "got %v", got)
    dropped := rule_lines(&fx, .Unchecked_Error)
    testing.expect_value(t, len(dropped), 1)
    testing.expectf(
        t,
        len(dropped) == 1 &&
        dropped[0] == "main.odin:33:5 `parse` returns an error that this call drops",
        "got %v",
        dropped,
    )
}

@(private = "file")
FORMS_SOURCE :: `package fx

import rt "base:runtime"
import "core:fmt"
import "core:log"

Error :: enum {
    None,
    Bad,
}

f :: proc() -> Error {
    return nil
}

main :: proc() {
    err := f()
    ok := true
    assert_contextless(err == nil)
    fmt.assertf(err == nil, "x")
    log.assert(err == nil)
    log.assertf(err == nil, "x")
    rt.assert(err == nil)
    ensure(err == nil)
    ensure_contextless(err == nil)
    fmt.ensuref(err == nil, "x")
    log.ensure(err == nil)
    log.ensuref(err == nil, "x")
    fmt.assertf(ok, "failed with %v", err)
    assert(ok, fmt.tprint(err))
}
`

@(test)
every_stripped_assert_form_that_tests_an_error_result_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = FORMS_SOURCE}})
    calls := [?]string {
        "assert_contextless",
        "fmt.assertf",
        "log.assert",
        "log.assertf",
        "rt.assert",
    }
    want := make([dynamic]string, context.temp_allocator)
    for call, i in calls {
        line := fmt.tprintf(
            "main.odin:%d:5 `%s` tests an error result; use `ensure` or handle the error",
            19 + i,
            call,
        )
        _, _ = append(&want, line)
    }
    got := rule_lines(&fx, .Assert_On_Error)
    testing.expectf(t, slice.equal(got, want[:]), "got %v", got)
}
