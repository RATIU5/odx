package odx

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
declarations :: proc(prefix: string, count: u32, params := "") -> string {
    b := strings.builder_make(context.temp_allocator)
    for i in 0 ..< count {
        fmt.sbprintf(&b, "%s%d :: proc(%s) {{}}\n", prefix, i, params)
    }
    return strings.to_string(b)
}

@(private = "file")
calls :: proc(pkg, prefix: string, count: u32, args := "") -> string {
    b := strings.builder_make(context.temp_allocator)
    for i in 0 ..< count {
        fmt.sbprintf(&b, "    %s.%s%d(%s)\n", pkg, prefix, i, args)
    }
    return strings.to_string(b)
}

@(private = "file")
library :: proc(name: string, parts: ..string) -> Fixture_File {
    head := fmt.tprintf("package %s\n\n", name)
    body := strings.concatenate(parts, context.temp_allocator)
    return {
        path = fmt.tprintf("%s/%s.odin", name, name),
        text = strings.concatenate({head, body}, context.temp_allocator),
    }
}

@(private = "file")
program :: proc(imports: []string, parts: ..string) -> Fixture_File {
    b := strings.builder_make(context.temp_allocator)
    _, _ = strings.write_string(&b, "package main\n\n")
    for name in imports {
        fmt.sbprintf(&b, "import \"../%s\"\n", name)
    }
    _, _ = strings.write_string(&b, "\nmain :: proc() {\n")
    for part in parts {
        _, _ = strings.write_string(&b, part)
    }
    _, _ = strings.write_string(&b, "}\n")
    return {path = "app/main.odin", text = strings.to_string(b)}
}

@(private = "file")
shallow_lines :: proc(t: ^testing.T, files: []Fixture_File) -> []string {
    fx, _ := checked_fixture(t, files)
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    sort_and_dedupe_findings(&result.findings)
    lines := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        if f.rule == .Shallow_Module {
            _, _ = append(&lines, fmt.tprintf("%s:%d:%d %s", f.path, f.line, f.col, f.message))
        }
    }
    return lines[:]
}

@(test)
a_package_is_shallow_when_it_shows_over_seven_procs_and_hides_no_more :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := shallow_lines(
        t,
        {
            library("wide", declarations("a", 9), declarations("h", 6)),
            library("deep", declarations("a", 8), declarations("h", 9)),
            library("few", declarations("a", 7)),
            program(
                {"wide", "deep", "few"},
                calls("wide", "a", 9),
                calls("deep", "a", 8),
                calls("few", "a", 7),
            ),
        },
    )
    want := []string{"wide/wide.odin:1:1 package `wide` is shallow: it shows 9 of its 15 procs"}
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
tests_test_files_and_forwarders_are_not_working_procs :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := shallow_lines(
        t,
        {
            library(
                "even",
                "import \"core:testing\"\n",
                declarations("a", 8),
                declarations("h", 7),
                "sink :: proc(n: int) {}\nforward :: proc(n: int) {\n    sink(n)\n}\n",
                "@(test)\ncheck :: proc(_: ^testing.T) {}\n",
            ),
            {path = "even/even_test.odin", text = "package even\n\nonly_in_tests :: proc() {}\n"},
            program({"even"}, calls("even", "a", 8)),
        },
    )
    want := []string{"even/even.odin:1:1 package `even` is shallow: it shows 8 of its 16 procs"}
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
calls_from_tests_or_from_the_package_itself_show_nothing :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    internal := strings.concatenate(
        {"drive :: proc() {\n", calls("internal", "a", 8), "}\n"},
        context.temp_allocator,
    )
    bare, _ := strings.replace_all(internal, "internal.", "", context.temp_allocator)
    in_test := strings.concatenate(
        {
            "package main\n\nimport \"../tested\"\nimport \"core:testing\"\n\n",
            "@(test)\ndrives :: proc(_: ^testing.T) {\n",
            calls("tested", "a", 8),
            "}\n",
        },
        context.temp_allocator,
    )
    in_test_file := strings.concatenate(
        {
            "package main\n\nimport \"../filed\"\n\nfrom_file :: proc() {\n",
            calls("filed", "a", 8),
            "}\n",
        },
        context.temp_allocator,
    )
    got := shallow_lines(
        t,
        {
            library("internal", declarations("a", 8), bare),
            library("tested", declarations("a", 8)),
            library("filed", declarations("a", 8)),
            program({"internal"}, "    internal.drive()\n"),
            {path = "app/drives.odin", text = in_test},
            {path = "app/app_test.odin", text = in_test_file},
        },
    )
    testing.expectf(t, len(got) == 0, "got %v", got)
}

@(test)
the_procs_of_a_type_count_as_one_thing :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    first := "T :: struct {}\n"
    second := "U :: struct {}\n"
    got := shallow_lines(
        t,
        {
            library("one_type", first, declarations("a", 8, "t: ^T")),
            library(
                "two_types",
                first,
                second,
                declarations("a", 4, "t: T"),
                declarations("b", 4, "u: ^U"),
            ),
            library("seven", first, declarations("a", 2, "t: T"), declarations("b", 6)),
            library("eight", first, declarations("a", 2, "t: T"), declarations("b", 7)),
            program(
                {"one_type", "two_types", "seven", "eight"},
                calls("one_type", "a", 8, "nil"),
                calls("two_types", "a", 4, "{}"),
                calls("two_types", "b", 4, "nil"),
                calls("seven", "a", 2, "{}"),
                calls("seven", "b", 6),
                calls("eight", "a", 2, "{}"),
                calls("eight", "b", 7),
            ),
        },
    )
    want := []string {
        "eight/eight.odin:1:1 package `eight` is shallow: it shows 9 of its 9 procs",
        "one_type/one_type.odin:1:1 package `one_type` is shallow: it shows 8 of its 8 procs",
    }
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
generic_procs_and_group_members_are_shown_by_a_call :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    extra :=
        "gen :: proc(x: $V) {}\npicked :: proc(x: string) {}\n" +
        "other :: proc(x: f32) {}\ngroup :: proc {\n    picked,\n    other,\n}\n"
    got := shallow_lines(
        t,
        {
            library("mixed", declarations("a", 6), extra),
            program(
                {"mixed"},
                calls("mixed", "a", 6),
                "    mixed.gen(1)\n    mixed.group(\"x\")\n",
            ),
        },
    )
    want := []string{"mixed/mixed.odin:1:1 package `mixed` is shallow: it shows 8 of its 9 procs"}
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}

@(test)
a_proc_declared_in_both_branches_of_a_when_is_counted_once :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    branch := declarations("a", 8)
    got := shallow_lines(
        t,
        {
            library(
                "twice",
                "when ODIN_DEBUG {\n",
                branch,
                "} else {\n",
                branch,
                "}\n",
                declarations("h", 8),
            ),
            program({"twice"}, calls("twice", "a", 8)),
        },
    )
    want := []string{"twice/twice.odin:1:1 package `twice` is shallow: it shows 8 of its 16 procs"}
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}
