package odx

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:testing"
import "core:time"

// git can't hold a FIFO, so no golden case can. Opening one waits for a writer that never comes.
// odx:ignore time-in-test the clock bounds a wait that would hang on a fifo
@(test)
discovery_never_opens_a_fifo :: proc(t: ^testing.T) {
    testing.set_fail_timeout(t, 20 * time.Second)
    context.allocator = context.temp_allocator

    root, err := os.make_directory_temp("", "odx-special-*", context.allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(root)
    pkg_dir := fmt.aprintf("%s/pkg", root, allocator = context.temp_allocator)
    testing.expect_value(t, os.make_directory(pkg_dir), nil)
    valid := fmt.aprintf("%s/a.odin", pkg_dir, allocator = context.temp_allocator)
    testing.expect_value(t, os.write_entire_file(valid, "package pkg\n\nVALUE :: 1\n"), nil)
    mode := posix.mode_t{.IRUSR, .IWUSR}
    testing.expect_value(
        t,
        os.make_directory(fmt.aprintf("%s/only", root, allocator = context.temp_allocator)),
        nil,
    )
    for fifo in ([]string{"pkg/x.odin", "pkg/.hidden.odin", "pipe", "only/lone.odin"}) {
        path := strings.clone_to_cstring(
            fmt.aprintf("%s/%s", root, fifo, allocator = context.temp_allocator),
            context.temp_allocator,
        )
        testing.expect_value(t, posix.mkfifo(path, mode), posix.result.OK)
    }
    testing.expect_value(
        t,
        os.symlink(
            "../pipe",
            fmt.aprintf("%s/y.odin", pkg_dir, allocator = context.temp_allocator),
        ),
        nil,
    )

    result: Result
    started := time.tick_now()
    packages := discover(root, {}, &result, context.allocator)
    took := time.tick_since(started)

    testing.expectf(t, took < time.Second, "discovery took %v", took)
    testing.expect_value(t, len(result.errors), 0)
    testing.expect_value(t, len(packages), 2)
    if len(packages) != 2 {
        return
    }
    // A package that holds nothing but the entry isn't skipped either, which is counted and never
    // failed.
    only, pkg := packages[0], packages[1]
    testing.expect_value(t, only.dir, "only")
    testing.expect_value(t, only.compile, Compile(Special_Entry{}))
    testing.expect_value(t, pkg.dir, "pkg")
    testing.expect_value(t, pkg.compile, Compile(Special_Entry{}))
    testing.expect_value(t, result.skipped, 0)
    testing.expect_value(t, len(result.notes), 0)

    got := strings.builder_make(context.temp_allocator)
    for file in pkg.files {
        for f in file.findings {
            fmt.sbprintf(
                &got,
                "%s:%d:%d: %s: %s\n",
                f.path,
                f.line,
                f.col,
                RULES[f.rule].id,
                f.message,
            )
        }
    }
    want :=
        "pkg/x.odin:1:1: parse-unsupported: odx can't read this file: it isn't a regular file\n" +
        "pkg/y.odin:1:1: parse-unsupported: odx can't read this file: it isn't a regular file\n"
    testing.expect_value(t, strings.to_string(got), want)
}

@(test)
dir_entry_kind_follows_a_link_only_to_learn_its_kind :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    root, err := os.make_directory_temp("", "odx-kinds-*", context.allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(root)
    at :: proc(root, name: string) -> string {
        return fmt.aprintf("%s/%s", root, name, allocator = context.temp_allocator)
    }
    testing.expect_value(t, os.make_directory(at(root, "dir.odin")), nil)
    testing.expect_value(t, os.write_entire_file(at(root, "file.odin"), "package a\n"), nil)
    testing.expect_value(t, os.write_entire_file(at(root, ".hidden.odin"), "package a\n"), nil)
    testing.expect_value(t, os.write_entire_file(at(root, "notes.txt"), ""), nil)
    links := []struct {
        target, name: string,
    } {
        {"file.odin", "to_file.odin"},
        {"dir.odin", "to_dir.odin"},
        {"nowhere.odin", "dangling.odin"},
        {"/dev/null", "to_device.odin"},
        {"/dev/null", "to_device.txt"},
        {"/dev/null", ".hidden_device.odin"},
    }
    for link in links {
        testing.expect_value(t, os.symlink(link.target, at(root, link.name)), nil)
    }

    // In name order, as `list_dir` returns them.
    want := []struct {
        name: string,
        kind: Dir_Entry_Kind,
    } {
        {".hidden.odin", .Dot_Source},
        {".hidden_device.odin", .Dot_Source},
        {"dangling.odin", .Source},
        {"dir.odin", .Dir},
        {"file.odin", .Source},
        {"notes.txt", .Other},
        {"to_device.odin", .Special_Source},
        {"to_device.txt", .Other},
        {"to_dir.odin", .Other},
        {"to_file.odin", .Source},
    }
    entries, list_err := list_dir(root, context.allocator)
    testing.expect_value(t, list_err, nil)
    if !testing.expect_value(t, len(entries), len(want)) {
        return
    }
    for entry, i in entries {
        got := dir_entry_kind(entry)
        testing.expect_value(t, entry.name, want[i].name)
        testing.expectf(
            t,
            got == want[i].kind,
            "%s: got %v, want %v",
            entry.name,
            got,
            want[i].kind,
        )
    }
}

@(test)
listed_dir_set_agrees_with_cleaning_each_dir_per_lookup :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    listed_by_cleaning_each :: proc(dirs: []string, rel: string) -> bool {
        for dir in dirs {
            if cleaned, _ := os.clean_path(dir, context.temp_allocator); cleaned == rel {
                return true
            }
        }
        return false
    }
    spellings := []string {
        "a",
        "./a",
        "a/",
        "a/../a",
        "a//",
        "a/b",
        "./a/b/",
        "a/b/..",
        "",
        ".",
        "./",
        "/",
        "/abs/a",
        "/abs/a/",
        "..",
        "../a",
        "a/../..",
        "b//c",
        "x/./y",
        "x/y",
    }
    combined := listed_dir_set(spellings, context.allocator)
    for rel in spellings {
        testing.expectf(
            t,
            (rel in combined) == listed_by_cleaning_each(spellings, rel),
            "%q: set disagrees with cleaning each dir",
            rel,
        )
        single := listed_dir_set({rel}, context.allocator)
        for probe in spellings {
            testing.expectf(
                t,
                (probe in single) == listed_by_cleaning_each({rel}, probe),
                "%q listed, probing %q: set disagrees with cleaning each dir",
                rel,
                probe,
            )
        }
    }
    empty := listed_dir_set({}, context.allocator)
    for probe in spellings {
        testing.expectf(t, probe not_in empty, "%q is listed by no dirs", probe)
    }
}

@(test)
discovery_lowers_each_parsed_file_into_ir_that_outlives_its_scratch :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    root, err := os.make_directory_temp("", "odx-ir-*", context.allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(root)
    pkg_dir := fmt.aprintf("%s/pkg", root, allocator = context.temp_allocator)
    testing.expect_value(t, os.make_directory(pkg_dir), nil)
    good := fmt.aprintf("%s/a.odin", pkg_dir, allocator = context.temp_allocator)
    testing.expect_value(
        t,
        os.write_entire_file(good, "package pkg\n\nanswer :: proc() {}\n"),
        nil,
    )
    bad := fmt.aprintf("%s/b.odin", pkg_dir, allocator = context.temp_allocator)
    testing.expect_value(t, os.write_entire_file(bad, "package pkg\n\nbroken :: proc( {\n"), nil)

    result: Result
    packages := discover(root, {}, &result, context.allocator)

    if !testing.expect_value(t, len(packages), 1) {
        return
    }
    files := packages[0].files
    if !testing.expect_value(t, len(files), 2) {
        return
    }
    testing.expect_value(t, files[0].parsed, true)
    if testing.expect_value(t, len(files[0].ir.decls), 1) {
        testing.expect_value(t, files[0].ir.decls[0].name, "answer")
        testing.expect_value(t, files[0].ir.decls[0].kind, IR_Decl_Kind.Proc)
    }
    testing.expect_value(t, files[0].ir.source, "package pkg\n\nanswer :: proc() {}\n")
    testing.expect_value(t, files[1].parsed, false)
    testing.expect_value(t, len(files[1].ir.decls), 0)
    testing.expect_value(t, files[1].ir.source, "")
}
