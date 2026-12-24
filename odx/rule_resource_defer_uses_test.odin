package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
USES_SOURCE :: `package fx

import "core:fmt"
import "core:strings"

Holder :: struct {
    buf:   []u8,
    first: u8,
    items: [dynamic]string,
}

Releaser :: struct {
    release: proc(b: []u8),
}

look :: proc(b: []u8) {
    _ = len(b)
}

look_further :: proc(b: []u8) {
    look(b)
}

take_named :: proc(used: []u8) -> int {
    return len(used)
}

drop_items :: proc(h: ^Holder) {
    delete(h.items)
}

drop_forward :: proc(h: ^Holder) {
    drop_items(h)
}

drop_alias :: proc(h: ^Holder) {
    items := h.items
    delete(items)
}

drop_elements :: proc(names: [dynamic]string) {
    for name in names {
        delete(name, context.allocator)
    }
}

deferred_length :: proc() {
    printed_length := make([]u8, 8, context.allocator)
    defer {fmt.println(len(printed_length))}
}

deferred_print :: proc() {
    printed := make([]u8, 8, context.allocator)
    defer fmt.println(printed)
}

deferred_reader :: proc() {
    read := make([]u8, 8, context.allocator)
    defer look(read)
}

deferred_reader_chain :: proc() {
    read_twice := make([]u8, 8, context.allocator)
    defer look_further(read_twice)
}

deferred_condition :: proc() {
    compared := make([]u8, 8, context.allocator)
    defer if compared != nil {
        fmt.println("kept")
    }
}

deferred_range :: proc() {
    ranged := make([]u8, 8, context.allocator)
    defer for b in ranged {
        fmt.println(b)
    }
}

deferred_element :: proc() {
    pointers := make([]^int, 1, context.allocator)
    defer free(pointers[0], context.allocator)
}

deferred_elements_only :: proc() {
    emptied := make([dynamic]string, context.allocator)
    defer drop_elements(emptied)
}

field_of_a_literal :: proc() -> Holder {
    buf := make([]u8, 8, context.allocator)
    _ = buf
    return Holder{buf = nil}
}

argument_label :: proc() -> int {
    used := make([]u8, 8, context.allocator)
    _ = used
    return take_named(used = nil)
}

nested_proc_namesake :: proc() {
    outer := make([]u8, 8, context.allocator)
    _ = outer
    inner := proc(outer: []u8) {
        defer delete(outer, context.allocator)
    }
    _ = inner
}

returns_an_element :: proc() -> u8 {
    element := make([]u8, 8, context.allocator)
    return element[0]
}

returns_a_comparison :: proc() -> bool {
    comparison := make([]u8, 8, context.allocator)
    return comparison != nil
}

returns_an_element_in_a_literal :: proc() -> Holder {
    copied := make([]u8, 8, context.allocator)
    return Holder{first = copied[0]}
}

assigned_later :: proc() {
    later: []u8
    later = make([]u8, 8, context.allocator)
    _ = len(later)
}

assigned_with_an_error :: proc(a: string) {
    cloned: string
    failed: bool
    cloned, failed = strings.clone(a, context.allocator), false
    _, _ = len(cloned), failed
}

overwritten :: proc() {
    first := make([]u8, 8, context.allocator)
    first = make([]u8, 16, context.allocator)
    defer delete(first, context.allocator)
}

overwritten_after_assignment :: proc() {
    twice: []u8
    twice = make([]u8, 8, context.allocator)
    twice = make([]u8, 16, context.allocator)
    defer delete(twice, context.allocator)
}

with_or_else :: proc() {
    fallback := make([]u8, 4, context.allocator) or_else nil
    _ = len(fallback)
}

with_type :: proc(a: string) {
    typed: string = strings.clone(a, context.allocator)
    _ = len(typed)
}

with_an_error :: proc(a: string) {
    paired, err := strings.clone(a, context.allocator)
    _, _ = len(paired), err
}
`

@(private = "file")
KEPT_SOURCE :: `#+feature dynamic-literals
package fx

import "core:container/queue"
import "core:strings"

Holder :: struct {
    buf:   []u8,
    name:  string,
    items: [dynamic]string,
    head:  ^u8,
}

Releaser :: struct {
    release: proc(b: []u8),
}

Handle :: struct {
    vtable: ^Releaser,
}

global: string

sink: []u8

keep_in_a_global :: proc(b: []u8) {
    sink = b
}

free_any :: proc(x: ^$T) {
    free(x, context.allocator)
}

drop_bytes :: proc(b: []u8) {
    delete(b, context.allocator)
}

drop_ints :: proc(b: []int) {
    delete(b, context.allocator)
}

drop_either :: proc {
    drop_bytes,
    drop_ints,
}

kept_or_freed_by_other_callees :: proc() {
    stored := make([]u8, 8, context.allocator)
    defer keep_in_a_global(stored)
    registered := make([]u8, 8, context.allocator)
    keep_in_a_global(registered)
    generic := new(int, context.allocator)
    defer free_any(generic)
    grouped := make([]u8, 8, context.allocator)
    defer drop_either(grouped)
}

drop_items :: proc(h: ^Holder) {
    delete(h.items)
}

drop_forward :: proc(h: ^Holder) {
    drop_items(h)
}

drop_alias :: proc(h: ^Holder) {
    items := h.items
    delete(items)
}

freed_by_a_callee :: proc() {
    a := new(Holder, context.allocator)
    defer drop_items(a)
    b := new(Holder, context.allocator)
    defer drop_forward(b)
    c := new(Holder, context.allocator)
    defer drop_alias(c)
}

freed_by_core :: proc() {
    b := strings.builder_make(context.allocator)
    defer strings.builder_destroy(&b)
    q := new(queue.Queue(int), context.allocator)
    defer queue.destroy(q)
}

freed_by_an_unknown_callee :: proc(r: Releaser, h: Handle) {
    d := make([]u8, 8, context.allocator)
    defer r.release(d)
    e := make([]u8, 8, context.allocator)
    defer h.vtable.release(e)
}

freed_through_a_view :: proc() {
    f := make([]u8, 8, context.allocator)
    defer delete(f[:], context.allocator)
    g := make([]u8, 8, context.allocator)
    defer free(&g[0], context.allocator)
    i := make([]u8, 8, context.allocator)
    defer free(raw_data(i), context.allocator)
}

freed_through_a_field :: proc() {
    h := new(Holder, context.allocator)
    defer delete(h.items)
}

freed_in_a_deferred_block :: proc() {
    j := make([]string, 8, context.allocator)
    defer {
        for name in j {
            delete(name, context.allocator)
        }
        delete(j, context.allocator)
    }
    k := make([]u8, 8, context.allocator)
    defer {
        alias := k
        delete(alias, context.allocator)
    }
}

freed_conditionally :: proc(flag: bool) {
    l := make([]u8, 8, context.allocator)
    defer if flag do delete(l, context.allocator)
    m := make([]u8, 8, context.allocator)
    if flag {
        defer delete(m, context.allocator)
    }
}

stored_by_element_address :: proc(out: ^^u8, h: ^Holder) {
    n := make([]u8, 8, context.allocator)
    out^ = &n[0]
    o := make([]u8, 8, context.allocator)
    h.head = &o[0]
}

returned_by_element_address :: proc() -> ^u8 {
    p := make([]u8, 8, context.allocator)
    return &p[0]
}

returned_as_a_map_key :: proc(a: string) -> map[string]int {
    key := strings.clone(a, context.allocator)
    return map[string]int{key = 1}
}

returned_as_a_slice :: proc() -> []u8 {
    s := make([]u8, 8, context.allocator)
    return s[1:]
}

assigned_after_the_defer :: proc(a: string) {
    t: string
    defer delete(t, context.allocator)
    t = strings.clone(a, context.allocator)
    u: strings.Builder
    defer strings.builder_destroy(&u)
    u = strings.builder_make(context.allocator)
}

assigned_to_longer_lived :: proc(a: string, h: ^Holder, p: string) -> (result: string) {
    global = strings.clone(a, context.allocator)
    h.name = strings.clone(a, context.allocator)
    result = strings.clone(a, context.allocator)
    return
}

assigned_then_handed_off :: proc(a: string, h: ^Holder) {
    v: string
    v = strings.clone(a, context.allocator)
    h.name = v
}

assigned_in_a_branch :: proc(a: string, flag: bool) {
    w: string
    if flag {
        w = strings.clone(a, context.allocator)
    } else {
        w = strings.clone(a, context.allocator)
    }
    defer delete(w, context.allocator)
}

replaced_in_a_branch :: proc(flag: bool) {
    x := make([]u8, 8, context.allocator)
    if flag {
        delete(x, context.allocator)
        x = make([]u8, 16, context.allocator)
    }
    defer delete(x, context.allocator)
}

replaced_after_a_delete :: proc() {
    y := make([]u8, 8, context.allocator)
    delete(y, context.allocator)
    y = make([]u8, 16, context.allocator)
    defer delete(y, context.allocator)
}

grown :: proc(a: string) {
    z := strings.clone(a, context.allocator)
    defer delete(z, context.allocator)
    for _ in 0 ..< 2 {
        old := z
        z = strings.concatenate({old, a}, context.allocator)
        delete(old, context.allocator)
    }
}

assigned_temporary :: proc(a: string) {
    scratch_name: string
    scratch_name = strings.clone(a, context.temp_allocator)
    _ = len(scratch_name)
}
`

@(private = "file", require_results)
held_locals :: proc(t: ^testing.T, source: string) -> []string {
    fx, _ := checked_fixture(t, {{path = "main.odin", text = source}})
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    names := make([dynamic]string, context.temp_allocator)
    for line in rule_lines(&fx, .Resource_Defer) {
        _, _, rest := strings.partition(line, "`")
        name, _, tail := strings.partition(rest, "`")
        testing.expectf(t, strings.has_suffix(tail, "that nothing frees"), "got %s", line)
        _, _ = append(&names, name)
    }
    return names[:]
}

@(test)
a_use_that_neither_frees_nor_keeps_is_not_a_release :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := held_locals(t, USES_SOURCE)
    want := []string {
        "printed_length",
        "printed",
        "read",
        "read_twice",
        "compared",
        "ranged",
        "pointers",
        "emptied",
        "buf",
        "used",
        "outer",
        "element",
        "comparison",
        "copied",
        "later",
        "cloned",
        "first",
        "twice",
        "fallback",
        "typed",
        "paired",
    }
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(test)
a_use_that_may_free_or_keep_is_a_release :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := held_locals(t, KEPT_SOURCE)
    testing.expectf(t, len(got) == 0, "got %v", got)
}
