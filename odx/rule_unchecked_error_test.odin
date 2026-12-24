package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
MAIN_SOURCE :: `package fx

import "core:os"
import o "core:os"

Error :: enum {
    None,
    Bad,
}

Holder :: struct {
    cb: proc() -> Error,
}

f :: proc() -> Error {
    return nil
}

g :: proc() -> (int, Error) {
    return 0, nil
}

h :: proc() -> bool {
    return true
}

run :: proc() -> Error {
    f() or_return
    return nil
}

main :: proc() {
    f()
    g()
    os.remove("x")
    o.remove("y")
    err := f()
    _ = err
    _ = f()
    _, _ = g()
    _ = run()
    h()
    holder := Holder{cb = f}
    holder.cb()
    defer f()
    if f() == .Bad {
        g()
    }
    arr: [dynamic]int
    append(&arr, 1)
    delete(arr)
}

cleanup :: proc() {
    defer {
        g()
        _ = f()
    }
    defer os.remove("x")
    defer {
        _ = os.remove("x")
    }
}
`

@(private = "file")
LINUX_SOURCE :: `#+build linux
package fx

linux_only :: proc() {
    f()
}
`

@(private = "file")
NO_ERROR_SOURCE :: `package fx

f :: proc() -> int {
    return 0
}

main :: proc() {
    f()
}
`

@(private = "file")
BROKEN_SOURCE :: `package fx

Error :: enum {
    None,
}

f :: proc() -> Error {
    return nil
}

main :: proc() {
    f()
    x: int = "bad"
    _ = x
}
`

@(private = "file")
OPTIONAL_SOURCE :: `package fx

import "base:runtime"
import "core:strings"

alloc_ok :: proc() -> (int, runtime.Allocator_Error) #optional_allocator_error {
    return 0, nil
}

alloc_bad :: proc() -> (int, runtime.Allocator_Error) {
    return 0, nil
}

main :: proc() {
    sb: strings.Builder
    alloc_ok()
    alloc_bad()
    strings.write_string(&sb, "x")
    strings.builder_init(&sb, context.allocator)
}
`

@(private = "file")
TAG_TEXT_SOURCE :: `package fx

import "base:runtime"

commented :: proc() -> (i32, runtime.Allocator_Error) /* #optional_allocator_error */ {
    return 0, nil
}

rune_default :: proc(r := '"') -> (i32, runtime.Allocator_Error) {
    return 0, nil
    // #optional_allocator_error
}

alias :: tagged

PADDING_A :: 1
PADDING_B :: 2

far_alias :: alias

foreign import libc "system:c"

@(default_calling_convention = "c")
foreign libc {
    bare :: proc() -> (i32, runtime.Allocator_Error) #optional_allocator_error ---
}

tagged :: proc() -> (i32, runtime.Allocator_Error) #optional_allocator_error {
    return 0, nil
}

run :: proc() {
    commented()
    rune_default()
    alias()
    far_alias()
    bare()
}
`

@(private = "file")
ALLOCATOR_SOURCE :: `package fx

import "base:runtime"

Error :: enum {
    None,
}

alloc :: proc() -> (i32, runtime.Allocator_Error) #optional_allocator_error {
    return 0, nil
}

both :: proc() -> (Error, runtime.Allocator_Error) #optional_allocator_error {
    return nil, nil
}

run :: proc() -> runtime.Allocator_Error {
    arr: [dynamic]i32
    append(&arr, 1)
    append(&arr, 1, 2)
    inject_at(&arr, 0, 1)
    alloc()
    both()
    _ = append(&arr, 1)
    _, _ = append(&arr, 1)
    _, err := append(&arr, 1)
    n := alloc()
    s := make([]i32, 1, context.allocator)
    p := new(i32, context.allocator)
    append(&arr, 1) or_return
    reserve(&arr, 4)
    resize(&arr, 4)
    delete(s, context.allocator)
    delete(arr)
    free(p, context.allocator)
    defer append(&arr, 1)
    defer reserve(&arr, 4)
    defer delete(arr)
    defer {
        _ = append(&arr, 1)
    }
    _, _ = err, n
    return nil
}
`

@(private = "file")
shown :: proc(result: Result) -> []string {
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        held := " held back" if f.held_back else ""
        _, _ = append(&lines, fmt.tprintf("%s:%d:%d %s%s", f.path, f.line, f.col, f.message, held))
    }
    return lines[:]
}

@(private = "file")
semantic_findings :: proc(fx: ^Fixture) -> Result {
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    sort_and_dedupe_findings(&result.findings)
    return result
}

@(test)
a_bare_call_that_returns_an_error_is_reported_once_for_both_targets :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {{path = "main.odin", text = MAIN_SOURCE}, {path = "linux.odin", text = LINUX_SOURCE}},
    )
    result := semantic_findings(&fx)
    want := []string {
        "linux.odin:5:5 `f` returns an error that this call drops",
        "main.odin:33:5 `f` returns an error that this call drops",
        "main.odin:34:5 `g` returns an error that this call drops",
        "main.odin:35:5 `os.remove` returns an error that this call drops",
        "main.odin:36:5 `o.remove` returns an error that this call drops",
        "main.odin:45:11 `f` returns an error that this call drops",
        "main.odin:47:9 `g` returns an error that this call drops",
        "main.odin:50:5 `append` returns an allocator error that this call drops",
        "main.odin:56:9 `g` returns an error that this call drops",
        "main.odin:59:11 `os.remove` returns an error that this call drops",
    }
    got := shown(result)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
    for f in result.findings {
        rule: Rule = .Unchecked_Allocator_Error if f.line == 50 else .Unchecked_Error
        testing.expect_value(t, f.rule, rule)
    }
}

@(test)
a_package_that_does_not_compile_gets_no_unchecked_error :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BROKEN_SOURCE}})
    pkg := package_in(fx, ".")
    testing.expect(t, pkg.muted, "the package isn't muted")
    result := semantic_findings(&fx)
    testing.expect_value(t, len(result.findings), 0)
    testing.expect(t, pkg.muted_count > 0, "the dropped finding isn't counted")
}

@(test)
a_pending_package_holds_the_finding_back :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BROKEN_SOURCE}})
    pkg := package_in(fx, ".")
    pkg.muted = false
    pkg.status = .Pending
    result := semantic_findings(&fx)
    got := shown(result)
    want := []string{"main.odin:12:5 `f` returns an error that this call drops held back"}
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
a_package_without_semantics_gets_no_unchecked_error :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = MAIN_SOURCE}})
    package_in(fx, ".").semantics = {}
    result := semantic_findings(&fx)
    testing.expect_value(t, len(result.findings), 0)
}

@(test)
a_call_that_returns_no_error_is_not_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = NO_ERROR_SOURCE}})
    result := semantic_findings(&fx)
    testing.expect_value(t, len(result.findings), 0)
}

@(test)
only_error_and_names_ending_in_error_are_error_results :: proc(t: ^testing.T) {
    for text in ([]string{"Error", "Allocator_Error", "Marshal_Error"}) {
        testing.expectf(t, is_error_result(text), "%q", text)
    }
    for text in ([]string{"", "int", "bool", "Errors", "Error_Code", "error"}) {
        testing.expectf(t, !is_error_result(text), "%q", text)
    }
}

@(test)
a_dropped_optional_allocator_error_gets_its_own_rule :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = OPTIONAL_SOURCE}})
    result := semantic_findings(&fx)
    want := []string {
        "main.odin:16:5 `alloc_ok` returns an allocator error that this call drops",
        "main.odin:17:5 `alloc_bad` returns an error that this call drops",
        "main.odin:18:5 `strings.write_string` returns an allocator error that this call drops",
        "main.odin:19:5 `strings.builder_init` returns an allocator error that this call drops",
    }
    got := shown(result)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
    for f in result.findings {
        rule: Rule = .Unchecked_Error if f.line == 17 else .Unchecked_Allocator_Error
        testing.expect_value(t, f.rule, rule)
    }
}

@(test)
only_statement_calls_drop_an_optional_allocator_error :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ALLOCATOR_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    want := []string {
        "main.odin:19:5 `append` returns an allocator error that this call drops",
        "main.odin:20:5 `append` returns an allocator error that this call drops",
        "main.odin:21:5 `inject_at` returns an allocator error that this call drops",
        "main.odin:22:5 `alloc` returns an allocator error that this call drops",
        "main.odin:36:11 `append` returns an allocator error that this call drops",
    }
    got := rule_lines(&fx, .Unchecked_Allocator_Error)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
    both := []string{"main.odin:23:5 `both` returns an error that this call drops"}
    got_both := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, slice.equal(got_both, both), "got %v", got_both)
}

@(test)
the_optional_allocator_error_tag_is_read_from_the_signature_only :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = TAG_TEXT_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    plain := []string {
        "main.odin:33:5 `commented` returns an error that this call drops",
        "main.odin:34:5 `rune_default` returns an error that this call drops",
    }
    got := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, slice.equal(got, plain), "got %v", got)
    tagged := []string {
        "main.odin:35:5 `alias` returns an allocator error that this call drops",
        "main.odin:36:5 `far_alias` returns an allocator error that this call drops",
        "main.odin:37:5 `bare` returns an allocator error that this call drops",
    }
    got_tagged := rule_lines(&fx, .Unchecked_Allocator_Error)
    testing.expectf(t, slice.equal(got_tagged, tagged), "got %v", got_tagged)
}
