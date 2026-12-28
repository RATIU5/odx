package ledger

import "core:fmt"
import "core:strings"
import "core:testing"

HEADER ::
    `{"odx":"0.7.0","rules":1,"odin":"dev-2026-12-nightly:709b1cf",` +
    `"targets":["darwin_arm64","linux_amd64"],"mode":"full","reported":0}` +
    "\n"

PROJECTS :: `# comment
#name	repo	sha	license	role	kind	vendored	collections	defines	snapshot
alpha	https://x/alpha	-	MIT	held-out	app	-	-	-	full
beta	https://x/beta	-	MIT	tuning	app	-	-	-	full
`

@(private = "file")
findings_text :: proc(rule: string, count: i32, line_start: i32) -> string {
    b := strings.builder_make(context.temp_allocator)
    fmt.sbprint(&b, HEADER)
    for i in 0 ..< count {
        fmt.sbprintf(
            &b,
            `{{"path":"src/f%d.odin","line":%d,"col":1,"rule":"%s","message":"m%d"}}` + "\n",
            i,
            line_start + i,
            rule,
            i,
        )
    }
    return strings.to_string(b)
}

@(private = "file")
load :: proc(t: ^testing.T, name, role, text: string) -> []Finding {
    found, ok := read_findings(Project{name, role}, text, context.temp_allocator)
    testing.expect(t, ok)
    return found
}

@(test)
a_key_ignores_the_line_and_an_ordinal_separates_equal_messages :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    text :=
        HEADER +
        `{"path":"a.odin","line":4,"col":1,"rule":"name-case","message":"same"}` +
        "\n" +
        `{"path":"a.odin","line":9,"col":1,"rule":"name-case","message":"same"}` +
        "\n"
    moved :=
        HEADER +
        `{"path":"a.odin","line":5,"col":1,"rule":"name-case","message":"same"}` +
        "\n" +
        `{"path":"a.odin","line":10,"col":1,"rule":"name-case","message":"same"}` +
        "\n"
    first := load(t, "alpha", "held-out", text)
    second := load(t, "alpha", "held-out", moved)
    testing.expect_value(t, len(first), 2)
    testing.expect_value(t, first[0].key, "name-case|a.odin|same|1")
    testing.expect_value(t, first[1].key, "name-case|a.odin|same|2")
    testing.expect_value(t, second[0].key, first[0].key)
    testing.expect_value(t, second[1].key, first[1].key)
}

@(test)
a_key_keeps_sixty_characters_of_the_message_and_no_separators :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    long := strings.repeat("x", 80, context.temp_allocator)
    first := fmt.tprintf(`{{"path":"a.odin","line":1,"col":1,"rule":"r","message":"%s"}}`, long)
    second := `{"path":"b.odin","line":1,"col":1,"rule":"r","message":"a|b\tc"}`
    text := fmt.tprintf("%s%s\n%s\n", HEADER, first, second)
    found := load(t, "alpha", "held-out", text)
    testing.expect_value(t, found[0].key, fmt.tprintf("r|a.odin|%s|1", long[:60]))
    testing.expect_value(t, found[1].key, "r|b.odin|a b c|1")
}

@(test)
a_draw_gives_the_same_findings_twice_and_stops_at_the_limit :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    found := load(t, "alpha", "held-out", findings_text("name-case", 40, 1))
    first := draw(found, nil, "held-out", "name-case", 30, "seed", context.temp_allocator)
    second := draw(found, nil, "held-out", "name-case", 30, "seed", context.temp_allocator)
    other := draw(found, nil, "held-out", "name-case", 30, "other", context.temp_allocator)
    testing.expect_value(t, len(first), 30)
    testing.expect_value(t, len(second), 30)
    differs := false
    for i in 0 ..< 30 {
        testing.expect_value(t, first[i].key, second[i].key)
        differs ||= first[i].key != other[i].key
    }
    testing.expect(t, differs)
}

@(test)
a_draw_takes_all_when_there_are_fewer_than_the_limit :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    found := load(t, "alpha", "held-out", findings_text("name-case", 7, 1))
    drawn := draw(found, nil, "held-out", "name-case", 30, "seed", context.temp_allocator)
    testing.expect_value(t, len(drawn), 7)
}

@(test)
a_draw_skips_other_roles_other_rules_and_judged_findings :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    alpha := load(t, "alpha", "held-out", findings_text("name-case", 5, 1))
    beta := load(t, "beta", "tuning", findings_text("name-case", 5, 1))
    other := load(t, "alpha", "held-out", findings_text("line-length", 5, 1))
    all := make([dynamic]Finding, context.temp_allocator)
    _, _ = append(&all, ..alpha)
    _, _ = append(&all, ..beta)
    _, _ = append(&all, ..other)
    judged := []Row {
        {"name-case", "alpha", "held-out", alpha[0].key, "real", "r", "c", "0.7.0", "d"},
    }
    drawn := draw(all[:], judged, "held-out", "name-case", 30, "seed", context.temp_allocator)
    testing.expect_value(t, len(drawn), 4)
    for finding in drawn {
        testing.expect_value(t, finding.project, "alpha")
        testing.expect_value(t, finding.rule, "name-case")
        testing.expect(t, finding.key != alpha[0].key)
    }
}

@(test)
the_lower_bound_matches_known_clopper_pearson_values :: proc(t: ^testing.T) {
    testing.expect_value(t, lower_bound(0, 10), 0.0)
    testing.expect(t, abs(lower_bound(30, 30) - 0.8843) < 0.001)
    testing.expect(t, abs(lower_bound(24, 30) - 0.61433) < 0.001)
    testing.expect(t, abs(lower_bound(1, 10) - 0.00253) < 0.001)
    testing.expect(t, abs(lower_bound(48, 60) - 0.6767) < 0.001)
}

@(private = "file")
verdict_rows :: proc(role: string, real, no, unsure: i32) -> []Row {
    rows := make([dynamic]Row, context.temp_allocator)
    total := real + no + unsure
    for i in 0 ..< total {
        verdict := "real" if i < real else ("false" if i < real + no else "unsure")
        key := fmt.tprintf("name-case|src/f%d.odin|m%d|1", i, i)
        _, _ = append(&rows, Row{"name-case", "alpha", role, key, verdict, "r", "c", "0.7.0", "d"})
    }
    return rows[:]
}

@(test)
precision_counts_unsure_as_false_and_prints_the_bound :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    found := load(t, "alpha", "held-out", findings_text("name-case", 40, 1))
    rows := verdict_rows("held-out", 25, 3, 2)
    text := precision_table(found, rows, []string{"name-case"}, context.temp_allocator)
    testing.expect(t, strings.contains(text, "name-case"))
    testing.expect(t, strings.contains(text, "83.3%"))
    testing.expect(t, strings.contains(text, "65.3%"))
    testing.expect(t, strings.contains(text, "meets"))
}

@(test)
precision_ignores_tuning_rows_and_rows_whose_finding_is_gone :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    found := load(t, "alpha", "held-out", findings_text("name-case", 10, 1))
    rows := make([dynamic]Row, context.temp_allocator)
    _, _ = append(&rows, ..verdict_rows("held-out", 3, 0, 0))
    _, _ = append(&rows, ..verdict_rows("tuning", 4, 0, 0))
    _, _ = append(
        &rows,
        Row {
            "name-case",
            "alpha",
            "held-out",
            "name-case|gone.odin|x|1",
            "real",
            "r",
            "c",
            "0.7.0",
            "d",
        },
    )
    text := precision_table(found, rows[:], []string{"name-case"}, context.temp_allocator)
    testing.expect(t, strings.contains(text, "100.0%"))
    testing.expect(t, strings.contains(text, "thin (10 hits)"))
    testing.expect(t, !strings.contains(text, "gone"))
}

@(test)
a_rule_with_few_hits_is_thin_and_a_rule_without_any_has_no_hits :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    found := load(t, "alpha", "held-out", findings_text("name-case", 12, 1))
    text := precision_table(
        found,
        nil,
        []string{"name-case", "temp-escape"},
        context.temp_allocator,
    )
    testing.expect(t, strings.contains(text, "thin (12 hits)"))
    testing.expect(t, strings.contains(text, "no hits"))
}

@(test)
a_rule_at_thirty_verdicts_is_judged_against_eighty_percent :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    found := load(t, "alpha", "held-out", findings_text("name-case", 40, 1))
    below := precision_table(
        found,
        verdict_rows("held-out", 23, 7, 0),
        []string{"name-case"},
        context.temp_allocator,
    )
    testing.expect(t, strings.contains(below, "below"))
    meets := precision_table(
        found,
        verdict_rows("held-out", 24, 6, 0),
        []string{"name-case"},
        context.temp_allocator,
    )
    testing.expect(t, strings.contains(meets, "meets"))
}

LEDGER_HEAD :: "# rule\tproject\trole\tkey\tverdict\treviewer\tcompiler\trelease\tdate\n"

@(test)
a_ledger_row_with_a_wrong_role_or_verdict_is_refused :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    projects := read_manifest(PROJECTS, context.temp_allocator)
    good := LEDGER_HEAD + "name-case\talpha\theld-out\tk\treal\tr1+r2\tc\t0.7.0\t2026-12-27\n"
    rows, ok := read_ledger(good, projects, context.temp_allocator)
    testing.expect(t, ok)
    testing.expect_value(t, len(rows), 1)
    wrong_role := LEDGER_HEAD + "name-case\tbeta\theld-out\tk\treal\tr1+r2\tc\t0.7.0\td\n"
    _, role_ok := read_ledger(wrong_role, projects, context.temp_allocator)
    testing.expect(t, !role_ok)
    wrong_verdict := LEDGER_HEAD + "name-case\talpha\theld-out\tk\tmaybe\tr1+r2\tc\t0.7.0\td\n"
    _, verdict_ok := read_ledger(wrong_verdict, projects, context.temp_allocator)
    testing.expect(t, !verdict_ok)
    short := LEDGER_HEAD + "name-case\talpha\theld-out\tk\treal\n"
    _, short_ok := read_ledger(short, projects, context.temp_allocator)
    testing.expect(t, !short_ok)
}

@(test)
the_manifest_gives_each_projects_name_and_role :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    projects := read_manifest(PROJECTS, context.temp_allocator)
    testing.expect_value(t, len(projects), 2)
    testing.expect_value(t, projects[0], Project{"alpha", "held-out"})
    testing.expect_value(t, projects[1], Project{"beta", "tuning"})
}
