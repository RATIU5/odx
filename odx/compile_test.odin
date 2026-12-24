package odx

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file", rodata)
STRICT_FLAGS := [?]string {
    "-no-entry-point",
    "-collection:libs=/repo/libs",
    "-define:DEBUG=true",
    "-vet",
    "-vet-cast",
    "-strict-style",
    "-vet-nil-deref",
    "-vet-uninitialized",
    "-vet-atomic-access",
    "-vet-packages:bar",
    "-strict-style-packages:bar",
}

@(private = "file")
Check_Case :: struct {
    name:   string,
    pkg:    Package,
    strict: bool,
    target: Target,
    want:   []string,
}

@(private = "file")
expect_check_command :: proc(t: ^testing.T, config: Config, base: []string, c: Check_Case) {
    got := check_command(
        "/bin/odin",
        "/repo/foo",
        c.pkg,
        c.target,
        c.strict,
        config,
        "",
        context.temp_allocator,
    )
    want := slice.concatenate([][]string{base, c.want}, context.temp_allocator)
    testing.expectf(
        t,
        slice.equal(got, want),
        "%s:\ngot  %s\nwant %s",
        c.name,
        strings.join(got, " ", context.temp_allocator),
        strings.join(want, " ", context.temp_allocator),
    )
}

@(test)
check_command_scopes_strict_flags_by_package_name :: proc(t: ^testing.T) {
    config: Config
    config.collections = make([dynamic]Collection, context.temp_allocator)
    config.defines = make([dynamic]Define, context.temp_allocator)
    _, _ = append(&config.collections, Collection{"libs", "/repo/libs"})
    _, _ = append(&config.defines, Define{"DEBUG", "true"})
    base := []string {
        "/bin/odin",
        "check",
        "/repo/foo",
        "-json-errors",
        "-max-error-count:10000",
        "-thread-count:1",
        "-ignore-unused-defineables",
    }

    cases := []Check_Case {
        {
            "strict, named by its package clause",
            Package{dir = "foo", name = "bar", status = .Strict},
            true,
            .Linux_Amd64,
            slice.concatenate(
                [][]string{{"-target:linux_amd64"}, STRICT_FLAGS[:]},
                context.temp_allocator,
            ),
        },
        {
            "pending, without strict flags and without warnings",
            Package{dir = "foo", name = "bar", status = .Pending},
            false,
            .Darwin_Arm64,
            {
                "-target:darwin_arm64",
                "-no-entry-point",
                "-collection:libs=/repo/libs",
                "-define:DEBUG=true",
                "-ignore-warnings",
            },
        },
        {
            "pending, with strict flags",
            Package{dir = "foo", name = "bar", status = .Pending},
            true,
            .Darwin_Arm64,
            slice.concatenate(
                [][]string{{"-target:darwin_arm64"}, STRICT_FLAGS[:]},
                context.temp_allocator,
            ),
        },
        {
            "package main, which keeps its entry point",
            Package{dir = "foo", name = "main", status = .Pending},
            false,
            .Darwin_Arm64,
            {
                "-target:darwin_arm64",
                "-collection:libs=/repo/libs",
                "-define:DEBUG=true",
                "-ignore-warnings",
            },
        },
    }
    for c in cases {
        expect_check_command(t, config, base, c)
    }
}

// The compiler answers an empty name with `Flag missing for 'vet-packages'` and reads no file.
@(test)
check_command_leaves_out_the_package_flags_for_a_package_without_a_name :: proc(t: ^testing.T) {
    got := check_command(
        "/bin/odin",
        "/repo/foo",
        Package{dir = "foo", status = .Strict},
        .Darwin_Arm64,
        true,
        {},
        "",
        context.temp_allocator,
    )
    want := []string {
        "/bin/odin",
        "check",
        "/repo/foo",
        "-json-errors",
        "-max-error-count:10000",
        "-thread-count:1",
        "-ignore-unused-defineables",
        "-target:darwin_arm64",
        "-no-entry-point",
        "-vet",
        "-vet-cast",
        "-strict-style",
        "-vet-nil-deref",
        "-vet-uninitialized",
        "-vet-atomic-access",
    }
    testing.expectf(
        t,
        slice.equal(got, want),
        "got  %s\nwant %s",
        strings.join(got, " ", context.temp_allocator),
        strings.join(want, " ", context.temp_allocator),
    )
}

@(test)
check_command_exports_the_semantics_of_a_strict_check_only :: proc(t: ^testing.T) {
    pkg := Package {
        dir    = "foo",
        name   = "bar",
        status = .Strict,
    }
    path := "/run/0-darwin_arm64.json"
    strict := check_command(
        "/bin/odin",
        "/repo/foo",
        pkg,
        .Darwin_Arm64,
        true,
        {},
        path,
        context.temp_allocator,
    )
    n := len(strict)
    testing.expect_value(t, strict[n - 2], "-export-semantics:json")
    testing.expect_value(t, strict[n - 1], "-export-semantics-file:/run/0-darwin_arm64.json")

    loose := check_command(
        "/bin/odin",
        "/repo/foo",
        pkg,
        .Darwin_Arm64,
        false,
        {},
        path,
        context.temp_allocator,
    )
    for arg in loose {
        testing.expectf(t, !strings.has_prefix(arg, "-export-semantics"), "got %s", arg)
    }
}

@(test)
fresh_semantics_path_removes_a_file_left_at_the_path :: proc(t: ^testing.T) {
    allocator := context.temp_allocator
    dir, err := os.make_directory_temp("", "odx-semantics-*", allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(dir)

    a := fresh_semantics_path(dir, 3, .Linux_Amd64, allocator)
    b := fresh_semantics_path(dir, 3, .Darwin_Arm64, allocator)
    c := fresh_semantics_path(dir, 4, .Linux_Amd64, allocator)
    testing.expect_value(t, a, fmt.tprintf("%s/3-linux_amd64.json", dir))
    testing.expect(t, a != b && a != c && b != c, "each package and target needs its own path")

    testing.expect_value(t, os.write_entire_file(a, "stale"), nil)
    testing.expect_value(t, fresh_semantics_path(dir, 3, .Linux_Amd64, allocator), a)
    testing.expect(t, !os.exists(a), "the stale file is still there")
}

@(test)
finish_compile_records_where_a_strict_check_wrote_the_semantics :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    allocator := context.temp_allocator

    odin, _, version_error := read_odin_version()
    testing.expect_value(t, version_error, nil)
    odin_root := read_odin_root(odin, allocator)
    testing.expect_value(t, odin_root.error, "")

    root, err := os.make_directory_temp("", "odx-semantics-repo-*", allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(root)
    semantics_dir, semantics_err := os.make_directory_temp("", "odx-semantics-*", allocator)
    testing.expect_value(t, semantics_err, nil)
    defer _ = os.remove_all(semantics_dir)
    for d in ([]string{"good", "broken", "loose"}) {
        testing.expect_value(t, os.make_directory(fmt.tprintf("%s/%s", root, d)), nil)
        source := fmt.tprintf("package %s\n\nx :: 1\n", d)
        if d == "broken" {
            source = "package broken\n\nx :: proc( {\n"
        }
        testing.expect_value(
            t,
            os.write_entire_file(fmt.tprintf("%s/%s/a.odin", root, d), source),
            nil,
        )
    }

    compiled := Compiled {
        targets = {.Darwin_Arm64},
    }
    packages := []Package {
        {dir = "good", name = "good", status = .Strict, compile = compiled},
        {dir = "broken", name = "broken", status = .Strict, compile = compiled},
        {dir = "loose", name = "loose", status = .Pending, compile = compiled},
    }
    budget: Child_Budget
    init_child_budget(&budget, 2)
    checks := start_compile(
        odin,
        odin_root.path,
        root,
        {},
        packages,
        &budget,
        semantics_dir,
        allocator,
    )
    result: Result
    finish_compile(checks, packages, &result, allocator)

    good := packages[0].semantics[.Darwin_Arm64]
    testing.expect_value(t, good, fmt.tprintf("%s/0-darwin_arm64.json", semantics_dir))
    testing.expect(t, os.exists(good), "the compiler wrote no file")
    testing.expect_value(t, packages[0].semantics[.Linux_Amd64], "")
    testing.expect_value(t, packages[1].semantics[.Darwin_Arm64], "")
    testing.expect_value(
        t,
        packages[2].semantics[.Darwin_Arm64],
        fmt.tprintf("%s/2-darwin_arm64.json", semantics_dir),
    )
}

@(test)
link_name_clash_drops_only_a_foreign_procedure_at_the_other_position :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    dir, err := os.make_directory_temp("", "odx-link-name-*", allocator)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(dir)
    path := fmt.aprintf("%s/decls.odin", dir, allocator = allocator)
    source := `package decls

foreign import libc "system:c"

foreign libc {
	top :: proc() -> i32 ---
}

when ODIN_OS == .Darwin {
	foreign libc {
		nested :: proc() -> i32 ---
		nested_var: i32
	}
} else {
	foreign libc {
		in_else :: proc() -> i32 ---
	}
}

@(export, link_name="defined")
defined :: proc "c" () {}
`
    testing.expect_value(t, os.write_entire_file(path, source), nil)
    foreign_decls := make(map[string][]Position, 0, allocator)

    cases := []struct {
        name:     string,
        other_at: string,
        want:     bool,
    } {
        {"a top-level foreign procedure", "(6:2)", true},
        {"a foreign procedure in a when block", "(11:3)", true},
        {"a foreign procedure in an else block", "(16:3)", true},
        {"a foreign variable", "(12:3)", false},
        {"a definition", "(21:1)", false},
        {"no declaration at the position", "(6:3)", false},
    }
    for c in cases {
        entry := Compiler_Entry {
            kind     = .Error,
            file     = "/elsewhere/a.odin",
            line     = 1,
            col      = 1,
            messages = {
                "Non-unique linking name for procedure 'x'",
                fmt.tprintf("\tother at %s%s", path, c.other_at),
            },
        }
        got := clashes_with_foreign_procedure(entry, &foreign_decls, allocator)
        testing.expectf(t, got == c.want, "%s: got %v, want %v", c.name, got, c.want)
    }
    other := Compiler_Entry {
        kind     = .Error,
        file     = "/elsewhere/a.odin",
        line     = 1,
        col      = 1,
        messages = {"Cannot convert", fmt.tprintf("\tother at %s(6:2)", path)},
    }
    testing.expect(t, !clashes_with_foreign_procedure(other, &foreign_decls, allocator))
}

@(test)
write_stderr_tail_quotes_the_last_lines_of_what_the_child_wrote :: proc(t: ^testing.T) {
    quote :: proc(stderr: string) -> string {
        b := strings.builder_make(context.temp_allocator)
        write_stderr_tail(&b, stderr)
        return strings.to_string(b)
    }
    numbered :: proc(count: u32) -> string {
        b := strings.builder_make(context.temp_allocator)
        for i in 1 ..= count {
            fmt.sbprintf(&b, "line %d\n", i)
        }
        return strings.to_string(b)
    }
    testing.expect_value(t, quote(""), "; stderr was empty")
    testing.expect_value(t, quote("\r\n\n"), "; stderr was empty")
    testing.expect_value(t, quote("a\nb\n"), "; stderr:\n\ta\n\tb")
    testing.expect_value(
        t,
        len(strings.split_lines(quote(numbered(40)), context.temp_allocator)),
        41,
    )
    testing.expect(t, strings.has_prefix(quote(numbered(40)), "; stderr:\n\tline 1\n"))

    many := quote(numbered(41))
    testing.expect(
        t,
        strings.has_prefix(many, "; the last 40 of its 41 stderr lines:\n\tline 2\n\tline 3\n"),
        many[:min(len(many), 80)],
    )
    testing.expect(t, strings.has_suffix(many, "\n\tline 41"), "the last line is missing")
}
