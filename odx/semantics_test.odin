package odx

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:testing"

Fixture_File :: struct {
    path: string,
    text: string,
    link: string,
}

Fixture :: struct {
    root:     string,
    packages: [dynamic]Package,
}

@(private = "file")
MAIN_SOURCE :: `package fx

import sx "sub"
import "sub"

Holder :: struct {
    cb:    proc(x: int) -> bool,
    items: [dynamic]int,
}

two :: proc(a: int) -> (int, bool) {
    return a, true
}

gi :: proc(a: int) -> int {
    return a
}

gs :: proc(a: string) -> string {
    return a
}

grp :: proc{gi, gs}

main :: proc() {
    v, ok := two(1)
    _, _ = v, ok
    sub.run(1)
    sx.run(2)
    _ = grp(1)
    _ = grp("z")
    h: Holder
    _ = h.items
    _ = h.cb(3)
    when ODIN_OS == .Windows {
        untaken(1)
    }
}
`

@(private = "file")
SUB_SOURCE :: "package sub\n\nrun :: proc(a: int) -> (int, bool) {\n    return a, true\n}\n"

@(private = "file")
remove_semantics_dir :: proc(data: rawptr) {
    dir := cstring(data)
    _ = os.remove_all(string(dir))
    delete(dir, context.allocator)
}

checked_fixture :: proc(t: ^testing.T, files: []Fixture_File) -> (fx: Fixture, ok: bool) {
    allocator := context.temp_allocator
    odin, _, version_error := read_odin_version()
    testing.expect_value(t, version_error, nil)
    odin_root := read_odin_root(odin, allocator)
    testing.expect_value(t, odin_root.error, "")

    root, err := os.make_directory_temp("", "odx-sem-repo-*", allocator)
    testing.expect_value(t, err, nil)
    semantics_dir, semantics_err := os.make_directory_temp("", "odx-sem-out-*", allocator)
    testing.expect_value(t, semantics_err, nil)
    kept_dir, clone_err := strings.clone_to_cstring(semantics_dir, context.allocator)
    testing.expect_value(t, clone_err, nil)
    testing.cleanup(t, remove_semantics_dir, rawptr(kept_dir))
    kept_root, root_clone_err := strings.clone_to_cstring(root, context.allocator)
    testing.expect_value(t, root_clone_err, nil)
    testing.cleanup(t, remove_semantics_dir, rawptr(kept_root))
    fx.root = real_root(root, allocator)
    for f in files {
        path := fmt.aprintf("%s/%s", root, f.path, allocator = allocator)
        if dir_err := os.make_directory_all(filepath.dir(path)); dir_err != .Exist {
            testing.expect_value(t, dir_err, nil)
        }
        if f.link != "" {
            testing.expect_value(t, os.symlink(f.link, path), nil)
        } else {
            testing.expect_value(t, os.write_entire_file(path, f.text), nil)
        }
    }

    result: Result
    fx.packages = discover(root, {}, &result, allocator)
    budget: Child_Budget
    init_child_budget(&budget, 2)
    checks := start_compile(
        odin,
        odin_root.path,
        root,
        {},
        fx.packages[:],
        &budget,
        semantics_dir,
        allocator,
    )
    finish_compile(checks, fx.packages[:], &result, allocator)
    return fx, true
}

package_in :: proc(fx: Fixture, dir: string) -> ^Package {
    for &p in fx.packages {
        if p.dir == dir {
            return &p
        }
    }
    return nil
}

@(private = "file")
semantics_of :: proc(fx: Fixture, dir: string) -> (sem: Semantics, ok: bool) {
    pkg := package_in(fx, dir)
    if pkg == nil {
        return {}, false
    }
    return load_semantics(pkg.semantics[.Darwin_Arm64], context.temp_allocator)
}

@(private = "file")
file_in :: proc(pkg: ^Package, name: string) -> (file: Source_File, found: bool) {
    for f in pkg.files {
        if strings.has_suffix(f.path, name) {
            return f, true
        }
    }
    return {}, false
}

@(private = "file")
nth_item :: proc(file: Source_File, kind: IR_Item_Kind, name: string, nth := 0) -> IR_Item {
    seen := 0
    for item in file.ir.items {
        if item.kind == kind && item.name == name {
            if seen == nth {
                return item
            }
            seen += 1
        }
    }
    panic(fmt.tprintf("no %v item named %q", kind, name))
}

@(private = "file")
resolved :: proc(
    t: ^testing.T,
    fx: Fixture,
    sem: Semantics,
    pkg: ^Package,
    file: string,
    kind: IR_Item_Kind,
    name: string,
    nth := 0,
) -> (
    entity: Sem_Entity,
    index: u32,
    found: bool,
) {
    source, has_file := file_in(pkg, file)
    if !testing.expect(t, has_file, file) {
        return {}, 0, false
    }
    file_index, mapped := sem_file_index(sem, fx.root, source)
    if !testing.expectf(t, mapped, "%s is not in the semantics files", file) {
        return {}, 0, false
    }
    index, found = resolve_item(sem, file_index, nth_item(source, kind, name, nth))
    if found {
        entity = sem.entities[index]
    }
    return
}

@(test)
a_call_to_a_two_result_proc_resolves_to_that_proc :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {{path = "main.odin", text = MAIN_SOURCE}, {path = "sub/s.odin", text = SUB_SOURCE}},
    )
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    pkg := package_in(fx, ".")
    entity, index, found := resolved(t, fx, sem, pkg, "main.odin", .Call, "two")
    if !testing.expect(t, found, "the call didn't resolve") {
        return
    }
    testing.expect_value(t, entity.name, "two")
    testing.expect_value(t, entity.pkg, "fx")
    testing.expect_value(t, entity_kind(sem, index), Sem_Kind.Procedure)
    results := proc_results(sem, index)
    testing.expect(t, slice.equal(results, []string{"int", "bool"}), fmt.tprintf("%v", results))
    type, has_type := entity_type(sem, index)
    if testing.expect(t, has_type, "no type") {
        testing.expect_value(t, sem.types[type].text, "proc(int) -> (int, bool)")
    }
}

@(test)
a_call_through_an_import_alias_resolves_like_the_unaliased_call :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {{path = "main.odin", text = MAIN_SOURCE}, {path = "sub/s.odin", text = SUB_SOURCE}},
    )
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    pkg := package_in(fx, ".")
    plain, plain_index, plain_found := resolved(t, fx, sem, pkg, "main.odin", .Call, "sub.run")
    aliased, aliased_index, aliased_found := resolved(
        t,
        fx,
        sem,
        pkg,
        "main.odin",
        .Call,
        "sx.run",
    )
    if !testing.expect(t, plain_found && aliased_found, "a call didn't resolve") {
        return
    }
    testing.expect_value(t, plain.name, "run")
    testing.expect_value(t, plain.pkg, "sub")
    testing.expect_value(t, aliased_index, plain_index)
    testing.expect_value(t, len(proc_results(sem, aliased_index)), 2)

    via_selector, _, selector_found := resolved(t, fx, sem, pkg, "main.odin", .Selector, "run", 1)
    testing.expect(t, selector_found, "the selector didn't resolve")
    testing.expect_value(t, via_selector.name, aliased.name)
}

@(test)
a_proc_group_call_resolves_to_the_member_the_compiler_picked :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {{path = "main.odin", text = MAIN_SOURCE}, {path = "sub/s.odin", text = SUB_SOURCE}},
    )
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    pkg := package_in(fx, ".")
    first, _, first_found := resolved(t, fx, sem, pkg, "main.odin", .Call, "grp", 0)
    second, _, second_found := resolved(t, fx, sem, pkg, "main.odin", .Call, "grp", 1)
    if testing.expect(t, first_found && second_found, "a group call didn't resolve") {
        testing.expect_value(t, first.name, "gi")
        testing.expect_value(t, second.name, "gs")
        testing.expect_value(t, first.kind, Sem_Kind.Procedure)
    }
}

@(test)
a_field_and_a_proc_typed_field_resolve_with_their_types :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {{path = "main.odin", text = MAIN_SOURCE}, {path = "sub/s.odin", text = SUB_SOURCE}},
    )
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    pkg := package_in(fx, ".")
    items, items_index, items_found := resolved(t, fx, sem, pkg, "main.odin", .Selector, "items")
    callback, callback_index, callback_found := resolved(
        t,
        fx,
        sem,
        pkg,
        "main.odin",
        .Call,
        "h.cb",
    )
    if !testing.expect(t, items_found && callback_found, "a use didn't resolve") {
        return
    }
    testing.expect_value(t, items.kind, Sem_Kind.Field)
    testing.expect_value(t, items.name, "items")
    testing.expect_value(t, callback.kind, Sem_Kind.Field)
    results := proc_results(sem, callback_index)
    testing.expect(t, slice.equal(results, []string{"bool"}), fmt.tprintf("%v", results))
    testing.expect_value(t, len(proc_results(sem, items_index)), 0)

    holder: u32
    for e, i in sem.entities {
        if e.name == "Holder" && e.kind == .Type {
            holder = u32(i)
        }
    }
    fields := entity_fields(sem, holder)
    if testing.expect_value(t, len(fields), 2) {
        testing.expect_value(t, fields[0].name, "cb")
        testing.expect_value(t, fields[1].name, "items")
    }
}

@(test)
an_identifier_in_an_untaken_when_branch_is_not_found :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {{path = "main.odin", text = MAIN_SOURCE}, {path = "sub/s.odin", text = SUB_SOURCE}},
    )
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    pkg := package_in(fx, ".")
    _, _, found := resolved(t, fx, sem, pkg, "main.odin", .Call, "untaken")
    testing.expect(t, !found, "the call in the untaken branch resolved")
    _, _, taken := resolved(t, fx, sem, pkg, "main.odin", .Call, "two")
    testing.expect(t, taken, "a call in the taken code didn't resolve")
}

@(test)
a_type_error_still_leaves_semantics_that_resolve :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package fx

f :: proc() -> int {
    return 1
}

main :: proc() {
    bad: int = "s"
    _ = f()
}
`
    fx, _ := checked_fixture(t, {{path = "main.odin", text = source}})
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    entity, _, found := resolved(t, fx, sem, package_in(fx, "."), "main.odin", .Call, "f")
    testing.expect(t, found, "the call didn't resolve")
    testing.expect_value(t, entity.name, "f")
}

@(test)
a_symlinked_file_maps_through_its_link_target :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    real := "package fx\n\nf :: proc() -> int {\n    return 1\n}\n\ng :: proc() {\n    _ = f()\n}\n"
    fx, _ := checked_fixture(
        t,
        {
            {path = "store/real.odin", text = real},
            {path = "fx/link.odin", link = "../store/real.odin"},
            {path = "fx/main.odin", text = "package fx\n\nmain :: proc() {\n}\n"},
        },
    )
    pkg := package_in(fx, "fx")
    if !testing.expect(t, pkg != nil, "no fx package") {
        return
    }
    link, has_link := file_in(pkg, "link.odin")
    if !testing.expect(t, has_link && link.link_target != "", "the link wasn't discovered") {
        return
    }
    sem, loaded := semantics_of(fx, "fx")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    entity, _, found := resolved(t, fx, sem, pkg, "link.odin", .Call, "f")
    testing.expect(t, found, "the call in the linked file didn't resolve")
    testing.expect_value(t, entity.name, "f")
}

@(test)
a_file_the_compiler_never_read_has_no_semantics_file_index :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = "package fx\n\nx :: 1\n"}})
    sem, loaded := semantics_of(fx, ".")
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }
    _, mapped := sem_file_index(sem, fx.root, Source_File{path = "elsewhere.odin"})
    testing.expect(t, !mapped, "a file that isn't in the package was mapped")
}

@(test)
a_missing_or_garbled_file_does_not_load :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    dir, err := os.make_directory_temp("", "odx-sem-json-*", context.allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(dir)

    _, ok := load_semantics(fmt.tprintf("%s/absent.json", dir), context.allocator)
    testing.expect(t, !ok, "a missing file loaded")

    cases := []struct {
        name: string,
        text: string,
        want: bool,
    } {
        {"empty", "", false},
        {"garbage", "not json at all", false},
        {"truncated", `{"version":1,"files":["a.odin"`, false},
        {
            "wrong version",
            `{"version":2,"files":[],"types":[],"entities":[],"exported":[]}`,
            false,
        },
        {"no version", `{"files":[],"types":[],"entities":[],"exported":[]}`, false},
        {"minimal", `{"version":1,"files":[],"types":[],"entities":[],"exported":[]}`, true},
        {
            "unknown fields",
            `{"version":1,"extra":{"a":[1]},"files":[],"types":[],"entities":[],"exported":[]}`,
            true,
        },
        {
            "entity file out of range",
            fmt.tprintf(
                `{{"version":1,"files":[],"types":[],"entities":[%s],"exported":[]}}`,
                `{"name":"x","kind":"Variable","pkg":"","file":3,"offset":0,"type":-1}`,
            ),
            false,
        },
        {
            "use of a missing entity",
            fmt.tprintf(
                `{{"version":1,"files":["a"],"types":[],"entities":[],"exported":[%s]}}`,
                `{"file":0,"uses":[1,0],"definitions":[]}`,
            ),
            false,
        },
        {
            "odd use pairs",
            fmt.tprintf(
                `{{"version":1,"files":["a"],"types":[],"entities":[],"exported":[%s]}}`,
                `{"file":0,"uses":[1],"definitions":[]}`,
            ),
            false,
        },
    }
    for c, i in cases {
        path := fmt.tprintf("%s/%d.json", dir, i)
        testing.expect_value(t, os.write_entire_file(path, c.text), nil)
        _, loaded := load_semantics(path, context.allocator)
        testing.expectf(t, loaded == c.want, "%s: loaded %v, want %v", c.name, loaded, c.want)
    }
}

@(test)
proc_results_come_from_the_type_text :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    dir, err := os.make_directory_temp("", "odx-sem-json-*", context.allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(dir)

    types := []string {
        "int",
        "proc()",
        "proc(int) -> bool",
        `proc "c" (int, proc(int) -> (int, bool)) -> (int, Error)`,
        "proc($T) -> $T",
        "proc(..any, string, bool) -> int",
        "proc_state",
        "proc() -> (proc(int) -> int)",
        "proc() -> [dynamic]int",
        "proc() -> map[string]int",
        "proc() -> struct {a: int, b: bool}",
        "proc() -> (struct {a: int, b: bool}, [2]int)",
    }
    want := [][]string {
        {},
        {},
        {"bool"},
        {"int", "Error"},
        {"$T"},
        {"int"},
        {},
        {"proc(int) -> int"},
        {"[dynamic]int"},
        {"map[string]int"},
        {"struct {a: int, b: bool}"},
        {"struct {a: int, b: bool}", "[2]int"},
    }
    b := strings.builder_make(context.temp_allocator)
    _, _ = strings.write_string(&b, `{"version":1,"files":[],"entities":[`)
    for _, i in types {
        if i > 0 {
            _, _ = strings.write_byte(&b, ',')
        }
        fmt.sbprintf(
            &b,
            `{{"name":"e%d","kind":"Variable","pkg":"","file":-1,"offset":-1,"type":%d}}`,
            i,
            i,
        )
    }
    _, _ = strings.write_string(&b, `],"exported":[],"types":[`)
    for text, i in types {
        if i > 0 {
            _, _ = strings.write_byte(&b, ',')
        }
        fmt.sbprintf(&b, "%q", text)
    }
    _, _ = strings.write_string(&b, "]}")
    path := fmt.tprintf("%s/types.json", dir)
    testing.expect_value(t, os.write_entire_file(path, strings.to_string(b)), nil)

    sem, ok := load_semantics(path, context.allocator)
    if !testing.expect(t, ok, "the semantics didn't load") {
        return
    }
    for text, i in types {
        got := proc_results(sem, u32(i))
        testing.expectf(t, slice.equal(got, want[i]), "%s: got %v, want %v", text, got, want[i])
    }
}

@(test)
most_calls_in_the_odx_package_resolve :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    allocator := context.temp_allocator
    odin, _, version_error := read_odin_version()
    testing.expect_value(t, version_error, nil)

    repo := filepath.dir(strings.trim_right(#directory, "/"))
    dir := fmt.aprintf("%s/odx", repo, allocator = allocator)
    out, out_err := os.make_directory_temp("", "odx-sem-self-*", allocator)
    testing.expect_value(t, out_err, nil)
    defer _ = os.remove_all(out)
    path := fmt.aprintf("%s/odx.json", out, allocator = allocator)
    command := check_command(
        odin,
        dir,
        Package{dir = "odx", name = "odx", status = .Strict},
        .Darwin_Arm64,
        true,
        {},
        path,
        allocator,
    )
    _, _, _, exec_err := os.process_exec({command = command}, allocator)
    testing.expect_value(t, exec_err, nil)
    sem, loaded := load_semantics(path, allocator)
    if !testing.expect(t, loaded, "the semantics didn't load") {
        return
    }

    root := real_root(repo, allocator)
    entries, list_err := os.read_all_directory_by_path(dir, allocator)
    testing.expect_value(t, list_err, nil)
    calls, hits := u32(0), u32(0)
    for entry in entries {
        if !strings.has_suffix(entry.name, ".odin") {
            continue
        }
        source, read_err := os.read_entire_file(entry.fullpath, allocator)
        testing.expect_value(t, read_err, nil)
        tree, parse_error := parse_source(string(source), allocator)
        if parse_error != nil {
            continue
        }
        file := Source_File {
            path = fmt.aprintf("odx/%s", entry.name, allocator = allocator),
            ir   = lower_file(tree, allocator),
        }
        index, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        for item in file.ir.items {
            if item.kind == .Call {
                calls += 1
                _, found := resolve_item(sem, index, item)
                hits += u32(found)
            }
        }
    }
    testing.expect(t, calls > 1000, fmt.tprintf("only %d calls were joined", calls))
    testing.expect(t, hits * 100 > calls * 80, fmt.tprintf("%d of %d calls resolved", hits, calls))
}

entity_fields :: proc(sem: Semantics, entity: u32) -> []Sem_Field {
    e := sem.entities[entity]
    return sem.fields[e.first_field:e.first_field + e.field_count]
}
