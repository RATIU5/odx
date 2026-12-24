package odx

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

@(test)
binding_covers_the_lines_each_fixture_expects :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    for name in ([]string{"fx.odin", "fx2.odin", "fx3.odin"}) {
        path := fmt.aprintf(
            "tests/fixtures/ignore-binding/%s",
            name,
            allocator = context.temp_allocator,
        )
        data, read_err := os.read_entire_file(path, context.allocator)
        if !testing.expectf(t, read_err == nil, "%s: %v", path, read_err) {
            continue
        }
        source := string(data)
        tree, parse_error := parse_source(source, context.allocator)
        if !testing.expectf(t, parse_error == nil, "%s doesn't parse: %v", path, parse_error) {
            continue
        }
        line_starts := make_line_starts(source, context.allocator)
        b := make_binder(source, line_starts, tree, context.allocator)
        checked := 0
        for start, i in line_starts {
            end := line_starts[i + 1] if i + 1 < len(line_starts) else u32(len(source))
            line := source[start:end]
            marker := strings.index(line, "// odx:ignore")
            if marker < 0 {
                continue
            }
            expect_at := strings.index(line, "EXPECT=")
            if !testing.expectf(
                t,
                expect_at >= 0,
                "%s:%d: an ignore with no EXPECT=",
                path,
                i + 1,
            ) {
                continue
            }
            want := strings.trim_space(line[expect_at + len("EXPECT="):])
            covers, bound := bind(b, start + u32(marker), context.allocator, context.allocator)
            got := format_runs(covers) if bound else "none"
            testing.expectf(t, got == want, "%s:%d: covers %s, want %s", path, i + 1, got, want)
            checked += 1
        }
        testing.expectf(t, checked > 0, "%s has no EXPECT= ignores", path)
    }
}

@(private = "file")
format_runs :: proc(runs: []Line_Run) -> string {
    b := strings.builder_make(context.allocator)
    for run, i in runs {
        if i > 0 {
            _, _ = strings.write_byte(&b, ',')
        }
        if run.first == run.last {
            fmt.sbprintf(&b, "%d", run.first)
        } else {
            fmt.sbprintf(&b, "%d-%d", run.first, run.last)
        }
    }
    return strings.to_string(b)
}

@(private = "file")
read_source :: proc(t: ^testing.T, source: string) -> Source_File {
    file := Source_File {
        path   = "p.odin",
        parsed = true,
    }
    tree, parse_error := parse_source(source, context.allocator)
    defer free(tree, context.allocator)
    testing.expectf(t, parse_error == nil, "%q doesn't parse: %v", source, parse_error)
    package_offset := i64(strings.index(source, "package p"))
    read_ignores(&file, source, tree, package_offset, context.allocator, context.allocator)
    return file
}

@(test)
file_ignore_covers_every_line_and_the_rules_of_all :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    file := read_source(t, "package p\n\nA :: 1\n// odx:ignore-file a generated table\nB :: 2\n")
    above := read_source(t, "// odx:ignore all r\npackage p\n")

    testing.expect_value(t, len(file.findings), 0)
    if !testing.expect_value(t, len(file.ignores), 1) || len(above.ignores) != 1 {
        return
    }
    testing.expect_value(t, file.ignores[0].reason, "a generated table")
    testing.expect_value(t, file.ignores[0].line, 4)
    testing.expect_value(t, format_runs(file.ignores[0].covers), "1-4294967295")
    testing.expect_value(t, file.ignores[0].rules, above.ignores[0].rules)
    testing.expect(t, .Test_Failed not_in file.ignores[0].rules)
}

@(test)
file_ignore_needs_a_reason_and_its_own_line :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    sources := [?]string {
        "package p\n// odx:ignore-file\n",
        "package p\n// odx:ignore-file   \n",
        "package p\nA :: 1 // odx:ignore-file r\n",
    }
    for source in sources {
        file := read_source(t, source)
        testing.expectf(t, len(file.ignores) == 0, "%q: ignores %v", source, file.ignores)
        if testing.expectf(t, len(file.findings) == 1, "%q: %v", source, file.findings) {
            testing.expect_value(t, file.findings[0].rule, Rule.Ignore_Invalid)
        }
    }
}

@(test)
line_ignore_wins_over_a_file_ignore :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    Case :: struct {
        lines:       []u32,
        file_unused: bool,
    }
    for c in ([]Case{{{4}, true}, {{4, 1}, false}, {{4, 6}, false}}) {
        source :=
            "package p\n\n// odx:ignore line-length a URL\nA :: 1\n" +
            "// odx:ignore-file r\nB :: 2\n"
        pkg := Package {
            files = make([dynamic]Source_File, context.allocator),
        }
        _, _ = append(&pkg.files, read_source(t, source))
        pkg.files[0].resolved = true
        result: Result
        for line in c.lines {
            add_rule_finding(
                &result,
                &pkg,
                Finding{path = "p.odin", line = line, col = 1, rule = .Line_Length},
            )
        }
        packages := [1]Package{pkg}

        apply_ignores(packages[:], &result)

        testing.expect_value(t, result.ignored, u32(len(c.lines)))
        if c.file_unused {
            if testing.expectf(t, len(result.findings) == 1, "%v: %v", c, result.findings) {
                testing.expect_value(t, result.findings[0].rule, Rule.Ignore_Unused)
                testing.expect_value(t, result.findings[0].line, 5)
            }
        } else {
            testing.expectf(t, len(result.findings) == 0, "%v: %v", c, result.findings)
        }
    }
}
