package odx

import "core:fmt"
import "core:slice"
import "core:strings"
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
    holder: Holder
    holder.cb()
    defer f()
    if f() == .Bad {
        g()
    }
    arr: [dynamic]int
    append(&arr, 1)
    delete(arr)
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
shown :: proc(result: Result) -> []string {
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        held := " held back" if f.held_back else ""
        append(&lines, fmt.tprintf("%s:%d:%d %s%s", f.path, f.line, f.col, f.message, held))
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
        "main.odin:47:9 `g` returns an error that this call drops",
    }
    got := shown(result)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
    for f in result.findings {
        testing.expect_value(t, f.rule, Rule.Unchecked_Error)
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
a_dropped_allocator_error_is_exempt_when_the_callee_is_tagged_optional :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = OPTIONAL_SOURCE}})
    result := semantic_findings(&fx)
    want := []string{"main.odin:17:5 `alloc_bad` returns an error that this call drops"}
    got := shown(result)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
the_optional_allocator_error_tag_is_read_from_the_signature_only :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := "f :: proc() -> (int, runtime.Allocator_Error) #optional_allocator_error"
    tagged := strings.concatenate({head, " {\n    return 0, nil\n}"}, context.temp_allocator)
    plain := "f :: proc() -> (int, runtime.Allocator_Error) {\n    return 0, nil\n}"
    in_body := "f :: proc() {\n    #optional_allocator_error\n}"
    foreign_decl := strings.concatenate({head, " ---"}, context.temp_allocator)
    testing.expect(t, has_optional_allocator_error(tagged, 0))
    testing.expect(t, !has_optional_allocator_error(plain, 0))
    testing.expect(t, !has_optional_allocator_error(in_body, 0))
    testing.expect(t, has_optional_allocator_error(foreign_decl, 0))
    testing.expect(t, !has_optional_allocator_error(tagged, u32(len(tagged))))

    braces := "f :: proc(o := Options{}, s := \"){\") -> (int, E) #optional_allocator_error {"
    literal_only := "f :: proc(o := Options{}) -> (int, E) {\n    #optional_allocator_error\n}"
    testing.expect(t, has_optional_allocator_error(braces, 0))
    testing.expect(t, !has_optional_allocator_error(literal_only, 0))
}
