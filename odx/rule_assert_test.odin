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

@(private = "file", rodata)
VALUE_CASES := [?]Own_Case {
    {"an argument", "f :: proc() {\n    run(assert)\n}", nil, 1},
    {"a named argument", "f :: proc() {\n    run(cb = assert)\n}", nil, 1},
    {"a named argument of its own name", "f :: proc() {\n    run(assert = assert)\n}", nil, 1},
    {"a struct field value", "x := S{cb = assert}", nil, 1},
    {"a positional literal", "x := S{assert, ensure}", nil, 2},
    {"an array element", "x := [2]P{assert, assert}", nil, 2},
    {"an indexed array element", "x := [2]P{0 = assert}", nil, 1},
    {"a map value", "x := map[int]P{1 = assert}", nil, 1},
    {"a map key", "x := map[P]int{assert = 1}", nil, 1},
    {"a result", "f :: proc() -> P {\n    return assert\n}", nil, 1},
    {"a ternary", "f :: proc(a: bool) {\n    x := assert if a else ensure\n}", nil, 2},
    {"a ternary when", "x := assert when ODIN_DEBUG else ensure", nil, 2},
    {"an or_else", "f :: proc(m: Maybe(P)) {\n    x := m.? or_else assert\n}", nil, 1},
    {"a parenthesized argument", "f :: proc() {\n    run(((assert)))\n}", nil, 1},
    {"a cast call", "x := rawptr(assert)", nil, 1},
    {"a cast operator", "x := cast(rawptr)assert", nil, 1},
    {"a transmute", "x := transmute(rawptr)assert", nil, 1},
    {"a procedure group", "x :: proc{assert, ensure}", nil, 2},
    {"a comparison", "f :: proc(x: P) {\n    if x == assert {\n    }\n}", nil, 1},
    {"a case", "f :: proc(x: P) {\n    switch x {\n    case assert:\n    }\n}", nil, 1},
    {"an index", "f :: proc(m: map[P]int) {\n    m[assert] = 1\n}", nil, 1},
    {"a selector argument", "import \"core:fmt\"\nf :: proc() {\n    run(fmt.assertf)\n}", nil, 1},
    {"after a field of its name", "S :: struct {\n    assert: int,\n}\nx := assert", nil, 1},
}

@(private = "file", rodata)
NON_VALUE_CASES := [?]Own_Case {
    {"a call", "f :: proc(a: bool) {\n    assert(a)\n}", nil, 0},
    {"a parenthesized call", "f :: proc(a: bool) {\n    ((assert))(a)\n}", nil, 0},
    {
        "a package call",
        "import \"base:runtime\"\nf :: proc(a: bool) {\n    (runtime.assert)(a)\n" +
        "    runtime.ensure(a)\n}",
        nil,
        0,
    },
    {"a directive", "#assert(size_of(int) == 8)", nil, 0},
    {"a struct field", "S :: struct {\n    assert, ensure: int,\n}", nil, 0},
    {"a bit field", "S :: bit_field u8 {\n    assert: u8 | 1,\n}", nil, 0},
    {"an enum member", "E :: enum {\n    assert,\n    ensure = 3,\n}", nil, 0},
    {"an implicit selector", "x: E = .assert", nil, 0},
    {"a field access", "f :: proc(s: ^S) {\n    s.assert = s.ensure\n}", nil, 0},
    {"a struct literal key", "x := S{assert = 1, ensure = 2}", nil, 0},
    {"a parameter", "f :: proc(assert: int, ensure := 1) {}", nil, 0},
    {"a result name", "P :: proc() -> (assert: bool)", nil, 0},
    {"a type parameter", "P :: proc(assert: int)", nil, 0},
    {"a polymorphic name", "f :: proc($assert: int) {\n    x := assert\n}", nil, 0},
    {"an attribute key", "@(assert)\nx: int", nil, 0},
    {"an attribute key with a value", "@(assert = \"file\")\nx: int", nil, 0},
    {"a label", "f :: proc() {\n    assert: for {\n        break assert\n    }\n}", nil, 0},
    {
        "a loop value",
        "f :: proc() {\n    for assert in 0 ..< 2 {\n        run(assert)\n    }\n}",
        nil,
        0,
    },
    {
        "a loop index",
        "f :: proc(a: []int) {\n    for &x, assert in a {\n        run(assert)\n    }\n}",
        nil,
        0,
    },
    {
        "an unrolled loop value",
        "f :: proc() {\n    #unroll for assert in 0 ..< 2 {\n        run(assert)\n    }\n}",
        nil,
        0,
    },
    {
        "a type switch value",
        "f :: proc(v: any) {\n    switch assert in v {\n    case int:\n" +
        "        run(assert)\n    }\n}",
        nil,
        0,
    },
    {
        "a loop value's loop ends",
        "f :: proc() {\n    for assert in 0 ..< 2 {\n    }\n    run(assert)\n}",
        nil,
        1,
    },
    {"an imported package of its name", "import assert \"core:testing\"\nx: assert.T", nil, 0},
    {"the user's own as a value", "assert" + OWN + "f :: proc() {\n    run(assert)\n}", nil, 0},
    {"the user's own from another file", "x := S{cb = assert}", {"assert"}, 0},
    {"the user's package as a value", "import \"../log\"\nx := S{log.assert}", nil, 0},
    {"another name as a value", "f :: proc() {\n    run(check)\n}", nil, 0},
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

@(test)
assert_alias_reports_every_use_of_a_real_assert_as_a_value :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_counts(t, .Assert_Alias, VALUE_CASES[:])
}

@(test)
assert_alias_skips_calls_and_declared_names :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_counts(t, .Assert_Alias, NON_VALUE_CASES[:])
}
