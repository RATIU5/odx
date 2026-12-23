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
error_line :: proc(line: int, held: bool = false) -> string {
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
