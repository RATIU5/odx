package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
CALLEE_SOURCE :: `package fx

import "core:container/queue"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:thread"

Node :: struct {
    name: string,
}

Registry :: struct {
    names: [dynamic]string,
    nodes: [dynamic]Node,
    last:  string,
    size:  int,
}

register :: proc(r: ^Registry, name: string) {
    append(&r.names, name)
}

register_node :: proc(r: ^Registry, name: string) {
    node := Node{name = name}
    append(&r.nodes, node)
}

forward :: proc(r: ^Registry, name: string) {
    register(r, name)
}

set_last :: proc(r: ^Registry, name: string) {
    r.last = name
}

measure :: proc(r: ^Registry, name: string) {
    r.size = len(name)
}

copy_in :: proc(b: ^strings.Builder, s: string) {
    strings.write_string(b, s)
}

release_node :: proc(p: rawptr) {}

by_a_callee :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    register(r, c)
}

by_a_local_in_the_callee :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    register_node(r, c)
}

by_a_forwarding_callee :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    forward(r, c)
}

by_a_field_write :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    set_last(r, c)
}

by_named_arguments :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    register(name = c, r = r)
}

by_a_queue :: proc(q: ^queue.Queue(string), s: string) {
    c := strings.clone(s, context.allocator)
    _, _ = queue.push_back(q, c)
}

by_an_arena :: proc(arena: ^mem.Arena) {
    backing := make([]byte, 1024, context.allocator)
    mem.arena_init(arena, backing)
}

by_a_thread :: proc() {
    data := new(Node, context.allocator)
    thread.run_with_data(data, release_node)
}

only_measured :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    measure(r, c)
}

written_to_a_builder :: proc(b: ^strings.Builder, s: string) {
    c := strings.clone(s, context.allocator)
    strings.write_string(b, c)
}

copied_by_a_callee :: proc(b: ^strings.Builder, s: string) {
    c := strings.clone(s, context.allocator)
    copy_in(b, c)
}

written_to_a_file :: proc(s: string) {
    c := strings.clone(s, context.allocator)
    _, _ = os.write_string(os.stdout, c)
}

printed :: proc(s: string) {
    c := strings.clone(s, context.allocator)
    fmt.println(c)
}

delete_record :: proc(name: string) {}

deleted_by_name_only :: proc(s: string) {
    c := strings.clone(s, context.allocator)
    delete_record(c)
}
`

@(private = "file")
STORE_SOURCE :: `package fx

import "core:os"
import "core:strings"

Node :: struct {
    name: string,
}

Holder :: struct {
    name: string,
    n:    int,
}

wrap :: proc(s: string) -> Holder {
    return Holder{name = s}
}

map_key :: proc(seen: ^map[string]bool, s: string) {
    c := strings.clone(s, context.allocator)
    seen[c] = true
}

transmuted :: proc(out: ^[]u8, s: string) {
    c := strings.clone(s, context.allocator)
    out^ = transmute([]u8)c
}

chosen :: proc(n: ^Node, s: string) {
    c := strings.clone(s, context.allocator)
    n.name = c if len(s) > 0 else ""
}

in_a_pointed_literal :: proc(out: ^^Node, s: string) {
    c := strings.clone(s, context.allocator)
    node := &Node{name = c}
    out^ = node
}

cast_over :: proc(out: ^cstring, s: string) {
    c := strings.clone(s, context.allocator)
    out^ = cast(cstring)raw_data(c)
    d := strings.clone(s, context.allocator)
    out^ = auto_cast raw_data(d)
}

only_looked_up :: proc(seen: map[string]bool, s: string) {
    c := strings.clone(s, context.allocator)
    _ = seen[c]
}

only_a_condition :: proc(n: ^Node, s: string) {
    c := strings.clone(s, context.allocator)
    n.name = "a" if len(c) > 0 else ""
}

returned_error :: proc(path, s: string) -> os.Error {
    c := strings.clone(s, context.allocator)
    return os.write_entire_file(path, c)
}

bound_error :: proc(path, s: string) -> bool {
    c := strings.clone(s, context.allocator)
    err := os.write_entire_file(path, c)
    return err == nil
}

returned_answer :: proc(s: string) -> bool {
    c := strings.clone(s, context.allocator)
    return strings.contains(c, "x")
}

returned_copy :: proc(s: string) -> string {
    c := strings.clone(s, context.allocator)
    return strings.clone(c, context.allocator)
}

returned_wrapper :: proc(s: string) -> Holder {
    c := strings.clone(s, context.allocator)
    return wrap(c)
}

trimmed_and_dropped :: proc(s: string) {
    c := strings.clone(s, context.allocator)
    t := strings.trim_space(c)
    _ = len(t)
}

trimmed_and_returned :: proc(s: string) -> string {
    c := strings.clone(s, context.allocator)
    t := strings.trim_space(c)
    return t
}

trimmed_into_a_field :: proc(n: ^Node, s: string) {
    c := strings.clone(s, context.allocator)
    n.name = strings.trim_space(c)
}

temp_in_a_block_only :: proc(s: string, quick: bool) {
    if quick {
        context.allocator = context.temp_allocator
    }
    c := strings.clone(s, context.allocator)
    _ = len(c)
}

temp_in_this_block :: proc(s: string, quick: bool) {
    if quick {
        context.allocator = context.temp_allocator
        c := strings.clone(s, context.allocator)
        _ = len(c)
    }
}

freed_late :: proc(names: []string) {
    for name in names {
        upper := strings.to_upper(name, context.allocator)
        _, _ = os.write_string(os.stdout, upper)
        delete(upper, context.allocator)
    }
}

freed_late_pointer :: proc() {
    p := new(int, context.allocator)
    p^ = 1
    free(p, context.allocator)
}
`

@(private = "file")
unheld_line :: proc(line, col: int, name, callee: string, release := "delete") -> string {
    return fmt.tprintf(
        "main.odin:%d:%d `%s` holds memory from `%s` that nothing frees: " +
        "add `defer %s(%s)` or hand it off",
        line,
        col,
        name,
        callee,
        release,
        name,
    )
}

@(private = "file")
late_line :: proc(line, col: int, name, callee, release: string) -> string {
    return fmt.tprintf(
        "main.odin:%d:%d `%s` holds memory from `%s` that is freed without `defer`: " +
        "use `defer %s(%s)`",
        line,
        col,
        name,
        callee,
        release,
        name,
    )
}

@(test)
a_call_keeps_an_argument_only_when_the_callee_stores_it :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = CALLEE_SOURCE}})
    got := rule_lines(&fx, .Resource_Defer)
    want := []string {
        unheld_line(89, 10, "c", "strings.clone"),
        unheld_line(94, 10, "c", "strings.clone"),
        unheld_line(99, 10, "c", "strings.clone"),
        unheld_line(104, 10, "c", "strings.clone"),
        unheld_line(109, 10, "c", "strings.clone"),
        unheld_line(116, 10, "c", "strings.clone"),
    }
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(test)
stored_values_are_hand_offs_and_borrowed_ones_are_not :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = STORE_SOURCE}})
    got := rule_lines(&fx, .Resource_Defer)
    want := []string {
        unheld_line(48, 10, "c", "strings.clone"),
        unheld_line(53, 10, "c", "strings.clone"),
        unheld_line(58, 10, "c", "strings.clone"),
        unheld_line(63, 10, "c", "strings.clone"),
        unheld_line(69, 10, "c", "strings.clone"),
        unheld_line(74, 10, "c", "strings.clone"),
        unheld_line(84, 10, "c", "strings.clone"),
        unheld_line(104, 10, "c", "strings.clone"),
        late_line(118, 18, "upper", "strings.to_upper", "delete"),
        late_line(125, 10, "p", "new", "free"),
    }
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}
