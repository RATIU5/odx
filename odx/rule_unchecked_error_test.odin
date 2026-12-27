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

h :: proc() -> (ok: bool) {
    return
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
VALUE_SOURCE :: `package fx

import "lib"

Io_Error :: enum {
    None,
}

Writer :: proc(n: i32) -> Io_Error
Silent :: proc(n: i32)
Wrapped :: distinct Writer

Sink :: struct {
    write: proc(n: i32) -> Io_Error,
    named: Writer,
    quiet: proc(n: i32) -> i32,
}

write :: proc(n: i32) -> Io_Error {
    return nil
}

write_f32 :: proc(n: f32) {
}

either :: proc {
    write,
    write_f32,
}

global: Writer = write
global_inferred := write

drops :: proc(s: Sink, p: proc(n: i32) -> Io_Error, w: Wrapped, l: lib.Writer) {
    s.write(1)
    s.named(2)
    local := write
    local(3)
    p(4)
    global(5)
    global_inferred(6)
    w(7)
    l(8)
    either(9)
    defer s.write(10)
    defer {
        local(11)
    }
}

quiet :: proc(s: Sink, p: proc(), q: Silent, l: lib.Silent) {
    s.quiet(1)
    p()
    q(2)
    l(3)
    either(f32(4))
    Writer(write)
    _ = Writer(write)
    _ = s.write(5)
    err := s.named(6)
    _ = err
}
`

@(private = "file")
VALUE_LIB_SOURCE :: `package lib

Lib_Error :: enum {
    None,
}

Writer :: proc(n: i32) -> Lib_Error
Silent :: proc(n: i32)
`

@(private = "file")
CLASH_SOURCE :: `package fx

import "lib"

Fx_Error :: enum {
    None,
}

Handler :: proc() -> Fx_Error

run :: proc(h: lib.Handler, own: Handler) {
    h()
    own()
}
`

@(private = "file")
CLASH_LIB_SOURCE :: `package lib

Handler :: proc()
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
        "main.odin:42:5 `h` returns a `bool` that this call drops",
        "main.odin:44:5 `holder.cb` returns an error that this call drops",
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

@(test)
a_call_through_a_proc_value_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {
            {path = "main.odin", text = VALUE_SOURCE},
            {path = "lib/lib.odin", text = VALUE_LIB_SOURCE},
        },
    )
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    want := []string {
        "main.odin:35:5 `s.write` returns an error that this call drops",
        "main.odin:36:5 `s.named` returns an error that this call drops",
        "main.odin:38:5 `local` returns an error that this call drops",
        "main.odin:39:5 `p` returns an error that this call drops",
        "main.odin:40:5 `global` returns an error that this call drops",
        "main.odin:41:5 `global_inferred` returns an error that this call drops",
        "main.odin:42:5 `w` returns an error that this call drops",
        "main.odin:43:5 `l` returns an error that this call drops",
        "main.odin:44:5 `either` returns an error that this call drops",
        "main.odin:45:11 `s.write` returns an error that this call drops",
        "main.odin:47:9 `local` returns an error that this call drops",
    }
    got := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
a_proc_type_name_with_two_meanings_is_not_judged :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {
            {path = "main.odin", text = CLASH_SOURCE},
            {path = "lib/lib.odin", text = CLASH_LIB_SOURCE},
        },
    )
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    result := semantic_findings(&fx)
    got := shown(result)
    testing.expectf(t, len(got) == 0, "got %v", got)
}

@(private = "file")
FREE_SOURCE :: `package fx

import "core:mem"

run :: proc(bytes: []byte, p: rawptr) {
    mem.free(p, context.allocator)
    mem.free_with_size(p, 1, context.allocator)
    mem.free_bytes(bytes, context.allocator)
    mem.free_all(context.temp_allocator)
    defer mem.free(raw_data(bytes), context.allocator)
    defer mem.free_all(context.temp_allocator)
    mem.delete(bytes, context.allocator)
}
`

@(test)
a_dropped_error_from_core_mem_free_is_not_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = FREE_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    got := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, len(got) == 0, "got %v", got)
    got_allocator := rule_lines(&fx, .Unchecked_Allocator_Error)
    testing.expectf(t, len(got_allocator) == 0, "got %v", got_allocator)
}

@(private = "file")
BOOL_SOURCE :: `package fx

import "core:testing"

enabled := true

one :: proc() -> bool {
    if !enabled {
        return false
    }
    return true
}

named :: proc() -> (ok: bool) {
    ok = enabled
    return
}

pair :: proc() -> (int, bool) {
    return 0, true
}

none :: proc() {}

number :: proc() -> int {
    return 0
}

Hook :: proc() -> bool

check :: proc(t: ^testing.T) {
    testing.expect(t, true)
}

main :: proc() {
    hook: Hook = one
    one()
    named()
    pair()
    none()
    number()
    hook()
    _ = one()
    ok := named()
    _ = ok
    if one() {
        none()
    }
}
`

@(test)
a_dropped_lone_bool_result_is_reported_and_a_pair_or_a_used_result_is_not :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = BOOL_SOURCE}})
    result := semantic_findings(&fx)
    want := []string {
        "main.odin:37:5 `one` returns a `bool` that this call drops",
        "main.odin:38:5 `named` returns a `bool` that this call drops",
        "main.odin:42:5 `hook` returns a `bool` that this call drops",
    }
    got := shown(result)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
    for f in result.findings {
        testing.expect_value(t, f.rule, Rule.Unchecked_Error)
    }
}

@(private = "file")
STATUS_SOURCE :: `package fx

enabled := true

Ui :: struct {
    pressed: bool,
}

ui: Ui

always :: proc() -> bool {
    return true
}

branches :: proc(x: i32) -> bool {
    if x > 0 {
        return true
    }
    return true
}

named_true :: proc() -> (ok: bool) {
    return true
}

through :: proc() -> bool {
    return always()
}

through_twice :: proc() -> bool {
    return through()
}

inner_false :: proc() -> bool {
    inner := proc() -> bool {
        return false
    }
    _ = inner
    return true
}

compares :: proc(x: i32) -> bool {
    return x > 0
}

flag :: proc() -> bool {
    return enabled
}

through_flag :: proc() -> bool {
    return flag()
}

clicked :: proc() -> bool {
    return ui.pressed
}

widget :: proc() -> bool {
    ui.pressed = false
    return clicked()
}

pressed_none :: proc() -> bool {
    return ui.pressed
}

pressed_id :: proc(id: i32) -> bool {
    return ui.pressed && id > 0
}

pressed :: proc {
    pressed_none,
    pressed_id,
}

group_widget :: proc() -> bool {
    return pressed()
}

sometimes :: proc(x: i32) -> bool {
    if x > 0 {
        return true
    }
    return false
}

maybe :: proc() -> (i32, bool) {
    return 0, enabled
}

tries :: proc() -> bool {
    _ = maybe() or_return
    return true
}

reports :: proc() -> bool {
    ok := enabled
    return ok
}

clears_flag :: proc(x: i32) -> bool {
    ok := true
    if x > 0 {
        ok = false
    }
    return ok
}

named_status :: proc() -> (ok: bool) {
    ok = enabled
    return
}

delegates :: proc() -> bool {
    return sometimes(1)
}

Hooks :: struct {
    next: proc() -> bool,
}

hooks: Hooks

through_hook :: proc() -> bool {
    return hooks.next()
}

diverges :: proc() -> bool {
    panic("never returns")
}

via_diverges :: proc() -> bool {
    return diverges()
}

ping :: proc() -> bool {
    return pong()
}

pong :: proc() -> bool {
    return ping()
}

main :: proc() {
    always()
    branches(1)
    named_true()
    through()
    through_twice()
    inner_false()
    compares(1)
    flag()
    through_flag()
    widget()
    group_widget()
    reports()
    sometimes(1)
    clears_flag(1)
    tries()
    named_status()
    delegates()
    through_hook()
    diverges()
    via_diverges()
    ping()
}
`

@(test)
only_a_dropped_bool_that_can_signal_failure_is_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = STATUS_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    want := []string {
        "main.odin:157:5 `sometimes` returns a `bool` that this call drops",
        "main.odin:158:5 `clears_flag` returns a `bool` that this call drops",
        "main.odin:159:5 `tries` returns a `bool` that this call drops",
        "main.odin:160:5 `named_status` returns a `bool` that this call drops",
        "main.odin:161:5 `delegates` returns a `bool` that this call drops",
        "main.odin:162:5 `through_hook` returns a `bool` that this call drops",
        "main.odin:163:5 `diverges` returns a `bool` that this call drops",
        "main.odin:164:5 `via_diverges` returns a `bool` that this call drops",
        "main.odin:165:5 `ping` returns a `bool` that this call drops",
    }
    got := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(private = "file")
IMPORTED_SOURCE :: `package ui

current: i32

through_sibling :: proc() -> bool {
    return active()
}

pressed_none :: proc() -> bool {
    return current > 0
}

pressed_id :: proc(id: i32) -> bool {
    return current == id
}

pressed :: proc {
    pressed_none,
    pressed_id,
}

through_group :: proc() -> bool {
    return pressed()
}

through_chain :: proc() -> bool {
    return through_sibling()
}

check :: proc(x: i32) -> bool {
    if x > 0 {
        return true
    }
    return false
}

through_failing :: proc() -> bool {
    return check(1)
}
`

@(private = "file")
IMPORTED_HELPERS :: `package ui

active :: proc() -> bool {
    return current > 0
}
`

@(private = "file")
IMPORTED_APP :: `package main

import "../ui"

main :: proc() {
    ui.through_sibling()
    ui.through_group()
    ui.through_chain()
    ui.through_failing()
}
`

@(test)
a_proc_in_an_imported_package_is_judged_by_the_procs_it_returns :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {
            {path = "ui/ui.odin", text = IMPORTED_SOURCE},
            {path = "ui/helpers.odin", text = IMPORTED_HELPERS},
            {path = "app/main.odin", text = IMPORTED_APP},
        },
    )
    want := []string {
        "app/main.odin:9:5 `ui.through_failing` returns a `bool` that this call drops",
    }
    got := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(private = "file")
PREDICATE_SOURCE :: `package fx

accept :: proc(n: ^i32) -> bool {
    if n^ < 0 {
        return false
    }
    n^ += 1
    return true
}

reader_accept :: proc(n: ^i32) -> bool {
    if n^ < 0 {
        return false
    }
    n^ += 1
    return true
}

is_ready :: proc(n: i32) -> bool {
    if n < 0 {
        return false
    }
    return true
}

has_room :: proc(n: i32) -> bool {
    if n < 0 {
        return false
    }
    return true
}

load :: proc(n: ^i32) -> bool {
    if n^ < 0 {
        return false
    }
    n^ += 1
    return true
}

main :: proc() {
    n: i32
    accept(&n)
    reader_accept(&n)
    is_ready(n)
    has_room(n)
    load(&n)
}
`

@(test)
a_dropped_bool_from_an_accept_or_predicate_named_proc_is_not_reported :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = PREDICATE_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    want := []string{"main.odin:47:5 `load` returns a `bool` that this call drops"}
    got := rule_lines(&fx, .Unchecked_Error)
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}
