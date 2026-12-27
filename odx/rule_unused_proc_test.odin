package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
LIB_SOURCE :: `package lib

used :: proc() {}

dead :: proc() {}

recursive :: proc(n: i32) {
    if n > 0 {
        recursive(n - 1)
    }
}

tested :: proc() {}

gated :: proc() {}

gated_inline :: proc() {}

@(private)
hidden :: proc() {}

@(private)
private_tested :: proc() {}

@(init)
boot :: proc "contextless" () {}
`

@(private = "file")
LIB_TEST_SOURCE :: `package lib

import "core:testing"

@(test)
checks :: proc(_: ^testing.T) {
    tested()
    private_tested()
}
`

@(private = "file")
APP_SOURCE :: `package main

import "../lib"

GATED :: false

main :: proc() {
    lib.used()
    when GATED {
        lib.gated()
    }
    when GATED do lib.gated_inline()
}
`

@(private = "file")
LEAF_SOURCE :: `package leaf

untouched :: proc() {}

leaf_tested :: proc() {}
`

@(private = "file")
LEAF_TEST_SOURCE :: `package leaf

import "core:testing"

@(test)
checks :: proc(_: ^testing.T) {
    leaf_tested()
}
`

@(private = "file")
unused_lines :: proc(t: ^testing.T, files: []Fixture_File) -> []string {
    fx, _ := checked_fixture(t, files)
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    sort_and_dedupe_findings(&result.findings)
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        if f.rule == .Unused_Proc {
            _, _ = append(&lines, fmt.tprintf("%s:%d:%d %s", f.path, f.line, f.col, f.message))
        }
    }
    return lines[:]
}

@(test)
a_proc_nothing_calls_is_reported_in_an_imported_package_and_a_test_only_proc_anywhere :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    got := unused_lines(
        t,
        {
            {path = "lib/lib.odin", text = LIB_SOURCE},
            {path = "lib/lib_test.odin", text = LIB_TEST_SOURCE},
            {path = "app/main.odin", text = APP_SOURCE},
            {path = "leaf/leaf.odin", text = LEAF_SOURCE},
            {path = "leaf/leaf_test.odin", text = LEAF_TEST_SOURCE},
        },
    )
    want := []string {
        "leaf/leaf.odin:5:1 `leaf_tested` is used only by tests",
        "lib/lib.odin:5:1 `dead` is never used",
        "lib/lib.odin:7:1 `recursive` is never used",
        "lib/lib.odin:13:1 `tested` is used only by tests",
        "lib/lib.odin:23:1 `private_tested` is used only by tests",
    }
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(private = "file")
EXTERNAL_HELPERS_SOURCE :: `package ext_test

helper :: proc() {}

shared :: proc() {}

unused_helper :: proc() {}
`

@(private = "file")
EXTERNAL_TEST_SOURCE :: `package ext_test

import "core:testing"

@(test)
checks :: proc(_: ^testing.T) {
    helper()
    shared()
}
`

@(test)
a_helper_in_a_test_package_used_only_by_its_tests_is_not_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := unused_lines(
        t,
        {
            {path = "ext/helpers.odin", text = EXTERNAL_HELPERS_SOURCE},
            {path = "ext/checks_test.odin", text = EXTERNAL_TEST_SOURCE},
        },
    )
    testing.expectf(t, len(got) == 0, "got %v", got)
}

@(private = "file")
REACH_SOURCE :: `package reach

chain_a :: proc() {
    chain_b()
}

chain_b :: proc() {
    chain_c()
}

chain_c :: proc() {}

Hooks :: struct {
    cb: proc(),
}

on_cb :: proc() {}

make_hooks :: proc() -> Hooks {
    return {cb = on_cb}
}

@(export)
exported :: proc "c" () {}

@(fini)
done :: proc "contextless" () {}

cleanup :: proc(_: i32) {}

@(deferred_in = cleanup)
open :: proc(_: i32) {}
`

@(private = "file")
REACH_APP_SOURCE :: `package main

import "../reach"

main :: proc() {
    reach.chain_a()
    _ = reach.make_hooks()
    reach.open(1)
}
`

@(test)
a_proc_reached_through_a_chain_a_proc_field_or_an_attribute_is_not_reported :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    got := unused_lines(
        t,
        {
            {path = "reach/reach.odin", text = REACH_SOURCE},
            {path = "app/main.odin", text = REACH_APP_SOURCE},
        },
    )
    testing.expectf(t, len(got) == 0, "got %v", got)
}
