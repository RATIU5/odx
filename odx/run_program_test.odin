package odx

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
main_file :: proc(
    path: string,
    privacy: IR_Privacy,
    name := "main",
    first_line: u32 = 4,
) -> Source_File {
    file := Source_File {
        path    = path,
        targets = ALL_TARGETS,
        parsed  = true,
    }
    file.ir.decls = make([dynamic]IR_Decl, context.temp_allocator)
    _, _ = append(
        &file.ir.decls,
        IR_Decl {
            name = name,
            kind = .Proc,
            privacy = privacy,
            parent = NO_DECL,
            first_line = first_line,
            col = 1,
        },
    )
    return file
}

@(private = "file")
main_package :: proc(dir, name: string, files: ..Source_File) -> Package {
    pkg := Package {
        dir     = dir,
        name    = name,
        compile = Compiled{ALL_TARGETS},
        files   = make([dynamic]Source_File, context.temp_allocator),
    }
    _, _ = append(&pkg.files, ..files)
    return pkg
}

@(test)
the_one_package_with_a_public_main_is_the_program :: proc(t: ^testing.T) {
    packages := []Package {
        main_package("lib", "lib", main_file("lib/lib.odin", .Public, "helper")),
        main_package("app", "main", main_file("app/main.odin", .Public)),
    }
    index, message := select_run_package(packages, "", context.temp_allocator)
    testing.expect_value(t, message, "")
    testing.expect_value(t, index, 1)
}

@(test)
a_main_inside_a_file_level_when_is_found :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    tree, parse_error := parse_source(
        "package main\n\nwhen ODIN_DEBUG {\n    main :: proc() {}\n}\n",
        context.allocator,
    )
    assert(parse_error == nil)
    file := Source_File {
        path    = "app/main.odin",
        targets = ALL_TARGETS,
        parsed  = true,
        ir      = lower_file(tree, context.allocator),
    }
    pkg := main_package("app", "main", file)
    testing.expect_value(t, main_anchor(pkg), Run_Anchor{"app/main.odin", 4, 5})
}

@(test)
a_package_named_other_than_main_is_not_a_candidate :: proc(t: ^testing.T) {
    packages := []Package{main_package("lib", "lib", main_file("lib/lib.odin", .Public))}
    _, message := select_run_package(packages, "", context.temp_allocator)
    testing.expect_value(
        t,
        message,
        "odx run needs a public `main` in a package directory; no package has one",
    )
}

@(test)
a_private_main_or_a_nested_main_or_a_skipped_package_is_not_a_candidate :: proc(t: ^testing.T) {
    nested := main_file("n/main.odin", .Public)
    nested.ir.decls[0].parent = 0
    skipped := main_package("s", "main", main_file("s/main.odin", .Public))
    skipped.compile = Skipped{}
    notmain := main_file("k/main.odin", .Public, "main_two")
    unparsed := main_file("u/main.odin", .Public)
    unparsed.parsed = false
    packages := []Package {
        main_package("p", "main", main_file("p/main.odin", .Package)),
        main_package("f", "main", main_file("f/main.odin", .File)),
        main_package("n", "main", nested),
        skipped,
        main_package("k", "main", notmain),
        main_package("u", "main", unparsed),
    }
    _, message := select_run_package(packages, "", context.temp_allocator)
    testing.expect_value(
        t,
        message,
        "odx run needs a public `main` in a package directory; no package has one",
    )
}

@(test)
several_candidates_without_a_dir_are_listed :: proc(t: ^testing.T) {
    packages := []Package {
        main_package("b", "main", main_file("b/main.odin", .Public)),
        main_package(".", "main", main_file("main.odin", .Public)),
    }
    _, message := select_run_package(packages, "", context.temp_allocator)
    testing.expect_value(
        t,
        message,
        "odx run found several packages with a public `main`: b, .; name one with `odx run DIR`",
    )
}

@(test)
a_dir_picks_its_candidate_among_several_and_must_be_one :: proc(t: ^testing.T) {
    packages := []Package {
        main_package("a", "main", main_file("a/main.odin", .Public)),
        main_package("b", "main", main_file("b/main.odin", .Public)),
        main_package("c", "main", main_file("c/main.odin", .Package)),
    }
    index, message := select_run_package(packages, "b", context.temp_allocator)
    testing.expect_value(t, message, "")
    testing.expect_value(t, index, 1)

    _, message = select_run_package(packages, "c", context.temp_allocator)
    testing.expect_value(
        t,
        message,
        "odx run needs a public `main` in a package directory; 'c' has none",
    )
}

@(test)
the_anchor_is_the_main_decl :: proc(t: ^testing.T) {
    pkg := main_package(
        "app",
        "main",
        main_file("app/util.odin", .Public, "helper"),
        main_file("app/main.odin", .Public, "main", 9),
    )
    testing.expect_value(t, main_anchor(pkg), Run_Anchor{"app/main.odin", 9, 1})
}

@(test)
a_dir_argument_is_taken_from_the_working_directory_to_the_repo :: proc(t: ^testing.T) {
    cases := []struct {
        cwd, dir: string,
        want:     string,
        inside:   bool,
    } {
        {"/repo", "app", "app", true},
        {"/repo", "./app/", "app", true},
        {"/repo/tools", "../app", "app", true},
        {"/repo/tools", ".", "tools", true},
        {"/repo", ".", ".", true},
        {"/repo", "/repo/app/sub", "app/sub", true},
        {"/repo", "..", "", false},
        {"/repo", "../other", "", false},
        {"/repo", "/elsewhere", "", false},
        {"/repo", "/repository", "", false},
    }
    for c in cases {
        got, inside := repo_relative_dir("/repo", c.cwd, c.dir, context.temp_allocator)
        testing.expectf(
            t,
            got == c.want && inside == c.inside,
            "%q from %q: got %q %v, want %q %v",
            c.dir,
            c.cwd,
            got,
            inside,
            c.want,
            c.inside,
        )
    }
}

@(test)
the_wrapper_imports_the_collection_root_whatever_the_directory_is_called :: proc(t: ^testing.T) {
    text := string(RUN_WRAPPER)
    testing.expect(t, strings.has_prefix(text, "package odx_run\n"))
    testing.expect(t, strings.contains(text, `import u "odxuser:."`))
    testing.expect(t, strings.contains(text, "u.main()"))
    testing.expect(t, strings.contains(text, `"ODX_REPORT"`))
    testing.expect(t, strings.contains(text, RUN_REPORT_HEADER))
}

@(test)
the_build_command_builds_the_wrapper_for_the_host_with_the_config_flags :: proc(t: ^testing.T) {
    config: Config
    config.collections = make([dynamic]Collection, context.temp_allocator)
    config.defines = make([dynamic]Define, context.temp_allocator)
    _, _ = append(&config.collections, Collection{"shared", "/repo/shared"})
    _, _ = append(&config.defines, Define{"MODE", "fast"})
    got := run_build_command(
        "/bin/odin",
        "/tmp/run/wrapper",
        "/tmp/run/program",
        "/repo",
        config,
        false,
        context.temp_allocator,
    )
    want := []string {
        "/bin/odin",
        "build",
        "/tmp/run/wrapper",
        "-out:/tmp/run/program",
        "-debug",
        "-ignore-unused-defineables",
        "-collection:odxuser=/repo",
        "-collection:shared=/repo/shared",
        "-define:MODE=fast",
    }
    testing.expect_value(t, len(got), len(want))
    for arg, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], arg)
        }
    }
}

@(test)
a_build_that_ends_badly_is_an_error_that_quotes_the_compiler :: proc(t: ^testing.T) {
    cases := []struct {
        end:  Child_End,
        want: string,
    } {
        {Child_End{status = Exited{0}}, ""},
        {Child_End{error = "couldn't start: nope"}, "couldn't start: nope"},
        {Child_End{timed_out = true}, "timed out after 120 s"},
        {Child_End{status = Signaled{11}}, "died by signal 11"},
        {
            Child_End {
                status = Exited{1},
                captured = {.Stdout = "", .Stderr = "a.odin(1:1) Error: nope\n"},
            },
            "exited 1; its output:\n\ta.odin(1:1) Error: nope",
        },
    }
    for c in cases {
        run, _ := read_build_end(c.end, context.temp_allocator)
        testing.expect_value(t, run.error, c.want)
    }
}

@(test)
the_program_environment_replaces_any_report_variable :: proc(t: ^testing.T) {
    env := []string{"A=1", "ODX_REPORT=/old", "B=2", "ODX_REPORT_X=3"}
    got := with_report_env(env, "/tmp/report", context.temp_allocator)
    want := []string{"A=1", "B=2", "ODX_REPORT_X=3", "ODX_REPORT=/tmp/report"}
    testing.expect_value(t, len(got), len(want))
    for entry, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], entry)
        }
    }
}

@(test)
the_sanitizer_flag_is_added_to_the_program_build_when_the_preflight_passed :: proc(t: ^testing.T) {
    got := run_build_command("/bin/odin", "/w", "/p", "/repo", {}, true, context.temp_allocator)
    testing.expect(t, slice.contains(got, "-sanitize:address"))
}

@(test)
the_sanitizer_options_follow_the_users_own_and_replace_the_variable :: proc(t: ^testing.T) {
    env := []string{"A=1", "ASAN_OPTIONS=halt_on_error=1", "B=2"}
    got := with_sanitizer_env(env, "/tmp/logs/log", context.temp_allocator)
    want := []string {
        "A=1",
        "B=2",
        "ASAN_OPTIONS=halt_on_error=1:detect_leaks=0:log_path='/tmp/logs/log'",
    }
    testing.expect_value(t, len(got), len(want))
    for entry, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], entry)
        }
    }
}

@(test)
a_build_directory_has_a_bundle_marker_above_the_binary :: proc(t: ^testing.T) {
    temporary_dir, binary_dir, err := make_build_dir(
        "odx-build-dir-test-*",
        context.temp_allocator,
    )
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(temporary_dir)
    testing.expect_value(t, binary_dir, fmt.tprintf("%s/bin", temporary_dir))
    testing.expect(t, os.is_dir(binary_dir))
    plist, read_err := os.read_entire_file(
        fmt.tprintf("%s/Info.plist", temporary_dir),
        context.temp_allocator,
    )
    testing.expect_value(t, read_err, nil)
    testing.expect(t, strings.contains(string(plist), "CFBundleIdentifier"))
}
