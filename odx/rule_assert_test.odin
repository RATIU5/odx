package odx

import "core:fmt"
import "core:strings"
import "core:testing"

@(private = "file")
Own_Case :: struct {
    name:            string,
    source:          string,
    package_asserts: []string,
    reports:         u32,
}

@(private = "file")
OWN :: " :: proc(ok: bool) {}\n"

@(private = "file", rodata)
OWN_AT_PACKAGE_CASES := [?]Own_Case {
    {"same file", "assert" + OWN + "f :: proc(a: bool) {\n    assert(a && a)\n}", nil, 0},
    {"declared after", "f :: proc(a: bool) {\n    ensure(a && a)\n}\nensure" + OWN, nil, 0},
    {"another file", "f :: proc(a: bool) {\n    assert(a && a)\n}", {"assert"}, 0},
    {"another name", "f :: proc(a: bool) {\n    ensure(a && a)\n}", {"assert"}, 1},
    {
        "a file-scope when",
        "when ODIN_DEBUG {\n    assert" +
        OWN +
        "}\n" +
        "f :: proc(a: bool) {\n    assert(a && a)\n}",
        nil,
        0,
    },
    {
        "a foreign procedure",
        "foreign lib {\n    assert :: proc(ok: bool) ---\n}\n" +
        "f :: proc(a: bool) {\n    assert(a && a)\n}",
        nil,
        0,
    },
    {
        "an alias of the real one",
        "import rt \"base:runtime\"\nassert :: rt.assert\n" +
        "f :: proc(a: bool) {\n    assert(a && a)\n}",
        nil,
        1,
    },
    {
        "the user's package named log",
        "import \"../log\"\nf :: proc(a: bool) {\n    log.assert(a && a)\n}",
        nil,
        0,
    },
    {
        "the user's collection named fmt",
        "import \"mine:fmt\"\nf :: proc(a: bool) {\n    fmt.assertf(a && a, \"m\")\n}",
        nil,
        0,
    },
    {
        "the user's package named runtime",
        "import \"runtime\"\nf :: proc(a: bool) {\n    runtime.assert(a && a)\n}",
        nil,
        0,
    },
    {"no import", "f :: proc(a: bool) {\n    log.assert(a && a)\n}", nil, 0},
}

@(private = "file", rodata)
OWN_LOCAL_CASES := [?]Own_Case {
    {
        "a local constant used before it",
        "f :: proc(a: bool) {\n    assert(a && a)\n    assert" + OWN + "}",
        nil,
        0,
    },
    {
        "a local constant in a nested literal",
        "f :: proc(a: bool) {\n    assert" +
        OWN +
        "    g := proc(a: bool) {\n        assert(a && a)\n    }\n}",
        nil,
        0,
    },
    {
        "a local constant's block ends",
        "f :: proc(a: bool) {\n    {\n        assert" + OWN + "    }\n    assert(a && a)\n}",
        nil,
        1,
    },
    {
        "a local variable after it",
        "f :: proc(a: bool, g: proc(_: bool)) {\n    assert := g\n    assert(a && a)\n}",
        nil,
        0,
    },
    {
        "a local variable before it",
        "f :: proc(a: bool, g: proc(_: bool)) {\n    assert(a && a)\n    assert := g\n}",
        nil,
        1,
    },
    {
        "a local variable and a nested literal",
        "f :: proc(a: bool, g: proc(_: bool)) {\n    assert := g\n" +
        "    h := proc(a: bool) {\n        assert(a && a)\n    }\n}",
        nil,
        1,
    },
    {"a parameter", "f :: proc(a: bool, assert: proc(_: bool)) {\n    assert(a && a)\n}", nil, 0},
    {
        "a parameter's procedure ends",
        "f :: proc(assert: proc(_: bool)) {}\ng :: proc(a: bool) {\n    assert(a && a)\n}",
        nil,
        1,
    },
}

@(private = "file", rodata)
REAL_ASSERT_NAMES := [?]string {
    "assert",
    "assert_contextless",
    "ensure",
    "ensure_contextless",
    "runtime.assert",
    "runtime.assert_contextless",
    "runtime.ensure",
    "runtime.ensure_contextless",
    "fmt.assertf",
    "fmt.ensuref",
    "log.assert",
    "log.assertf",
    "log.ensure",
    "log.ensuref",
}

@(private = "file", rodata)
ALIAS_CASES := [?]Own_Case {
    {"a local constant", "f :: proc() {\n    x :: assert\n}", nil, 1},
    {"a file-scope variable", "x := assert", nil, 1},
    {"an assignment", "f :: proc(x: proc(_: bool)) {\n    x := x\n    x = assert\n}", nil, 1},
    {"parentheses", "x :: (assert)", nil, 1},
    {"two at once", "f :: proc() {\n    x, y := assert, ensure\n}", nil, 2},
    {"a parameter's default", "f :: proc(x := assert) {}", nil, 1},
    {"an aliased core import", "import rt \"base:runtime\"\nx :: rt.assert", nil, 1},
    {"the same name", "import rt \"base:runtime\"\nassert :: rt.assert", nil, 1},
    {"a call", "f :: proc(a: bool) {\n    assert(a)\n    x := f\n    x(assert(a))\n}", nil, 0},
    {"the user's own", "assert" + OWN + "x :: assert", nil, 0},
    {"the user's own declared later", "x :: assert\nassert" + OWN, nil, 0},
    {"the user's own in another file", "x :: assert", {"assert"}, 0},
    {"the user's own local", "f :: proc(assert: proc()) {\n    x := assert\n}", nil, 0},
    {"the user's package", "import \"../log\"\nx :: log.assert", nil, 0},
    {"another name", "x :: check", nil, 0},
}

@(private = "file", require_results)
count_rule :: proc(source: string, rule: Rule, package_asserts: []string = nil) -> (count: u32) {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout, package_asserts = package_asserts)
    for f in findings {
        count += u32(f.rule == rule)
    }
    return count
}

@(private = "file")
expect_counts :: proc(t: ^testing.T, rule: Rule, cases: []Own_Case) {
    for c in cases {
        source := strings.concatenate({"package a\n", c.source, "\n"}, context.allocator)
        got := count_rule(source, rule, c.package_asserts)
        testing.expectf(t, got == c.reports, "%s: got %d, want %d", c.name, got, c.reports)
    }
}

@(test)
assert_rules_skip_the_users_own_assert_procs :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_counts(t, .Assert_Split, OWN_AT_PACKAGE_CASES[:])
    expect_counts(t, .Assert_Split, OWN_LOCAL_CASES[:])
}

@(test)
assert_density_is_not_satisfied_by_the_users_own_assert :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source :=
        "package a\n\nassert" +
        OWN +
        "f :: proc(a: []int, i: int) {\n    assert(i > 0)\n" +
        "    a[0], a[1], a[2], a[3], a[4], a[5] = 0, 0, 0, 0, 0, 0\n}\n"
    testing.expect_value(t, count_rule(source, .Assert_Density), 1)
}

@(test)
package_assert_names_are_the_ones_other_files_see :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        source: string,
        want:   string,
    } {
        {"package a\nassert :: proc(ok: bool) {}\n", "assert"},
        {"package a\nensure_contextless: proc(ok: bool)\n", "ensure_contextless"},
        {"package a\nwhen ODIN_DEBUG {\n    ensure :: proc(ok: bool) {}\n}\n", "ensure"},
        {"package a\n@(private)\nassert :: proc(ok: bool) {}\n", "assert"},
        {"package a\n@(private = \"file\")\nassert :: proc(ok: bool) {}\n", ""},
        {"#+private file\npackage a\nassert :: proc(ok: bool) {}\n", ""},
        {"package a\nimport \"base:runtime\"\nassert :: runtime.assert\n", ""},
        {"package a\nf :: proc() {\n    assert :: proc(ok: bool) {}\n}\n", ""},
        {"package a\ng :: proc(ok: bool) {}\n", ""},
    }
    for c in cases {
        file, parse_error := parse_source(c.source, context.temp_allocator)
        assert(parse_error == nil)
        names := make([dynamic]string, context.temp_allocator)
        add_package_assert_names(file, &names)
        got := strings.join(names[:], " ", context.temp_allocator)
        testing.expectf(t, got == c.want, "%q: got %q, want %q", c.source, got, c.want)
    }
}

@(test)
assert_alias_reports_every_real_assert_bound_to_a_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    IMPORTS :: `import "base:runtime"; import "core:fmt"; import "core:log"` + "\n"
    cases := make([dynamic]Own_Case, context.allocator)
    for name in REAL_ASSERT_NAMES {
        constant := strings.concatenate({IMPORTS, "x :: ", name}, context.allocator)
        local := strings.concatenate(
            {IMPORTS, "f :: proc() {\n    x := ", name, "\n}"},
            context.allocator,
        )
        label := fmt.aprintf("%s as a variable", name, allocator = context.allocator)
        _, _ = append(&cases, Own_Case{name, constant, nil, 1}, Own_Case{label, local, nil, 1})
    }
    expect_counts(t, .Assert_Alias, cases[:])
}

@(test)
assert_alias_reads_each_way_of_binding_a_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_counts(t, .Assert_Alias, ALIAS_CASES[:])
}
