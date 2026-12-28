package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
RESOURCE_SOURCE :: `package fx

import "core:fmt"
import "core:mem"
import "core:strings"

Holder :: struct {
    name:   string,
    items:  [dynamic]string,
    lookup: map[string]string,
}

borrow :: proc(s: string) -> int {
    return len(s)
}

count :: proc(s: string, allocator := context.allocator) -> int {
    return len(s)
}

leaked_clone :: proc(a: string, allocator: mem.Allocator) {
    s := strings.clone(a, context.allocator)
    _ = borrow(s)
}

leaked_new :: proc() {
    p := new(int, context.allocator)
    p^ = 1
}

leaked_in_loop :: proc() {
    for i in 0 ..< 3 {
        b := make([]u8, 4, context.allocator)
        b[0] = u8(i)
    }
}

leaked_builder :: proc() {
    b := strings.builder_make(context.allocator)
    _ = strings.to_string(b)
}

leaked_second_result :: proc(a: string, allocator: mem.Allocator) {
    s, err := strings.clone(a, context.allocator)
    _, _ = borrow(s), err
}

shadowed :: proc(a: string) {
    if len(a) > 0 {
        s := strings.clone(a, context.allocator)
        _ = borrow(s)
    }
    s := strings.clone(a, context.allocator)
    defer delete(s)
    _ = borrow(s)
}

freed :: proc(a: string) {
    s := strings.clone(a, context.allocator)
    defer delete(s)
    _ = borrow(s)
}

freed_in_loop :: proc() {
    for i in 0 ..< 3 {
        b := make([]u8, 4, context.allocator)
        defer delete(b)
        b[0] = u8(i)
    }
}

freed_in_nested_block :: proc(ok: bool) {
    if ok {
        s := strings.clone("x", context.allocator)
        defer delete(s)
        _ = borrow(s)
    }
}

freed_builder :: proc() {
    b := strings.builder_make(context.allocator)
    defer strings.builder_destroy(&b)
    _ = strings.to_string(b)
}

returned :: proc(a: string) -> string {
    s := strings.clone(a, context.allocator)
    return s
}

returned_in_composite :: proc(a: string) -> Holder {
    s := strings.clone(a, context.allocator)
    return Holder{name = s}
}

appended :: proc(h: ^Holder, a: string) {
    s := strings.clone(a, context.allocator)
    append(&h.items, s)
}

stored_in_field :: proc(h: ^Holder, a: string) {
    s := strings.clone(a, context.allocator)
    h.name = s
}

stored_in_map :: proc(h: ^Holder, a: string) {
    s := strings.clone(a, context.allocator)
    h.lookup[a] = s
}

rebound :: proc(a: string) -> string {
    s := strings.clone(a, context.allocator)
    t := s
    return t
}

temp_scratch :: proc(a: string) {
    s := strings.clone(a, context.temp_allocator)
    _ = borrow(s)
}

arena_scratch :: proc(a: string, arena: mem.Allocator) {
    s := strings.clone(a, arena)
    _ = borrow(s)
}

implicit :: proc(a: string) {
    s := strings.clone(a)
    _ = borrow(s)
}

not_memory :: proc(a: string) {
    n := count(a, context.allocator)
    _ = n
}

caller_owned_param :: proc(a: string, allocator: mem.Allocator) {
    s := strings.clone(a, allocator)
    _ = borrow(s)
}

caller_owned_field :: proc(r: ^Reader, a: string) {
    s := strings.clone(a, r.allocator)
    _ = borrow(s)
}

caller_owned_named :: proc(a: string, allocator: mem.Allocator) {
    s := strings.clone(a, allocator = allocator)
    _ = borrow(s)
}

installs_temp :: proc(a: string) {
    context.allocator = context.temp_allocator
    s := strings.clone(a, context.allocator)
    _ = borrow(s)
}

installs_arena :: proc(a: string, arena: mem.Allocator) {
    context.allocator = arena
    s := strings.clone(a, context.allocator)
    _ = borrow(s)
}

returns_only_a_length :: proc(a: string) -> int {
    s := strings.clone(a, context.allocator)
    return len(s)
}

Reader :: struct {
    allocator: mem.Allocator,
}

Wrapped :: struct {
    name:      string,
    all:       []string,
    allocator: mem.Allocator,
}

wrap :: proc(s: string) -> Wrapped {
    return Wrapped{name = s}
}

take :: proc(p: rawptr) {}

passed_to_a_stored_call :: proc(h: ^Wrapped, a: string) {
    s := strings.clone(a, context.allocator)
    h^ = wrap(s)
}

passed_to_an_appended_call :: proc(xs: ^[dynamic]Wrapped, a: string) {
    s := strings.clone(a, context.allocator)
    append(xs, wrap(s))
}

passed_to_a_bound_call :: proc(a: string) {
    s := strings.clone(a, context.allocator)
    w := wrap(s)
    _ = w
}

converted_to_rawptr :: proc(a: string) {
    s := strings.clone_to_cstring(a, context.allocator)
    take(rawptr(s))
}

stored_as_a_slice :: proc(h: ^Wrapped) {
    xs := make([dynamic]string, context.allocator)
    h.all = xs[:]
}

temp_alias :: proc(a: string) {
    ta := context.temp_allocator
    s := strings.clone(a, ta)
    _ = borrow(s)
}

arena_alias :: proc(a: string, backing: ^mem.Arena) {
    work := mem.arena_allocator(backing)
    s := strings.clone(a, work)
    _ = borrow(s)
}

installs_an_alias :: proc(a: string) {
    ta := context.temp_allocator
    context.allocator = ta
    s := strings.clone(a, context.allocator)
    _ = borrow(s)
}

bound_to_a_scalar_result :: proc(a: string) {
    s := strings.clone(a, context.allocator)
    n := borrow(s)
    _ = n
}

bound_to_a_length :: proc(a: string) {
    s := strings.clone(a, context.allocator)
    n := len(s)
    _ = n
}

passed_to_a_statement_call :: proc(a: string) {
    s := strings.clone_to_cstring(a, context.allocator)
    take(&s)
}

heap_alias :: proc(a: string) {
    ha := context.allocator
    s := strings.clone(a, ha)
    _ = borrow(s)
}

nested_in_a_scalar_result :: proc(a: string) {
    s := strings.clone(a, context.allocator)
    n := borrow(strings.trim_space(s))
    _ = n
}

copied_into_a_stored_value :: proc(h: ^Wrapped, a: string) {
    s := strings.clone(a, context.allocator)
    h^ = Wrapped{name = strings.clone(s, h.allocator)}
}

formatted_into_a_new_local :: proc(a: string) {
    s := strings.clone(a, context.allocator)
    w := fmt.tprintf("%s", s)
    _ = w
}
`

@(private = "file")
BROKEN_RESOURCE_SOURCE :: `package fx

import "core:strings"

main :: proc() {
    s := strings.clone("x", context.allocator)
    y: int = "bad"
    _, _ = s, y
}
`

@(private = "file")
resource_line :: proc(line, col: u32, name, callee: string, held: bool = false) -> string {
    suffix := " held back" if held else ""
    return fmt.tprintf(
        "main.odin:%d:%d `%s` holds memory from `%s` that nothing frees%s",
        line,
        col,
        name,
        callee,
        suffix,
    )
}

@(private = "file")
resource_wants :: proc(held: bool = false) -> []string {
    want := make([dynamic]string, context.temp_allocator)
    _, _ = append(&want, resource_line(22, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(27, 10, "p", "new", held))
    _, _ = append(&want, resource_line(33, 14, "b", "make", held))
    _, _ = append(&want, resource_line(39, 10, "b", "strings.builder_make", held))
    _, _ = append(&want, resource_line(44, 15, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(50, 14, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(165, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(231, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(237, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(243, 10, "s", "strings.clone_to_cstring", held))
    _, _ = append(&want, resource_line(249, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(254, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(260, 10, "s", "strings.clone", held))
    _, _ = append(&want, resource_line(265, 10, "s", "strings.clone", held))
    return want[:]
}

@(test)
a_local_that_owns_an_allocation_nothing_frees_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = RESOURCE_SOURCE}})
    got := rule_lines(&fx, .Resource_Defer)
    want := resource_wants()
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(test)
a_package_that_does_not_compile_gets_no_resource_defer :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BROKEN_RESOURCE_SOURCE}})
    testing.expect_value(t, len(rule_lines(&fx, .Resource_Defer)), 0)
}

@(test)
a_package_without_semantics_gets_no_resource_defer :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = RESOURCE_SOURCE}})
    package_in(fx, ".").semantics = {}
    testing.expect_value(t, len(rule_lines(&fx, .Resource_Defer)), 0)
}

@(test)
a_pending_package_holds_resource_defer_back :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = RESOURCE_SOURCE}})
    package_in(fx, ".").status = .Pending
    got := rule_lines(&fx, .Resource_Defer)
    want := resource_wants(true)
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(private = "file")
SCRATCH_SOURCE :: `package fx

import "core:mem"

Status :: enum u8 {
    Ok,
}

Flags :: bit_set[Status]
Total :: distinct u32

endian :: proc(data: []u8) -> u32le {
    return u32le(len(data))
}

status :: proc(data: []u8) -> Status {
    return .Ok
}

flags :: proc(data: []u8) -> Flags {
    return {}
}

total :: proc(data: []u8) -> Total {
    return Total(len(data))
}

general :: proc() -> mem.Allocator {
    return context.allocator
}

stack_memory :: proc(stack: ^mem.Stack, small: ^mem.Small_Stack, buddy: ^mem.Buddy_Allocator) {
    heap := mem.stack_allocator(stack)
    a := make([]u8, 4, heap)
    tiny := mem.small_stack_allocator(small)
    b := make([]u8, 4, tiny)
    pool := mem.buddy_allocator(buddy)
    c := make([]u8, 4, pool)
    d := make([]u8, 4, mem.stack_allocator(stack))
    _, _, _, _ = a, b, c, d
}

installed_stack :: proc(stack: ^mem.Stack) {
    context.allocator = mem.stack_allocator(stack)
    a := make([]u8, 4, context.allocator)
    _ = a
}

freed_all_before :: proc() {
    heap := general()
    defer free_all(heap)
    a := make([]u8, 4, heap)
    _ = a
}

freed_all_after :: proc() {
    heap := general()
    a := make([]u8, 4, heap)
    defer mem.free_all(heap)
    _ = a
}

freed_all_later :: proc() {
    heap := general()
    a := make([]u8, 4, heap)
    free_all(heap)
    _ = a
}

freed_another :: proc() {
    heap, other := general(), general()
    defer free_all(other)
    a := make([]u8, 4, heap)
    _ = a
}

freed_in_a_nested_block :: proc(ok: bool) {
    heap := general()
    a := make([]u8, 4, heap)
    if ok {
        defer free_all(heap)
    }
    _ = a
}

value_results :: proc() {
    a := make([]u8, 4, context.allocator)
    x := endian(a)
    b := make([]u8, 4, context.allocator)
    y := status(b)
    c := make([]u8, 4, context.allocator)
    z := flags(c)
    d := make([]u8, 4, context.allocator)
    w := total(d)
    _, _, _, _ = x, y, z, w
}
`

@(test)
scratch_allocators_and_a_deferred_free_all_release_a_local :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = SCRATCH_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    want := []string {
        resource_line(65, 10, "a", "make"),
        resource_line(73, 10, "a", "make"),
        resource_line(79, 10, "a", "make"),
        resource_line(87, 10, "a", "make"),
        resource_line(89, 10, "b", "make"),
        resource_line(91, 10, "c", "make"),
        resource_line(93, 10, "d", "make"),
    }
    got := rule_lines(&fx, .Resource_Defer)
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(private = "file")
HELPER_SOURCE :: `package fx

Item :: struct {
    name: string,
}

release_items :: proc(items: ^[dynamic]Item) {
    for item in items {
        delete(item.name, items.allocator)
    }
    delete(items^)
}

release_plain :: proc(items: ^[dynamic]Item) {
    delete(items^)
}

keep_items :: proc(items: ^[dynamic]Item) -> i64 {
    return i64(len(items))
}

use :: proc() {
    a := make([dynamic]Item, context.allocator)
    release_plain(&a)
    b := make([dynamic]Item, context.allocator)
    release_items(&b)
    c := make([dynamic]Item, context.allocator)
    _ = keep_items(&c)
}

main :: proc() {
    use()
}
`

@(test)
a_helper_that_deletes_its_pointer_parameter_releases_the_local_it_is_given :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = HELPER_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    want := []string {
        "main.odin:23:10 `a` holds memory from `make` that is freed without `defer`",
        "main.odin:25:10 `b` holds memory from `make` that is freed without `defer`",
        resource_line(27, 10, "c", "make"),
    }
    got := rule_lines(&fx, .Resource_Defer)
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}
