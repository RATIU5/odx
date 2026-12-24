package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
ALLOCATOR_SOURCE :: `package fx

import "core:fmt"
import "core:mem"
import "core:strings"

plain :: proc(x: int) -> int {
    return x
}

take :: proc(x: int, allocator := context.allocator) -> int {
    return x
}

use :: proc(args: ..any) {}

main :: proc() {
    s := "x"
    a := context.allocator
    arr: [dynamic]int
    m := make([]int, 3)
    n := new(int)
    p, _ := mem.alloc(8)
    use(strings.clone(s), m, n, p, take(1), fmt.aprintf("%d %d", 1, 2), plain(1))
    delete(m)
    use(strings.clone(s, context.allocator), make([]int, 3, context.allocator))
    use(new(int, a), make([]int, 3, allocator = a), take(1, a), take(1, allocator = a))
    use(make([]int, 3, a), mem.alloc(8, allocator = a), fmt.aprintf("%d", 1, allocator = a))
    use(make([dynamic]int, 3, 5, a), delete_it(m, a))
    append(&arr, 1)
    reserve(&arr, 8)
    resize(&arr, 4)
    clear(&arr)
    _ = pop(&arr)
}

delete_it :: proc(m: []int, a: mem.Allocator) -> int {
    delete(m, a)
    return 0
}
`

@(private = "file")
BROKEN_ALLOCATOR_SOURCE :: `package fx

import "core:strings"

main :: proc() {
    c := strings.clone("x")
    y: int = "bad"
    _, _ = c, y
}
`

@(private = "file")
allocator_line :: proc(line, col: u32, name: string, held: bool = false) -> string {
    suffix := " held back" if held else ""
    return fmt.tprintf(
        "main.odin:%d:%d `%s` takes an allocator that this call leaves out, " +
        "so it uses context.allocator%s",
        line,
        col,
        name,
        suffix,
    )
}

@(private = "file")
allocator_wants :: proc(held: bool = false) -> []string {
    want := make([dynamic]string, context.temp_allocator)
    _, _ = append(&want, allocator_line(21, 10, "make", held))
    _, _ = append(&want, allocator_line(22, 10, "new", held))
    _, _ = append(&want, allocator_line(23, 13, "mem.alloc", held))
    _, _ = append(&want, allocator_line(24, 9, "strings.clone", held))
    _, _ = append(&want, allocator_line(24, 36, "take", held))
    _, _ = append(&want, allocator_line(24, 45, "fmt.aprintf", held))
    _, _ = append(&want, allocator_line(25, 5, "delete", held))
    return want[:]
}

@(test)
a_call_that_leaves_out_its_allocator_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ALLOCATOR_SOURCE}})
    got := rule_lines(&fx, .Implicit_Allocator)
    want := allocator_wants()
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(test)
a_package_that_does_not_compile_gets_no_implicit_allocator :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BROKEN_ALLOCATOR_SOURCE}})
    testing.expect_value(t, len(rule_lines(&fx, .Implicit_Allocator)), 0)
}

@(test)
a_package_without_semantics_gets_no_implicit_allocator :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ALLOCATOR_SOURCE}})
    package_in(fx, ".").semantics = {}
    testing.expect_value(t, len(rule_lines(&fx, .Implicit_Allocator)), 0)
}

@(test)
a_pending_package_holds_implicit_allocator_back :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ALLOCATOR_SOURCE}})
    package_in(fx, ".").status = .Pending
    got := rule_lines(&fx, .Implicit_Allocator)
    want := allocator_wants(true)
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(test)
allocator_parameter_is_found_by_position_in_the_type_text :: proc(t: ^testing.T) {
    params := make([dynamic]string, context.temp_allocator)
    index, variadic, found := allocator_param(
        "proc(string, Allocator, Source_Code_Location) -> (string, Allocator_Error)",
        &params,
    )
    testing.expect_value(t, index, 1)
    testing.expect_value(t, variadic, false)
    testing.expect_value(t, found, true)

    index, variadic, found = allocator_param("proc(string, args: ..any, Allocator, bool)", &params)
    testing.expect_value(t, index, 2)
    testing.expect_value(t, variadic, true)
    testing.expect_value(t, found, true)

    index, variadic, found = allocator_param("proc(proc(Allocator), runtime.Allocator)", &params)
    testing.expect_value(t, index, 1)
    testing.expect_value(t, found, true)

    _, _, found = allocator_param("proc(int, Allocator_Error) -> Allocator", &params)
    testing.expect_value(t, found, false)
    _, _, found = allocator_param("int", &params)
    testing.expect_value(t, found, false)
}

@(private = "file")
DEFAULT_SOURCE :: `package fx

import "core:mem"

default_temp :: proc(n: int, allocator := context.temp_allocator) -> []int {
    return make([]int, n, allocator)
}

typed_default :: proc(n: int, scratch: mem.Allocator = context.temp_allocator) -> []int {
    return make([]int, n, scratch)
}

default_heap :: proc(n: int, allocator := context.allocator) -> []int {
    return make([]int, n, allocator)
}

uses :: proc(n: int) {
    a := default_temp(n)
    b := typed_default(n)
    c := default_heap(n)
    _, _, _ = len(a), len(b), len(c)
}
`

@(test)
the_message_names_the_default_the_call_falls_back_to :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = DEFAULT_SOURCE}})
    got := rule_lines(&fx, .Implicit_Allocator)
    head := "takes an allocator that this call leaves out, so it uses context."
    want := []string {
        fmt.tprintf("main.odin:18:10 `default_temp` %stemp_allocator", head),
        fmt.tprintf("main.odin:19:10 `typed_default` %stemp_allocator", head),
        fmt.tprintf("main.odin:20:10 `default_heap` %sallocator", head),
    }
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(private = "file")
NAMED_SOURCE :: `package fx

import "core:mem"

load :: proc(path: string, flags: u32 = 0, heap := context.allocator) {}

two :: proc(n: int, keep := context.allocator, scratch := context.temp_allocator) {}

decoy :: proc(allocator: int = 0, heap := context.allocator) {}

need :: proc(path: string, heap: mem.Allocator) {}

pair :: proc() -> (string, mem.Allocator) {
    return "x", context.allocator
}

uses :: proc(a: mem.Allocator) {
    load("x", heap = a)
    load(path = "x", heap = a)
    load("x", 1, a)
    two(1, keep = a, scratch = a)
    two(1, scratch = a, keep = a)
    two(1, a, scratch = a)
    two(1, a, a)
    decoy(heap = a)
    need(pair())
    load("x")
    load("x", flags = 1)
    two(1, keep = a)
    two(1, scratch = a)
    two(1, a)
    two(1)
    decoy(allocator = 1)
}
`

@(test)
every_allocator_parameter_is_matched_by_its_own_name_or_position :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = NAMED_SOURCE}})
    got := rule_lines(&fx, .Implicit_Allocator)
    head := "takes an allocator that this call leaves out, so it uses context."
    want := []string {
        fmt.tprintf("main.odin:27:5 `load` %sallocator", head),
        fmt.tprintf("main.odin:28:5 `load` %sallocator", head),
        fmt.tprintf("main.odin:29:5 `two` %stemp_allocator", head),
        fmt.tprintf("main.odin:30:5 `two` %sallocator", head),
        fmt.tprintf("main.odin:31:5 `two` %stemp_allocator", head),
        fmt.tprintf("main.odin:32:5 `two` %sallocator", head),
        fmt.tprintf("main.odin:33:5 `decoy` %sallocator", head),
    }
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}
