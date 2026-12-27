package odx

import "core:fmt"
import "core:mem/virtual"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
ACCOUNT :: `package fx

Account :: struct {
    balance: int,
    notes:   [dynamic]int,
    seal:    int,
}

open :: proc() -> Account {
    return {}
}

close :: proc(a: ^Account) {
    a.seal = 1
}
`

@(private = "file")
with_account :: proc(extra: string) -> Fixture_File {
    return {
        path = "bank.odin",
        text = strings.concatenate({ACCOUNT, extra}, context.temp_allocator),
    }
}

@(private = "file")
leak_lines :: proc(t: ^testing.T, files: []Fixture_File) -> []string {
    fx, _ := checked_fixture(t, files)
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    apply_ignores(fx.packages[:], &result)
    sort_and_dedupe_findings(&result.findings)
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        if f.rule == .Field_Leak {
            _, _ = append(&lines, fmt.tprintf("%s:%d:%d %s", f.path, f.line, f.col, f.message))
        }
    }
    return lines[:]
}

@(private = "file")
leak :: proc(path: string, line: u32, type, field, writer: string) -> string {
    return fmt.tprintf(
        "%s:%d:1 field `%s` of `%s` is mutated outside `%s`, by `%s`",
        path,
        line,
        field,
        type,
        type,
        writer,
    )
}

@(private = "file")
expect_leaks :: proc(t: ^testing.T, got, want: []string, loc := #caller_location) {
    testing.expectf(t, slice.equal(got, want), "got %#v", got, loc = loc)
}

@(test)
a_field_written_by_a_proc_outside_the_type_is_reported_once_at_the_struct :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := leak_lines(
        t,
        {
            with_account(
                "\nfee :: proc(n: int, a: ^Account) {\n    a.balance -= n\n}\n" +
                "tip :: proc(n: int, a: ^Account) {\n    a.balance = n\n}\n",
            ),
        },
    )
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "balance", "fee")})
}

@(private = "file")
WRITES_SOURCE :: `package fx

Box :: struct {
    set:          int,
    added:        int,
    indexed:      [dynamic]int,
    nested:       [dynamic][4]int,
    appended:     [dynamic]int,
    cleared:      [dynamic]int,
    resized:      [dynamic]int,
    reserved:     [dynamic]int,
    popped:       [dynamic]int,
    injected:     [dynamic]int,
    assigned:     [dynamic]int,
    ordered:      [dynamic]int,
    unordered:    [dynamic]int,
    keyed:        map[int]int,
    deleted:      [dynamic]int,
    inner:        [2][dynamic]int,
    paired:       int,
    dotted:       [dynamic]int,
    seal:         int,
}

close :: proc(b: ^Box) {
    b.seal = 1
}

poke :: proc(n: int, b: ^Box) {
    b.set = n
    b.added += n
    b.indexed[0] = n
    b.nested[0][1] = n
    append(&b.appended, n)
    clear(&b.cleared)
    _ = resize(&b.resized, n)
    _ = reserve(&b.reserved, n)
    _ = pop(&b.popped)
    _, _ = inject_at(&b.injected, 0, n)
    _, _ = assign_at(&b.assigned, 0, n)
    ordered_remove(&b.ordered, 0)
    unordered_remove(&b.unordered, 0)
    _, _ = delete_key(&b.keyed, n)
    _ = delete(b.deleted)
    append(&b.inner[0], n)
    x: int
    x, (b.paired) = n, n
    _ = x
    append(array = &b.dotted, arg = n)
}
`

@(test)
assignments_and_mutating_builtins_count_as_writes :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := leak_lines(t, {{path = "box.odin", text = WRITES_SOURCE}})
    fields := []string {
        "added",
        "appended",
        "assigned",
        "cleared",
        "deleted",
        "dotted",
        "indexed",
        "injected",
        "inner",
        "keyed",
        "nested",
        "ordered",
        "paired",
        "popped",
        "reserved",
        "resized",
        "set",
        "unordered",
    }
    want := make([]string, len(fields), context.allocator)
    for field, i in fields {
        want[i] = leak("box.odin", 3, "Box", field, "poke")
    }
    expect_leaks(t, got, want)
}

@(test)
reads_literals_and_addresses_passed_elsewhere_are_not_writes :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := leak_lines(
        t,
        {
            with_account(
                `
sink :: proc(p: ^int) {}
clear :: proc(p: ^[dynamic]int) {}

look :: proc(n: int, a: ^Account) -> int {
    sink(&a.balance)
    clear(&a.notes)
    copied: [dynamic]int
    append(&copied, a.balance)
    append(&copied, ..a.notes[:])
    a_copy := Account{balance = n}
    return a.balance + len(copied) + a_copy.balance
}
`,
            ),
        },
    )
    expect_leaks(t, got, {})
}

@(test)
the_procs_of_the_type_and_of_its_slices_are_inside :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    inside := `
by_value :: proc(a: Account) {
    a.notes[0] = 1
}

by_pointer :: proc(a: ^Account) {
    a.balance = 1
}

by_slice :: proc(all: []Account) {
    all[0].balance = 1
}

by_dynamic :: proc(all: [dynamic]Account) {
    all[0].balance = 1
}

by_dynamic_pointer :: proc(all: ^[dynamic]Account) {
    all[0].balance = 1
}

by_pointer_slice :: proc(all: []^Account) {
    all[0].balance = 1
}

make_one :: proc(a: ^Account) -> ^Account {
    a.balance = 1
    return a
}

outsider :: proc(n: int, a: ^Account) {
    append(&a.notes, n)
}
`
    got := leak_lines(t, {with_account(inside)})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "notes", "outsider")})
}

@(test)
a_struct_that_holds_the_type_may_write_its_fields :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    holders := `
Pointer_Holder :: struct {
    one: ^Account,
}

Slice_Holder :: struct {
    many: []Account,
}

Dynamic_Holder :: struct {
    many: [dynamic]^Account,
}

Map_Holder :: struct {
    many: map[int]Account,
}

Array_Holder :: struct {
    many: [2]Account,
}

Far_Holder :: struct {
    near: []Near,
}

Near :: union {
    Account,
}

Named :: distinct [dynamic]Account

Named_Holder :: struct {
    many: Named,
}

Inline_Holder :: struct {
    inline: struct {
        one: Account,
    },
}

a :: proc(h: ^Pointer_Holder) {
    h.one.balance = 1
}

b :: proc(h: Slice_Holder) {
    h.many[0].balance = 1
}

c :: proc(h: ^Dynamic_Holder) {
    h.many[0].balance = 1
}

d :: proc(h: ^Map_Holder) {
    account := &h.many[0]
    account.balance = 1
}

e :: proc(h: ^Array_Holder) {
    h.many[0].balance = 1
}

f :: proc(h: ^Far_Holder, a: ^Account) {
    a.balance = len(h.near)
}

g :: proc(h: ^Named_Holder, a: ^Account) {
    a.balance = len(h.many)
}

i :: proc(h: ^Inline_Holder) {
    h.inline.one.balance = 1
}

Stranger :: struct {
    callback: proc(a: ^Account),
    count:    int,
}

outsider :: proc(s: ^Stranger, a: ^Account) {
    append(&a.notes, s.count)
}
`
    got := leak_lines(t, {with_account(holders)})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "notes", "outsider")})
}

@(test)
a_slice_of_holders_does_not_pass_its_right_to_write_on :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `
Ledger :: struct {
    accounts: []Account,
    open:     bool,
    name:     string,
}

shut :: proc(l: ^Ledger) {
    l.open = false
}

sweep :: proc(all: []Ledger) {
    all[0].open = true
    all[0].accounts[0].balance = 1
}
`
    got := leak_lines(t, {with_account(source)})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "balance", "sweep")})
}

@(test)
a_proc_literal_belongs_to_the_type_of_its_own_first_parameter :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `
Ledger :: struct {
    accounts: []Account,
    name:     string,
}

worker :: proc($V: typeid) -> proc(a: ^Account) {
    return proc(a: ^Account) {
            a.balance = 1
        }
}

start :: proc() {
    step := proc(l: ^Ledger) {
        l.accounts[0].balance = 2
    }
    step(nil)
    worker(int)(nil)
}

leaky :: proc(a: ^int, account: ^Account) {
    step := proc(a: ^Account) {
        a.balance = 3
    }
    step(account)
    append(&account.notes, 1)
}
`
    got := leak_lines(t, {with_account(source)})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "notes", "leaky")})
}

@(private = "file")
OWN_LOCALS_SOURCE :: `
visit :: proc(data: rawptr) {
    a := (^Account)(data)
    a.balance = 1
}

visit_cast :: proc(data: rawptr) {
    a := cast(^Account)data
    a.balance = 1
}

zeroed :: proc() {
    a: Account
    a.balance = 1
}

literal :: proc() {
    a := Account{}
    b := &Account{}
    c: Account = {}
    a.balance = 1
    b.balance = 1
    c.balance = 1
}

allocated :: proc(allocator := context.allocator) -> bool {
    a := new(Account, allocator)
    b := new_clone(Account{}, allocator) or_else nil
    a.balance = 1
    b.balance = 1
    return true
}

named :: proc() -> (out: [dynamic]Account) {
    out[0].balance = 1
    return
}

derived :: proc() {
    all: [4]Account
    one: Account
    first := &all[0]
    second := &one
    first.balance = 1
    second.balance = 1
    for &each in all {
        each.balance = 1
    }
    for &each in all[1:] {
        each.balance = 1
    }
}

made :: proc(allocator := context.allocator) {
    all := make([]Account, 1, allocator)
    all[0].balance = 1
}

find :: proc() -> ^int {
    return nil
}

borrowed :: proc(n: int, all: []Account) {
    other := find_account()
    other.notes[0] = n
    for &each in all {
        each.notes[0] = n
    }
}

find_account :: proc() -> ^Account {
    return nil
}

pointer_first :: proc(n: int) {
    a: ^Account
    a = find_account()
    a.seal = n
}
`

@(test)
casts_to_the_type_and_locals_it_made_are_inside :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := leak_lines(t, {with_account(OWN_LOCALS_SOURCE)})
    want := []string {
        leak("bank.odin", 3, "Account", "notes", "borrowed"),
        leak("bank.odin", 3, "Account", "seal", "pointer_first"),
    }
    expect_leaks(t, got, want)
}

@(test)
a_struct_whose_fields_are_all_used_outside_is_plain_data :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := leak_lines(
        t,
        {
            with_account(
                `
report :: proc(n: int, a: ^Account) -> int {
    a.balance = n
    return a.seal + len(a.notes)
}
`,
            ),
        },
    )
    expect_leaks(t, got, {})
}

@(test)
a_struct_whose_own_procs_touch_no_field_is_plain_data :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package fx

Pair :: struct {
    left:  int,
    right: int,
}

fresh :: proc() -> (p: Pair) {
    p.right = 1
    return
}

show :: proc(p: Pair) {}

poke :: proc(n: int, p: ^Pair) {
    p.left = n
}
`
    got := leak_lines(t, {{path = "pair.odin", text = source}})
    expect_leaks(t, got, {})
}

@(test)
tests_and_test_files_neither_write_nor_read :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    in_test := `
@(test)
checks :: proc(_: ^testing.T) {
    a := new(Account)
    a.balance = a.seal
}
`
    bank := strings.concatenate(
        {"package fx\n\nimport \"core:testing\"\n", ACCOUNT[len("package fx\n"):], in_test},
        context.temp_allocator,
    )
    in_file := "package fx\n\npoke :: proc(n: int, a: ^Account) {\n    a.notes[0] = n\n}\n"
    got := leak_lines(
        t,
        {{path = "bank.odin", text = bank}, {path = "bank_test.odin", text = in_file}},
    )
    expect_leaks(t, got, {})

    writer := "\npoke :: proc(n: int, a: ^Account) {\n    a.balance = n\n}\n"
    got = leak_lines(
        t,
        {
            {path = "bank.odin", text = bank},
            {
                path = "poke.odin",
                text = strings.concatenate({"package fx\n", writer}, context.temp_allocator),
            },
        },
    )
    expect_leaks(t, got, {leak("bank.odin", 5, "Account", "balance", "poke")})
}

@(test)
other_packages_are_outside_unless_they_hold_or_make_the_type :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    bank := strings.concatenate(
        {"package bank\n", ACCOUNT[len("package fx\n"):]},
        context.temp_allocator,
    )
    app := `package app

import "../bank"

Teller :: struct {
    account: ^bank.Account,
}

serve :: proc(t: ^Teller) {
    t.account.balance = 1
}

build :: proc() -> (a: ^bank.Account) {
    a.balance = 1
    return
}

adopt :: proc(data: rawptr) {
    a := (^bank.Account)(data)
    a.balance = 1
}

poke :: proc(a: ^bank.Account) {
    a.notes[0] = 1
}
`
    got := leak_lines(
        t,
        {{path = "bank/bank.odin", text = bank}, {path = "app/app.odin", text = app}},
    )
    expect_leaks(t, got, {leak("bank/bank.odin", 3, "Account", "notes", "poke")})
}

@(test)
generic_structs_are_matched_by_their_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    list := `package list

List :: struct($V: typeid) {
    values: [dynamic]V,
    count:  int,
    seal:   int,
}

push :: proc(l: ^List($V), v: V) {
    append(&l.values, v)
    l.count += 1
    l.seal = 1
}

reset :: proc(l: ^List(int)) {
    l.count = 0
}
`
    app := `package app

import "../list"

use :: proc(n: int) {
    l: ^list.List(int)
    list.push(l, n)
    list.reset(l)
    l = nil
    steal(l)
}

steal :: proc(l: ^list.List(int)) {
    l.count = 2
}
`
    got := leak_lines(
        t,
        {{path = "list/list.odin", text = list}, {path = "app/app.odin", text = app}},
    )
    expect_leaks(t, got, {leak("list/list.odin", 3, "List", "count", "steal")})
}

@(test)
a_field_resolves_to_its_own_struct_and_a_when_block_proc_is_judged :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    other := `
Other :: struct {
    balance: int,
}

poke :: proc(n: int, o: ^Other) {
    o.balance = n
}

when size_of(int) > 0 {
    guarded :: proc(n: int, a: ^Account) {
        a.balance = n
    }
}
`
    got := leak_lines(t, {with_account(other)})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "balance", "guarded")})
}

@(test)
one_ignore_on_the_struct_covers_every_field :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    poke := "\npoke :: proc(n: int, a: ^Account) {\n    a.balance = n\n    a.notes[0] = n\n}\n"
    private, _ := strings.replace(
        ACCOUNT,
        "Account :: struct {",
        "@(private)\nAccount :: struct {",
        1,
        context.temp_allocator,
    )
    got := leak_lines(
        t,
        {
            {
                path = "bank.odin",
                text = strings.concatenate({private, poke}, context.temp_allocator),
            },
        },
    )
    expect_leaks(
        t,
        got,
        {
            leak("bank.odin", 4, "Account", "balance", "poke"),
            leak("bank.odin", 4, "Account", "notes", "poke"),
        },
    )

    ignored, _ := strings.replace(
        private,
        "@(private)",
        "// odx:ignore field-leak the ledger writes it\n@(private)",
        1,
        context.temp_allocator,
    )
    got = leak_lines(
        t,
        {
            {
                path = "bank.odin",
                text = strings.concatenate({ignored, poke}, context.temp_allocator),
            },
        },
    )
    expect_leaks(t, got, {})
}

@(test)
a_proc_of_a_type_in_the_same_circle_is_inside :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package fx

Account :: struct {
    balance: int,
    seal:    int,
    ledger:  ^Ledger,
}
Ledger :: struct {
    total: int,
}

close :: proc(a: ^Account) {
    a.seal = 1
}

post :: proc(l: ^Ledger, a: ^Account) {
    a.balance = l.total
}
`
    got := leak_lines(t, {{path = "bank.odin", text = source}})
    expect_leaks(t, got, {})

    open, _ := strings.replace(source, "    ledger:  ^Ledger,\n", "", 1, context.allocator)
    got = leak_lines(t, {{path = "bank.odin", text = open}})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "balance", "post")})

    free, _ := strings.replace(
        source,
        "l: ^Ledger, a: ^Account",
        "n: int, a: ^Account",
        1,
        context.allocator,
    )
    free, _ = strings.replace(free, "l.total", "n", 1, context.allocator)
    free = strings.concatenate(
        {free, "\nread :: proc(l: ^Ledger, a: ^Account) {\n    _ = l.total\n}\n"},
        context.allocator,
    )
    got = leak_lines(t, {{path = "bank.odin", text = free}})
    expect_leaks(t, got, {leak("bank.odin", 3, "Account", "balance", "post")})
}

@(private = "file")
RING :: `package tool

Ring :: struct($T: typeid) {
    head: i32,
    data: [4]T,
}

ring_push :: proc(r: ^Ring($T), v: T) {
    r.data[r.head] = v
    r.head += 1
}

smash :: proc(n: i32, r: ^Ring(i32)) {
    r.head = n
}

fill :: proc(n: i32, r: ^Ring(i32)) {
    ring_push(r, n + 1)
}
`

@(test)
a_generic_type_is_judged_in_each_of_two_packages_with_one_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := leak_lines(
        t,
        {{path = "x/tool/t.odin", text = RING}, {path = "y/tool/t.odin", text = RING}},
    )
    expect_leaks(
        t,
        got,
        {
            leak("x/tool/t.odin", 3, "Ring", "head", "smash"),
            leak("y/tool/t.odin", 3, "Ring", "head", "smash"),
        },
    )
}

@(test)
judging_many_field_uses_keeps_scratch_memory_small :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    facts := field_facts({}, context.temp_allocator)
    CHAIN :: 1000
    for i in 0 ..< CHAIN {
        held := make([dynamic]Decl_Key, context.temp_allocator)
        _, _ = append(&held, Decl_Key{"chain.odin", u32(i + 1)})
        facts.holds[{"chain.odin", u32(i)}] = held
    }
    field, user := Decl_Key{"other.odin", 1}, Decl_Key{"other.odin", 2}
    facts.field_structs[field] = {"other.odin", 3}
    facts.procs[user] = {
        name  = "reader",
        owned = {"chain.odin", 0},
    }
    for _ in 0 ..< 200 {
        _, _ = append(&facts.uses, Field_Use{field = field, user = user})
    }
    arena: virtual.Arena
    testing.expect_value(t, virtual.arena_init_growing(&arena), nil)
    defer virtual.arena_destroy(&arena)
    result: Result
    add_field_leak_findings({}, &result, facts, {}, virtual.arena_allocator(&arena))
    testing.expect_value(t, len(result.findings), 0)
    testing.expectf(t, arena.total_used < 1 << 20, "used %d bytes", arena.total_used)
}

@(test)
a_package_global_written_inside_its_own_package_is_not_a_leak :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    bank := strings.concatenate(
        {
            "package bank\n",
            ACCOUNT[len("package fx\n"):],
            "\nstate: Account\n\nfee :: proc(n: int) {\n    state.balance -= n\n}\n",
        },
        context.temp_allocator,
    )
    app := `package app

import "../bank"

poke :: proc() {
    bank.state.notes = nil
}
`
    got := leak_lines(
        t,
        {{path = "bank/bank.odin", text = bank}, {path = "app/app.odin", text = app}},
    )
    expect_leaks(t, got, {leak("bank/bank.odin", 3, "Account", "notes", "poke")})
}

@(test)
a_proc_used_as_a_value_has_a_forced_signature_and_is_inside :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    bank := strings.concatenate(
        {"package bank\n", ACCOUNT[len("package fx\n"):]},
        context.temp_allocator,
    )
    app := `package app

import "../bank"

Hook :: proc(a: ^bank.Account)

hooks: [2]Hook

style :: proc(a: ^bank.Account) {
    a.balance = 1
}

reset :: proc(a: ^bank.Account) {
    a.notes = nil
}

install :: proc() {
    hooks[0] = style
    reset(nil)
}
`
    got := leak_lines(
        t,
        {{path = "bank/bank.odin", text = bank}, {path = "app/app.odin", text = app}},
    )
    expect_leaks(t, got, {leak("bank/bank.odin", 3, "Account", "notes", "reset")})
}

@(test)
a_proc_literal_passed_as_an_argument_has_a_forced_signature_and_is_inside :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    bank := strings.concatenate(
        {"package bank\n", ACCOUNT[len("package fx\n"):]},
        context.temp_allocator,
    )
    app := `package app

import "../bank"

Hook :: proc(a: ^bank.Account)

register :: proc(h: Hook) {
    h(nil)
}

install :: proc() {
    register(proc(a: ^bank.Account) {
        a.balance = 1
    })
    register(h = proc(a: ^bank.Account) {
        a.balance = 2
    })
}

other :: proc() {
    f := proc(a: ^bank.Account) {
        a.notes = nil
    }
    f(nil)
}
`
    got := leak_lines(
        t,
        {{path = "bank/bank.odin", text = bank}, {path = "app/app.odin", text = app}},
    )
    expect_leaks(t, got, {leak("bank/bank.odin", 3, "Account", "notes", "other")})
}

@(test)
an_init_proc_has_a_fixed_signature_and_is_inside :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    bank := strings.concatenate(
        {"package bank\n", ACCOUNT[len("package fx\n"):]},
        context.temp_allocator,
    )
    app := `package app

import "../bank"

account: bank.Account

@(init)
setup :: proc "contextless" () {
    account.balance = 1
}

reset :: proc() {
    account.notes = nil
}
`
    got := leak_lines(
        t,
        {{path = "bank/bank.odin", text = bank}, {path = "app/app.odin", text = app}},
    )
    expect_leaks(t, got, {leak("bank/bank.odin", 3, "Account", "notes", "reset")})
}
