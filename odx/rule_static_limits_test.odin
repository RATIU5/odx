package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
file_of_source :: proc(path, source: string) -> Source_File {
    tree, parse_error := parse_source(source, context.allocator)
    assert(parse_error == nil)
    return Source_File {
        path = path,
        parsed = true,
        findings = make([dynamic]Finding, context.allocator),
        ir = lower_file(tree, context.allocator),
    }
}

@(private = "file")
package_of_sources :: proc(sources: []string) -> Package {
    pkg := Package {
        dir   = "a",
        files = make([dynamic]Source_File, context.allocator),
    }
    for source, i in sources {
        path := strings.concatenate({"a/", string([]u8{u8('a' + i)}), ".odin"}, context.allocator)
        _, _ = append(
            &pkg.files,
            file_of_source(
                path,
                strings.concatenate({"package a\n\n", source, "\n"}, context.allocator),
            ),
        )
    }
    return pkg
}

@(private = "file")
findings_of :: proc(packages: []Package) -> [dynamic]Finding {
    found := make([dynamic]Finding, context.allocator)
    for pkg in packages {
        facts := static_limit_facts(pkg, context.allocator)
        add_static_limit_findings(&found, pkg, &facts)
    }
    return found
}

@(private = "file")
limit_findings :: proc(sources: ..string) -> [dynamic]Finding {
    packages := []Package{package_of_sources(sources)}
    return findings_of(packages)
}

@(private = "file")
in_proc :: proc(body: string) -> string {
    return strings.concatenate(
        {"f :: proc(n: i32, xs: []u8) {\n    ", body, "\n}"},
        context.allocator,
    )
}

@(test)
static_limits_reports_an_unasserted_constant_at_its_declaration :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := limit_findings("é, LIMIT :: \"é\", 4", in_proc("if n > LIMIT {}"))
    if !testing.expectf(t, len(got) == 1, "got %v", got) {
        return
    }
    testing.expect_value(t, got[0].rule, Rule.Static_Limits)
    testing.expect_value(t, got[0].path, "a/a.odin")
    testing.expect_value(t, got[0].line, 3)
    testing.expect_value(t, got[0].col, 4)
    testing.expect_value(
        t,
        got[0].message,
        "constant `LIMIT` is used in a condition, and no `assert` or `#assert` names it",
    )
}

@(test)
static_limits_reads_every_kind_of_condition_and_range_bound :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name: string,
        use:  string,
    } {
        {"an if", in_proc("if n > LIMIT {}")},
        {"an else if", in_proc("if n > 0 {} else if n > LIMIT {}")},
        {"an if with an init", in_proc("if m := n if n > 0 else 1; m > LIMIT {}")},
        {"a for", in_proc("for i: i32; i < LIMIT; i += 1 {}")},
        {"a for with one part", in_proc("for n < LIMIT {}")},
        {"a when", in_proc("when LIMIT > 2 {}")},
        {"a file-scope when", "when LIMIT > 2 {\n}"},
        {"a ternary", in_proc("_ = 1 if n > LIMIT else 2")},
        {"a ternary when", in_proc("_ = 1 when LIMIT > 2 else 2")},
        {"the outer of two conditions", in_proc("if (n if n > 0 else 1) > LIMIT {}")},
        {"a half open range", in_proc("for _ in 0 ..< LIMIT {}")},
        {"a closed range", in_proc("for _ in 0 ..= LIMIT {}")},
        {"a lower bound", in_proc("for _ in LIMIT ..< n {}")},
        {"an unrolled range", in_proc("#unroll for _ in 0 ..< LIMIT {}")},
        {"a call in a condition", in_proc("if n > min(n, LIMIT) {}")},
        {"a clamp in a condition", in_proc("if n > clamp(n, 0, LIMIT) {}")},
        {"a conversion in a condition", in_proc("if n > i32(LIMIT) {}")},
        {"parentheses in a condition", in_proc("if n > (LIMIT) {}")},
        {
            "a nested proc",
            "f :: proc() {\n    g :: proc(n: i32) {\n        if n > LIMIT {}\n    }\n}",
        },
    }
    for c in cases {
        got := limit_findings("LIMIT :: 4", c.use)
        testing.expectf(t, len(got) == 1, "%s: got %v", c.name, got)
    }
}

@(test)
static_limits_skips_a_constant_that_no_condition_uses :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name: string,
        use:  string,
    } {
        {"an array length", "buf: [LIMIT]u8"},
        {"a binding", in_proc("ok := n > LIMIT")},
        {"a call argument", in_proc("m := min(n, LIMIT)")},
        {"a switch case", in_proc("switch n {\n    case LIMIT:\n    }")},
        {"a tagless case", in_proc("switch {\n    case n > LIMIT:\n    }")},
        {"a case range", in_proc("switch n {\n    case 0 ..< LIMIT:\n    }")},
        {"an if body", in_proc("if n > 0 {\n        _ = LIMIT\n    }")},
        {"a ranged value", in_proc("for _ in xs[:LIMIT] {}")},
        {"a ternary value", in_proc("_ = LIMIT if n > 0 else 2")},
        {"a field of that name", in_proc("if n > xs.LIMIT {}")},
        {"an enum value of that name", in_proc("if n == .LIMIT {}")},
        {"a named argument", in_proc("if g(LIMIT = 1) {}")},
        {"a constant of another package", in_proc("if n > other.LIMIT {}")},
        {"a parameter of that name", "f :: proc(LIMIT: i32) {\n    if LIMIT > 0 {}\n}"},
        {"a local of that name", in_proc("LIMIT := n\n    if LIMIT > 0 {}")},
    }
    for c in cases {
        got := limit_findings("LIMIT :: 4", c.use)
        testing.expectf(t, len(got) == 0, "%s: got %v", c.name, got)
    }
}

@(test)
static_limits_counts_only_an_integer_used_as_an_ordering_bound :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    flagged := []string {
        "if n > LIMIT {}",
        "if LIMIT <= n {}",
        "for _ in 0 ..< LIMIT {}",
        "for n < LIMIT {}",
        "if n < LIMIT - 1 {}",
        "if 2 * LIMIT <= n {}",
        "if n > (LIMIT + 1) {}",
    }
    for use in flagged {
        got := limit_findings("LIMIT :: 4", in_proc(use))
        testing.expectf(t, len(got) == 1, "%s: got %v", use, got)
    }
    quiet := []string {
        "if n == LIMIT {}",
        "if n != LIMIT {}",
        "if n & LIMIT != 0 {}",
        "if n | LIMIT > 0 {}",
        "if n - LIMIT > 0 {}",
        "if xs[LIMIT] > 0 {}",
        "switch n {\n    case LIMIT:\n    }",
        "if min(n, 2) == LIMIT {}",
        "if n < LIMIT - n {}",
        "if n < LIMIT * LIMIT {}",
        "x := LIMIT + 1",
    }
    for use in quiet {
        got := limit_findings("LIMIT :: 4", in_proc(use))
        testing.expectf(t, len(got) == 0, "%s: got %v", use, got)
    }
    got := limit_findings("EPS :: 0.5", "g :: proc(x: f32) {\n    if x < EPS {}\n}")
    testing.expectf(t, len(got) == 0, "a float: got %v", got)
    got = limit_findings("LEN :: len(\"abc\")", in_proc("if n > LEN {}"))
    testing.expectf(t, len(got) == 0, "a length of a literal: got %v", got)
}

@(test)
static_limits_takes_every_numeric_constant_and_no_other_kind :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    numeric := []string {
        "4",
        "0x10",
        "-1",
        "~u32(0)",
        "max(u32)",
        "(2 + 3)",
        "1 << 4",
        "size_of(u64) * 2",
        "u16(7)",
        "BASE",
        "BASE * 2",
        "time.Second * BASE",
        "BASE if ODIN_DEBUG else 2",
        "#config(LIMIT, 8)",
    }
    for value in numeric {
        decl := strings.concatenate({"BASE :: 4\nLIMIT :: ", value}, context.allocator)
        got := limit_findings(decl, in_proc("if n > LIMIT {}"))
        testing.expectf(t, len(got) == 1, "%s: got %v", value, got)
    }
    other := []string {
        "1.5",
        "len(\"abc\")",
        "\"abc\"",
        "'a'",
        "true",
        "BASE > 2",
        "!false",
        "NAME",
        "NAME + \"d\"",
        "cstring(\"abc\")",
        "[2]u8{1, 2}",
        "struct {}",
        "other.Value",
        "LIMIT",
    }
    for value in other {
        decl := strings.concatenate(
            {"BASE :: 4\nNAME :: \"abc\"\nLIMIT :: ", value},
            context.allocator,
        )
        got := limit_findings(decl, in_proc("if n > LIMIT {}"))
        testing.expectf(t, len(got) == 0, "%s: got %v", value, got)
    }
}

@(test)
static_limits_takes_constants_from_a_file_scope_when :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := limit_findings("when ODIN_DEBUG {\n    LIMIT :: 4\n}", in_proc("if n > LIMIT {}"))
    testing.expectf(t, len(got) == 1, "got %v", got)
}

@(test)
static_limits_accepts_any_assert_that_names_the_constant :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:  string,
        claim: string,
    } {
        {"a file-scope #assert", "#assert(LIMIT > 0)"},
        {"a #assert in a file-scope when", "when ODIN_DEBUG {\n    #assert(LIMIT > 0)\n}"},
        {"a #assert in a proc", "g :: proc() {\n    #assert(LIMIT > 0)\n}"},
        {"an assert in a proc", "g :: proc(n: i32) {\n    assert(n <= LIMIT)\n}"},
        {"an ensure", "g :: proc(n: i32) {\n    ensure(n <= LIMIT)\n}"},
        {"an assert message", "g :: proc(n: i32) {\n    assert(n > 0, message(LIMIT))\n}"},
        {"an assert that nests it", "#assert(size_of([LIMIT]u8) == 4)"},
        {"assert_contextless", "g :: proc(n: i32) {\n    assert_contextless(n <= LIMIT)\n}"},
        {"ensure_contextless", "g :: proc(n: i32) {\n    ensure_contextless(n <= LIMIT)\n}"},
        {"fmt.assertf", "g :: proc(n: i32) {\n    fmt.assertf(n <= LIMIT, \"cap\")\n}"},
        {"fmt.ensuref", "g :: proc(n: i32) {\n    fmt.ensuref(n <= LIMIT, \"cap\")\n}"},
        {"log.assert", "g :: proc(n: i32) {\n    log.assert(n <= LIMIT)\n}"},
        {"log.ensuref", "g :: proc(n: i32) {\n    log.ensuref(n <= LIMIT, \"cap\")\n}"},
        {
            "an aliased import",
            "import rt \"base:runtime\"\ng :: proc(n: i32) {\n    rt.assert(n <= LIMIT)\n}",
        },
    }
    imports := `import "core:fmt"; import "core:log"` + "\n"
    for c in cases {
        claim := strings.concatenate({imports, c.claim}, context.allocator)
        got := limit_findings("LIMIT :: 4", in_proc("if n > LIMIT {}"), claim)
        testing.expectf(t, len(got) == 0, "%s: got %v", c.name, got)
    }
    own := "assert :: proc(ok: bool) {}\ng :: proc(n: i32) {\n    assert(n <= LIMIT)\n}"
    user := limit_findings("LIMIT :: 4", in_proc("if n > LIMIT {}"), own)
    testing.expectf(t, len(user) == 1, "the user's own assert: got %v", user)
    got := limit_findings("LIMIT :: 4", in_proc("if n > LIMIT {}"), "#assert(OTHER > 0)")
    testing.expectf(t, len(got) == 1, "got %v", got)
}

@(test)
static_limits_keeps_file_private_constants_of_one_name_apart :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    private := "@(private = \"file\")\nLIMIT :: 4\n"
    used := strings.concatenate({private, in_proc("if n > LIMIT {}")}, context.allocator)
    asserted := strings.concatenate({private, "#assert(LIMIT > 0)"}, context.allocator)
    got := limit_findings(asserted, used)
    if testing.expectf(t, len(got) == 1, "got %v", got) {
        testing.expect_value(t, got[0].path, "a/b.odin")
    }
    source := "LIMIT :: 4\n#assert(LIMIT > 0)"
    testing.expect_value(t, len(limit_findings(source, used)), 1)
    testing.expect_value(t, len(limit_findings("LIMIT :: 4", used, "#assert(LIMIT > 0)")), 1)
}

@(test)
static_limits_reads_the_alias_target_that_its_file_sees :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    number := "@(private = \"file\")\nBASE :: 4\nLIMIT :: BASE\n"
    number = strings.concatenate({number, in_proc("if n > LIMIT {}")}, context.allocator)
    got := limit_findings(number, "@(private = \"file\")\nBASE :: \"abc\"")
    testing.expectf(t, len(got) == 1, "got %v", got)
}

@(test)
static_limits_reads_a_local_only_in_its_scope :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    closed := in_proc("{\n        LIMIT := n\n        _ = LIMIT\n    }\n    if n > LIMIT {}")
    got := limit_findings("LIMIT :: 4", closed)
    testing.expectf(t, len(got) == 1, "a closed block: got %v", got)
    claimed := in_proc("if n > LIMIT {}")
    local := "g :: proc(LIMIT: i32) {\n    assert(LIMIT > 0)\n}"
    got = limit_findings("LIMIT :: 4", claimed, local)
    testing.expectf(t, len(got) == 1, "an assert on a parameter: got %v", got)
}

@(test)
static_limits_reads_groups_per_package :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    packages := []Package {
        package_of_sources({"LIMIT :: 4", in_proc("if n > LIMIT {}")}),
        package_of_sources({"#assert(LIMIT > 0)"}),
    }
    packages[1].dir = "b"
    got := findings_of(packages)
    testing.expectf(t, len(got) == 1, "got %v", got)
}

@(test)
static_limits_skips_a_file_odx_could_not_read_whole_and_still_reads_its_asserts :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    sources := []string {
        "LIMIT :: 4\nf :: proc(n: i32) {\n    if n > LIMIT {}\n}",
        "#assert(LIMIT > 0)",
    }
    pkg := package_of_sources(sources)
    pkg.files[0].ir.degraded = true
    packages := []Package{pkg}
    testing.expect_value(t, len(findings_of(packages)), 0)
    packages[0].files[0].ir.degraded = false
    packages[0].files[1].ir.degraded = true
    testing.expect_value(t, len(findings_of(packages)), 0)
}

@(private = "file")
ENUM_SOURCE :: `package fx

import "core:time"

Mode :: enum u8 {
    Idle,
    Busy,
}

Small :: distinct Mode
Count :: distinct u32

PLAIN :: Mode.Busy
CONVERTED :: Mode(1)
DISTINCT :: Small(1)
IMPORTED :: time.Month(3)
ALIASED :: CONVERTED
COUNTED :: Count(1)

run :: proc(mode: Mode, small: Small, month: time.Month, count: Count) {
    if mode == PLAIN || mode == CONVERTED {}
    if small == DISTINCT {}
    if month == IMPORTED {}
    if mode == ALIASED {}
    if count > COUNTED {}
}
`

@(test)
static_limits_does_not_take_an_enum_constant_for_a_number :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = ENUM_SOURCE}})
    testing.expect(t, !package_in(fx, ".").muted, "the fixture does not compile")
    got := rule_lines(&fx, .Static_Limits)
    named := "main.odin:18:1 constant `COUNTED` is used in a condition, "
    want := []string {
        strings.concatenate({named, "and no `assert` or `#assert` names it"}, context.allocator),
    }
    testing.expectf(t, slice.equal(got, want), "got %v", got)
}
