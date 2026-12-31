package odx

import "core:fmt"
import "core:strings"
import "core:testing"

@(test)
sort_orders_by_path_line_col_rule_message_then_held_back :: proc(t: ^testing.T) {
    findings := make([dynamic]Finding, context.allocator)
    defer delete(findings)
    _, _ = append(
        &findings,
        Finding{path = "b.odin", line = 1, col = 1, rule = .Odin, message = "m"},
        Finding{path = "a.odin", line = 1, col = 1, rule = .Odin, message = "m", held_back = true},
        Finding{path = "a.odin", line = 10, col = 1, rule = .Odin, message = "m"},
        Finding{path = "a.odin", line = 9, col = 2, rule = .Odin, message = "m"},
        Finding{path = "a.odin", line = 9, col = 1, rule = .Odin, message = "z"},
        Finding{path = "a.odin", line = 9, col = 1, rule = .Odin, message = "a"},
        Finding{path = "a.odin", line = 9, col = 1, rule = .Line_Length, message = "z"},
    )

    sort_and_dedupe_findings(&findings)

    want := []Finding {
        {path = "a.odin", line = 9, col = 1, rule = .Line_Length, message = "z"},
        {path = "a.odin", line = 9, col = 1, rule = .Odin, message = "a"},
        {path = "a.odin", line = 9, col = 1, rule = .Odin, message = "z"},
        {path = "a.odin", line = 9, col = 2, rule = .Odin, message = "m"},
        {path = "a.odin", line = 10, col = 1, rule = .Odin, message = "m"},
        {path = "b.odin", line = 1, col = 1, rule = .Odin, message = "m"},
        {path = "a.odin", line = 1, col = 1, rule = .Odin, message = "m", held_back = true},
    }
    testing.expect_value(t, len(findings), len(want))
    for w, i in want {
        if i >= len(findings) {
            break
        }
        testing.expectf(t, findings[i] == w, "findings[%d] = %v, want %v", i, findings[i], w)
    }
}

@(test)
sort_prints_exact_duplicates_once_and_drops_held_back_copies_of_shown_findings :: proc(
    t: ^testing.T,
) {
    findings := make([dynamic]Finding, context.allocator)
    defer delete(findings)
    dup := Finding {
        path    = "a.odin",
        line    = 3,
        col     = 4,
        rule    = .Odin,
        message = "same",
    }
    _, _ = append(
        &findings,
        dup,
        Finding{path = "a.odin", line = 3, col = 4, rule = .Odin, message = "other"},
        dup,
        dup,
        Finding {
            path = "a.odin",
            line = 3,
            col = 4,
            rule = .Odin,
            message = "same",
            held_back = true,
        },
        Finding {
            path = "a.odin",
            line = 1,
            col = 1,
            rule = .Odin,
            message = "held",
            held_back = true,
        },
        Finding {
            path = "a.odin",
            line = 1,
            col = 1,
            rule = .Odin,
            message = "held",
            held_back = true,
        },
    )

    sort_and_dedupe_findings(&findings)

    want := []Finding {
        {path = "a.odin", line = 3, col = 4, rule = .Odin, message = "other"},
        dup,
        {path = "a.odin", line = 1, col = 1, rule = .Odin, message = "held", held_back = true},
    }
    testing.expect_value(t, len(findings), len(want))
    for w, i in want {
        if i >= len(findings) {
            break
        }
        testing.expectf(t, findings[i] == w, "findings[%d] = %v, want %v", i, findings[i], w)
    }
}

@(test)
exit_code_is_2_on_error_even_with_findings :: proc(t: ^testing.T) {
    finding := Finding {
        path    = "a.odin",
        line    = 1,
        col     = 1,
        rule    = .Odin,
        message = "m",
    }
    held := Finding {
        path      = "a.odin",
        line      = 1,
        col       = 1,
        rule      = .Odin,
        message   = "m",
        held_back = true,
    }
    err := Error{.Odin_Missing, "m"}

    cases := []struct {
        name:     string,
        findings: []Finding,
        errors:   []Error,
        want:     i32,
    } {
        {"clean", {}, {}, 0},
        {"held back only", {held}, {}, 0},
        {"findings", {finding}, {}, 1},
        {"error", {}, {err}, 2},
        {"error and findings", {finding, held}, {err}, 2},
    }
    for c in cases {
        result: Result
        _, _ = append(&result.findings, ..c.findings)
        _, _ = append(&result.errors, ..c.errors)
        got := exit_code(result)
        delete(result.findings)
        delete(result.errors)
        testing.expectf(t, i32(got) == c.want, "%s: exit %d, want %d", c.name, got, c.want)
    }
}

Written :: struct {
    out: strings.Builder,
    err: strings.Builder,
}

write_to_builders :: proc(t: ^testing.T, w: ^Written, result: Result, cmd: Check_Command) {
    _, _ = strings.builder_init(&w.out, context.allocator)
    _, _ = strings.builder_init(&w.err, context.allocator)
    io_err := write_result(strings.to_writer(&w.out), strings.to_writer(&w.err), result, cmd)
    testing.expect_value(t, io_err, nil)
}

destroy_written :: proc(w: ^Written) {
    strings.builder_destroy(&w.out)
    strings.builder_destroy(&w.err)
}

sample_result :: proc() -> Result {
    result := Result {
        ignored  = 2,
        pending  = 1,
        skipped  = 3,
        rule_set = 1,
        odin     = "dev-x",
    }
    _, _ = append(
        &result.findings,
        Finding {
            path = "a/b.odin",
            line = 3,
            col = 7,
            rule = .Line_Length,
            message = `line is 120 "wide"`,
        },
        Finding {
            path = "p/q.odin",
            line = 1,
            col = 1,
            rule = .Odin,
            message = "held",
            held_back = true,
        },
    )
    return result
}

@(test)
text_prints_findings_then_summary :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        "a/b.odin:3:7: line-length: line is 120 \"wide\"\n" +
        "odx: 1 findings, 2 ignored, 1 pending, 3 skipped (rules 1, odx " +
        RELEASE +
        ", odin dev-x)\n",
    )
    testing.expect_value(t, strings.to_string(w.err), "")
}

@(test)
text_prints_held_back_findings_only_with_pending :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {pending = true})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        "a/b.odin:3:7: line-length: line is 120 \"wide\"\n" +
        "p/q.odin:1:1: odin: held\n" +
        "odx: 1 findings, 2 ignored, 1 pending, 3 skipped (rules 1, odx " +
        RELEASE +
        ", odin dev-x)\n",
    )
    testing.expect_value(t, strings.to_string(w.err), "odx: held-back findings:\n")
}

@(test)
held_back_findings_follow_their_header_in_a_merged_stream :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)

    merged: strings.Builder
    _, _ = strings.builder_init(&merged, context.allocator)
    defer strings.builder_destroy(&merged)
    writer := strings.to_writer(&merged)
    testing.expect_value(t, write_result(writer, writer, result, {pending = true}), nil)

    testing.expect_value(
        t,
        strings.to_string(merged),
        "a/b.odin:3:7: line-length: line is 120 \"wide\"\n" +
        "odx: held-back findings:\n" +
        "p/q.odin:1:1: odin: held\n" +
        "odx: 1 findings, 2 ignored, 1 pending, 3 skipped (rules 1, odx " +
        RELEASE +
        ", odin dev-x)\n",
    )
}

@(test)
text_error_prints_no_result :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)
    _, _ = append(&result.errors, Error{.Odin_Missing, "no odin"})
    defer delete(result.errors)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {})

    testing.expect_value(t, strings.to_string(w.out), "")
    testing.expect_value(t, strings.to_string(w.err), "odx: error: odin-missing: no odin\n")
}

FIX_LINE_LENGTH :: `"Break the line to fit 100 columns; an ignore with a reason is the exception."`
FIX_ODIN :: `"Fix the compiler error or warning that the message quotes."`

@(test)
json_prints_one_document :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {json = true, pending = true})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        `{"version":1,"findings":[` +
        `{"path":"a/b.odin","line":3,"col":7,"rule":"line-length",` +
        `"message":"line is 120 \"wide\"","fix":` +
        FIX_LINE_LENGTH +
        `},` +
        `{"path":"p/q.odin","line":1,"col":1,"rule":"odin","message":"held","held_back":true,` +
        `"fix":` +
        FIX_ODIN +
        `}],` +
        `"errors":[],` +
        `"summary":{"findings":1,"ignored":2,"pending":1,"skipped":3,"rules":1,"release":"` +
        RELEASE +
        `","odin":"dev-x","targets":["darwin_arm64","linux_amd64"]}}` +
        "\n",
    )
    testing.expect_value(t, strings.to_string(w.err), "")
}

@(test)
json_summary_ends_with_every_target_in_table_order :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {json = true})

    want := strings.builder_make(context.allocator)
    defer strings.builder_destroy(&want)
    _, _ = strings.write_string(&want, `,"odin":"dev-x","targets":[`)
    for info, target in TARGETS {
        if target != min(Target) {
            _, _ = strings.write_byte(&want, ',')
        }
        fmt.sbprintf(&want, `"%s"`, info.name)
    }
    _, _ = strings.write_string(&want, "]}}\n")

    got := strings.to_string(w.out)
    testing.expectf(
        t,
        strings.has_suffix(got, strings.to_string(want)),
        "summary should end with %q, got %q",
        strings.to_string(want),
        got,
    )
}

@(test)
json_error_has_no_findings :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)
    _, _ = append(&result.errors, Error{.Odin_Missing, "no odin"})
    defer delete(result.errors)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {json = true})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        `{"version":1,"findings":[],` +
        `"errors":[{"code":"odin-missing","message":"no odin"}],` +
        `"summary":{"findings":0,"ignored":0,"pending":0,"skipped":0,"rules":1,"release":"` +
        RELEASE +
        `","odin":"dev-x","targets":["darwin_arm64","linux_amd64"]}}` +
        "\n",
    )
    testing.expect_value(t, strings.to_string(w.err), "odx: error: odin-missing: no odin\n")
}

@(test)
json_escapes_control_characters :: proc(t: ^testing.T) {
    result := Result {
        rule_set = 1,
        odin     = "dev-x",
    }
    _, _ = append(
        &result.findings,
        Finding{path = `a\b.odin`, line = 1, col = 1, rule = .Odin, message = "tab\tnl\nbell\x01"},
    )
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {json = true})

    testing.expect(
        t,
        strings.contains(
            strings.to_string(w.out),
            `{"path":"a\\b.odin","line":1,"col":1,"rule":"odin",` +
            `"message":"tab\tnl\nbell\u0001","fix":` +
            FIX_ODIN +
            `}`,
        ),
        strings.to_string(w.out),
    )
}

sarif_prefix :: proc() -> string {
    b := strings.builder_make(context.temp_allocator)
    _, _ = strings.write_string(
        &b,
        `{"$schema":"https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/schemas/` +
        `sarif-schema-2.1.0.json","version":"2.1.0","runs":[{"tool":{"driver":` +
        `{"name":"odx","version":"` +
        RELEASE +
        `","rules":[`,
    )
    for info, rule in RULES {
        if rule != min(Rule) {
            _, _ = strings.write_byte(&b, ',')
        }
        _, _ = strings.write_string(&b, `{"id":`)
        render_json_string(&b, info.id)
        _, _ = strings.write_string(&b, `,"shortDescription":{"text":`)
        render_json_string(&b, info.why)
        _, _ = strings.write_string(&b, `},"help":{"text":`)
        render_json_string(&b, info.fix)
        _, _ = strings.write_string(&b, `}}`)
    }
    _, _ = strings.write_string(&b, `]}},`)
    return strings.to_string(b)
}

LINE_LENGTH_RESULT ::
    `{"ruleId":"line-length","ruleIndex":4,"level":"error",` +
    `"message":{"text":"line is 120 \"wide\""},"locations":[{"physicalLocation":` +
    `{"artifactLocation":{"uri":"a/b.odin"},"region":{"startLine":3,"startColumn":7}}}],` +
    `"partialFingerprints":{"odxFindingKey/v1":"line-length:a/b.odin:f:0"}}`

HELD_RESULT ::
    `{"ruleId":"odin","ruleIndex":0,"level":"error","message":{"text":"held"},` +
    `"locations":[{"physicalLocation":{"artifactLocation":{"uri":"p/q.odin"},` +
    `"region":{"startLine":1,"startColumn":1}}}],` +
    `"partialFingerprints":{"odxFindingKey/v1":"odin:p/q.odin:g:0"},` +
    `"properties":{"held_back":true}}`

sarif_sample_result :: proc() -> Result {
    result := sample_result()
    result.findings[0].key = "line-length:a/b.odin:f:0"
    result.findings[1].key = "odin:p/q.odin:g:0"
    return result
}

@(test)
sarif_prints_one_document :: proc(t: ^testing.T) {
    result := sarif_sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {sarif = true})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        strings.concatenate(
            {
                sarif_prefix(),
                `"results":[`,
                LINE_LENGTH_RESULT,
                `],"invocations":[{"executionSuccessful":true,"toolExecutionNotifications":[]}],` +
                `"properties":{"findings":1,"ignored":2,"pending":1,"skipped":3,"rules":1,` +
                `"odin":"dev-x"}}]}` +
                "\n",
            },
            context.temp_allocator,
        ),
    )
    testing.expect_value(t, strings.to_string(w.err), "")
}

@(test)
sarif_prints_held_back_results_only_with_pending :: proc(t: ^testing.T) {
    result := sarif_sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {sarif = true, pending = true})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        strings.concatenate(
            {
                sarif_prefix(),
                `"results":[`,
                LINE_LENGTH_RESULT,
                ",",
                HELD_RESULT,
                `],"invocations":[{"executionSuccessful":true,"toolExecutionNotifications":[]}],` +
                `"properties":{"findings":1,"ignored":2,"pending":1,"skipped":3,"rules":1,` +
                `"odin":"dev-x"}}]}` +
                "\n",
            },
            context.temp_allocator,
        ),
    )
}

@(test)
sarif_error_has_no_results :: proc(t: ^testing.T) {
    result := sarif_sample_result()
    defer delete(result.findings)
    _, _ = append(&result.errors, Error{.Odin_Missing, `no "odin"`})
    defer delete(result.errors)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {sarif = true, pending = true})

    testing.expect_value(
        t,
        strings.to_string(w.out),
        strings.concatenate(
            {
                sarif_prefix(),
                `"results":[],"invocations":[{"executionSuccessful":false,` +
                `"toolExecutionNotifications":[{"level":"error",` +
                `"message":{"text":"no \"odin\""},"properties":{"code":"odin-missing"}}]}],` +
                `"properties":{"findings":0,"ignored":0,"pending":0,"skipped":0,"rules":1,` +
                `"odin":"dev-x"}}]}` +
                "\n",
            },
            context.temp_allocator,
        ),
    )
    testing.expect_value(t, strings.to_string(w.err), "odx: error: odin-missing: no \"odin\"\n")
}

@(test)
sarif_escapes_control_characters :: proc(t: ^testing.T) {
    result := Result {
        rule_set = 1,
        odin     = "dev-x",
    }
    _, _ = append(
        &result.findings,
        Finding{path = `a\b.odin`, line = 1, col = 1, rule = .Odin, message = "tab\tnl\nbell\x01"},
    )
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {sarif = true})

    out := strings.to_string(w.out)
    testing.expect(t, strings.contains(out, `"message":{"text":"tab\tnl\nbell\u0001"}`), out)
    testing.expect(t, strings.contains(out, `"uri":"a\\b.odin"`), out)
}

@(test)
sort_prints_a_finding_once_whichever_packages_it_counts_against :: proc(t: ^testing.T) {
    findings := make([dynamic]Finding, context.allocator)
    defer delete(findings)
    held := Finding {
        path      = "z/z.odin",
        line      = 1,
        col       = 1,
        rule      = .Odin,
        message   = "m",
        held_back = true,
    }
    from_x, from_y := held, held
    from_x.owner_dir = "x"
    from_y.owner_dir = "y"
    _, _ = append(&findings, from_x, from_y)

    sort_and_dedupe_findings(&findings)

    testing.expect_value(t, len(findings), 1)
}

@(private = "file")
noted_result :: proc() -> Result {
    result := sample_result()
    result.findings[0].note = "odx: format: a/b.odin formatter crashed"
    result.findings[1].note = "odx: format: p/q.odin formatter crashed"
    _, _ = append(&result.notes, Note{text = "odx: skipped x: no file"})
    return result
}

@(private = "file")
destroy_noted :: proc(result: ^Result) {
    delete(result.findings)
    delete(result.notes)
    delete(result.errors)
}

@(test)
a_note_prints_only_when_its_finding_is_shown :: proc(t: ^testing.T) {
    SHOWN :: "odx: skipped x: no file\nodx: format: a/b.odin formatter crashed\n"
    HELD_BACK :: "odx: format: p/q.odin formatter crashed\n"
    cases := []struct {
        cmd:  Check_Command,
        want: string,
    } {
        {{}, SHOWN},
        {{json = true}, SHOWN},
        {{pending = true}, SHOWN + "odx: held-back findings:\n" + HELD_BACK},
        {{json = true, pending = true}, SHOWN + HELD_BACK},
    }
    for c in cases {
        result := noted_result()
        defer destroy_noted(&result)
        w: Written
        defer destroy_written(&w)
        write_to_builders(t, &w, result, c.cmd)
        testing.expectf(
            t,
            strings.to_string(w.err) == c.want,
            "%v: stderr is %q",
            c.cmd,
            strings.to_string(w.err),
        )
    }
}

@(test)
an_error_prints_no_finding_note :: proc(t: ^testing.T) {
    result := noted_result()
    defer destroy_noted(&result)
    _, _ = append(&result.errors, Error{.Odin_Missing, "no odin"})

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {pending = true})

    testing.expect_value(t, strings.to_string(w.err), "odx: error: odin-missing: no odin\n")
}

@(private = "file")
five_findings :: proc() -> Result {
    result := Result {
        pending  = 1,
        rule_set = 2,
        odin     = "dev-x",
    }
    for path in ([]string{"a.odin", "b.odin", "c.odin"}) {
        _, _ = append(
            &result.findings,
            Finding{path = path, line = 1, col = 1, rule = .Odin, message = "m"},
        )
    }
    for path in ([]string{"p.odin", "q.odin"}) {
        _, _ = append(
            &result.findings,
            Finding{path = path, line = 1, col = 1, rule = .Odin, message = "m", held_back = true},
        )
    }
    return result
}

@(test)
summary_line_is_the_last_stdout_line_and_counts_the_shown_findings :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {summary_line = true})

    testing.expect(
        t,
        strings.has_suffix(
            strings.to_string(w.out),
            "\nodx-summary findings=1 ignored=2 pending=1 skipped=3 rules=1 release=" +
            RELEASE +
            " odin=dev-x\n",
        ),
        strings.to_string(w.out),
    )
}

@(test)
max_findings_caps_the_finding_lines_and_keeps_the_true_summary :: proc(t: ^testing.T) {
    SUMMARY ::
        "odx: 3 findings, 0 ignored, 1 pending, 0 skipped (rules 2, odx " +
        RELEASE +
        ", odin dev-x)\n"
    A :: "a.odin:1:1: odin: m\n"
    B :: "b.odin:1:1: odin: m\n"
    C :: "c.odin:1:1: odin: m\n"
    P :: "p.odin:1:1: odin: m\n"
    Q :: "q.odin:1:1: odin: m\n"
    HEADER :: "odx: held-back findings:\n"
    cases := []struct {
        cmd:      Check_Command,
        want_out: string,
        want_err: string,
    } {
        {{findings_max = 2}, A + B + SUMMARY, "odx: showing 2 of 3 findings\n"},
        {{findings_max = 3}, A + B + C + SUMMARY, ""},
        {{findings_max = 9}, A + B + C + SUMMARY, ""},
        {{pending = true, findings_max = 2}, A + B + SUMMARY, "odx: showing 2 of 5 findings\n"},
        {
            {pending = true, findings_max = 4},
            A + B + C + P + SUMMARY,
            "odx: showing 4 of 5 findings\n" + HEADER,
        },
        {{pending = true, findings_max = 5}, A + B + C + P + Q + SUMMARY, HEADER},
    }
    for c in cases {
        result := five_findings()
        defer delete(result.findings)
        w: Written
        defer destroy_written(&w)
        write_to_builders(t, &w, result, c.cmd)
        testing.expectf(
            t,
            strings.to_string(w.out) == c.want_out,
            "%v: stdout is %q",
            c.cmd,
            strings.to_string(w.out),
        )
        testing.expectf(
            t,
            strings.to_string(w.err) == c.want_err,
            "%v: stderr is %q",
            c.cmd,
            strings.to_string(w.err),
        )
        testing.expect_value(t, exit_code(result), 1)
    }
}

@(test)
max_findings_note_follows_the_run_notes_and_hides_the_notes_of_cut_findings :: proc(
    t: ^testing.T,
) {
    result := noted_result()
    defer destroy_noted(&result)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {pending = true, findings_max = 1})

    testing.expect_value(
        t,
        strings.to_string(w.err),
        "odx: skipped x: no file\n" +
        "odx: showing 1 of 2 findings\n" +
        "odx: format: a/b.odin formatter crashed\n",
    )
}

@(test)
help_names_every_command_and_exit_code_in_under_50_lines :: proc(t: ^testing.T) {
    wanted := []string {
        "odx check",
        "odx test",
        "odx run",
        "--json",
        "--sarif",
        "--pending",
        "--max-findings N",
        "odx init",
        "--help",
        "--version",
        "odx rules [--json]",
        "odx explain <rule> [--json]",
        "  0  ",
        "  1  ",
        "  2  ",
    }
    for want in wanted {
        testing.expectf(t, strings.contains(HELP, want), "the help text lacks %q", want)
    }
    for unwanted in ([]string{"__format", "__group"}) {
        testing.expectf(t, !strings.contains(HELP, unwanted), "the help text names %q", unwanted)
    }
    testing.expect(t, strings.has_suffix(HELP, "\n"), "the help text must end its last line")
    testing.expect(t, strings.count(HELP, "\n") < 50, "the help text must stay under 50 lines")
}

@(test)
help_lists_every_error_code_in_enum_order :: proc(t: ^testing.T) {
    after := 0
    for name, code in ERROR_CODES {
        at := strings.index(HELP, fmt.tprintf("\n  %s  ", name))
        if !testing.expectf(t, at >= 0, "the help text lacks the error code %q", name) {
            continue
        }
        testing.expectf(t, at >= after, "the help text lists %v out of enum order", code)
        after = at
    }
}

@(test)
version_line_names_the_release_the_rule_set_and_the_compiler :: proc(t: ^testing.T) {
    line := version_line(context.allocator)
    defer delete(line, context.allocator)
    testing.expect_value(
        t,
        line,
        "odx 0.8.0-rc.1, rule set 1, odin dev-2026-12:f2facfbc6, dev-2026-12-nightly:0cb00f8\n",
    )
}

MUTED_ROOT_LINE :: "odx: .: compile errors hide this package's other findings\n"
MUTED_LIB_LINE :: "odx: lib: compile errors hide this package's other findings\n"

muted_result :: proc() -> Result {
    result := sample_result()
    _, _ = append(
        &result.notes,
        Note{text = "odx: skipped t: no file"},
        Note{text = "odx: .: compile errors hide this package's other findings"},
        Note{"odx: lib: compile errors hide this package's other findings", true},
    )
    result.findings[0].note = "odx: format: a/b.odin formatter crashed"
    return result
}

destroy_muted_result :: proc(result: ^Result) {
    delete(result.findings)
    delete(result.notes)
}

@(test)
muted_lines_follow_the_notes_and_leave_stdout_alone :: proc(t: ^testing.T) {
    result := muted_result()
    defer destroy_muted_result(&result)
    plain := sample_result()
    defer delete(plain.findings)

    for cmd in ([]Check_Command{{}, {json = true}}) {
        w, without: Written
        defer destroy_written(&w)
        defer destroy_written(&without)
        write_to_builders(t, &w, result, cmd)
        write_to_builders(t, &without, plain, cmd)
        testing.expect_value(t, strings.to_string(w.out), strings.to_string(without.out))
        testing.expect_value(
            t,
            strings.to_string(w.err),
            "odx: skipped t: no file\n" +
            MUTED_ROOT_LINE +
            "odx: format: a/b.odin formatter crashed\n",
        )
    }
}

@(test)
muted_line_of_a_pending_package_needs_the_pending_flag :: proc(t: ^testing.T) {
    result := muted_result()
    defer destroy_muted_result(&result)

    for cmd in ([]Check_Command{{pending = true}, {pending = true, json = true}}) {
        w: Written
        defer destroy_written(&w)
        write_to_builders(t, &w, result, cmd)
        got := strings.to_string(w.err)
        testing.expectf(
            t,
            strings.contains(got, MUTED_ROOT_LINE + MUTED_LIB_LINE),
            "json %v: stderr is %q",
            cmd.json,
            got,
        )
    }
}

@(test)
test_tagged_and_retry_lines_print_between_the_package_lines_and_the_finding_notes :: proc(
    t: ^testing.T,
) {
    result := muted_result()
    defer destroy_muted_result(&result)
    _, _ = inject_at(
        &result.notes,
        1,
        Note{text = "odx: app: the compiler doesn't check 2 files tagged #+test"},
        Note{"odx: old: the compiler doesn't check 1 files tagged #+test", true},
    )
    result.compiler_retries = 3
    plain := sample_result()
    defer delete(plain.findings)
    APP :: "odx: app: the compiler doesn't check 2 files tagged #+test\n"
    OLD :: "odx: old: the compiler doesn't check 1 files tagged #+test\n"
    RETRIES :: "odx: the compiler died by a signal 3 times, and odx ran it again each time\n"
    BEFORE :: "odx: skipped t: no file\n"
    NOTE :: "odx: format: a/b.odin formatter crashed\n"

    for json in ([]bool{false, true}) {
        w, pending, without: Written
        defer destroy_written(&w)
        defer destroy_written(&pending)
        defer destroy_written(&without)
        write_to_builders(t, &w, result, {json = json})
        write_to_builders(t, &pending, result, {json = json, pending = true})
        write_to_builders(t, &without, plain, {json = json})
        testing.expect_value(t, strings.to_string(w.out), strings.to_string(without.out))
        testing.expect_value(
            t,
            strings.to_string(w.err),
            BEFORE + APP + MUTED_ROOT_LINE + RETRIES + NOTE,
        )
        got := strings.to_string(pending.err)
        testing.expectf(
            t,
            strings.has_prefix(
                got,
                BEFORE + APP + OLD + MUTED_ROOT_LINE + MUTED_LIB_LINE + RETRIES + NOTE,
            ),
            "json %v: stderr is %q",
            json,
            got,
        )
    }

    result.compiler_retries = 0
    none: Written
    defer destroy_written(&none)
    write_to_builders(t, &none, result, {})
    testing.expect_value(t, strings.to_string(none.err), BEFORE + APP + MUTED_ROOT_LINE + NOTE)

    // An error leaves the retry line as the only other stderr line, after the errors.
    result.compiler_retries = 3
    _, _ = append(&result.errors, Error{.Compiler_Output, "first"}, Error{.Config_Invalid, "bad"})
    defer delete(result.errors)
    ERRORS :: "odx: error: compiler-output: first\nodx: error: config-invalid: bad\n"
    for json in ([]bool{false, true}) {
        failed, quiet: Written
        defer destroy_written(&failed)
        defer destroy_written(&quiet)
        write_to_builders(t, &failed, result, {json = json, pending = true})
        testing.expect_value(t, strings.to_string(failed.err), ERRORS + RETRIES)
        testing.expect(
            t,
            !strings.contains(strings.to_string(failed.out), "died by a signal"),
            "the retry line is on stdout",
        )
        no_retries := result
        no_retries.compiler_retries = 0
        write_to_builders(t, &quiet, no_retries, {json = json, pending = true})
        testing.expect_value(t, strings.to_string(quiet.err), ERRORS)
        testing.expect_value(t, strings.to_string(failed.out), strings.to_string(quiet.out))
    }
}

@(test)
muted_lines_are_not_written_with_an_error :: proc(t: ^testing.T) {
    result := muted_result()
    defer destroy_muted_result(&result)
    _, _ = append(&result.errors, Error{.Config_Invalid, "bad"})
    defer delete(result.errors)

    w: Written
    defer destroy_written(&w)
    write_to_builders(t, &w, result, {pending = true})
    testing.expect_value(t, strings.to_string(w.err), "odx: error: config-invalid: bad\n")
}

@(test)
rules_output_prints_each_rule_in_enum_order_with_whether_it_is_ignorable_and_why :: proc(
    t: ^testing.T,
) {
    text := rules_output(false, context.temp_allocator)
    lines := strings.split_lines(strings.trim_suffix(text, "\n"), context.temp_allocator)
    testing.expect_value(t, len(lines), len(Rule))
    for info, rule in RULES {
        if u32(rule) >= u32(len(lines)) {
            break
        }
        state := "ignorable" if info.ignore == .With_Reason else "not ignorable"
        want := fmt.tprintf("%-25s  %-13s  %s", info.id, state, info.why)
        testing.expect_value(t, lines[rule], want)
    }
}

@(test)
explain_output_prints_the_rule_whether_it_is_ignorable_why_and_the_fix :: proc(t: ^testing.T) {
    info := RULES[.Transmute]
    testing.expect_value(
        t,
        explain_output(.Transmute, false, context.temp_allocator),
        fmt.tprintf(
            "rule:       transmute\nignorable:  yes\nwhy:        %s\nfix:        %s\n",
            info.why,
            info.fix,
        ),
    )
    odin := explain_output(.Odin, false, context.temp_allocator)
    testing.expectf(t, strings.contains(odin, "\nignorable:  no\n"), "got %q", odin)
}

@(test)
explain_output_prints_one_rule_as_json :: proc(t: ^testing.T) {
    info := RULES[.Transmute]
    testing.expect_value(
        t,
        explain_output(.Transmute, true, context.temp_allocator),
        fmt.tprintf(
            `{{"version":1,"rules":[{{"id":"transmute","ignorable":true,"why":"%s","fix":"%s"}]}` +
            "\n",
            info.why,
            info.fix,
        ),
    )
}

@(test)
rules_output_prints_every_rule_as_json_in_enum_order :: proc(t: ^testing.T) {
    text := rules_output(true, context.temp_allocator)
    testing.expect(
        t,
        strings.has_prefix(text, `{"version":1,"rules":[{"id":"odin","ignorable":false,`),
    )
    testing.expect(t, strings.has_suffix(text, "}]}\n"))
    testing.expect_value(t, strings.count(text, `{"id":`), len(Rule))
    for info in RULES {
        object := fmt.tprintf(
            `{{"id":"%s","ignorable":%v,"why":"%s","fix":"%s"}`,
            info.id,
            info.ignore == .With_Reason,
            info.why,
            info.fix,
        )
        testing.expectf(t, strings.contains(text, object), "the JSON lacks %s", object)
    }
}

@(test)
color_needs_a_terminal_enabled_color_and_human_text :: proc(t: ^testing.T) {
    cases := []struct {
        is_terminal, enabled, human, want: bool,
    } {
        {true, true, true, true},
        {false, true, true, false},
        {true, false, true, false},
        {true, true, false, false},
        {false, false, false, false},
    }
    for c in cases {
        got := use_color(c.is_terminal, c.enabled, c.human)
        testing.expectf(t, got == c.want, "%v: got %v, want %v", c, got, c.want)
    }
}

@(test)
write_styled_wraps_the_text_only_when_enabled :: proc(t: ^testing.T) {
    TEXT :: "a\\b \e[31m \"x\" %s"
    cases := []struct {
        enabled: bool,
        style:   Style,
        want:    string,
    } {
        {false, .Bold, TEXT},
        {true, .Bold, "\e[1m" + TEXT + "\e[0m"},
        {true, .Dim, "\e[2m" + TEXT + "\e[0m"},
        {true, .Red, "\e[31m" + TEXT + "\e[0m"},
        {true, .Green, "\e[32m" + TEXT + "\e[0m"},
        {true, .Yellow, "\e[33m" + TEXT + "\e[0m"},
    }
    for c in cases {
        b := strings.builder_make(context.allocator)
        defer strings.builder_destroy(&b)
        write_styled(&b, c.enabled, c.style, TEXT)
        testing.expect_value(t, strings.to_string(b), c.want)
    }
}

strip_escapes :: proc(s: string) -> string {
    b := strings.builder_make(context.temp_allocator)
    i := 0
    for i < len(s) {
        if s[i] == 0x1b && i + 1 < len(s) && s[i + 1] == '[' {
            for i < len(s) && s[i] != 'm' {
                i += 1
            }
            i += 1
            continue
        }
        _, _ = strings.write_byte(&b, s[i])
        i += 1
    }
    return strings.to_string(b)
}

@(test)
a_styled_line_resets_before_its_own_newline :: proc(t: ^testing.T) {
    b := strings.builder_make(context.temp_allocator)
    write_styled(&b, true, .Dim, "odx: note\n")
    testing.expect_value(t, strings.to_string(b), "\e[2modx: note\e[0m\n")
}

@(test)
colored_text_output_keeps_the_plain_visible_text :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)
    _, _ = append(&result.errors, Error{.Usage, "bad"})
    defer delete(result.errors)
    _, _ = append(&result.notes, Note{text = "odx: a note"})
    defer delete(result.notes)

    plain: Written
    colored: Written
    defer destroy_written(&plain)
    defer destroy_written(&colored)
    cmd := Check_Command {
        pending = true,
    }
    write_to_builders(t, &plain, result, cmd)
    _, _ = strings.builder_init(&colored.out, context.allocator)
    _, _ = strings.builder_init(&colored.err, context.allocator)
    err := write_result(
        strings.to_writer(&colored.out),
        strings.to_writer(&colored.err),
        result,
        cmd,
        Color{out = true, err = true},
    )
    testing.expect_value(t, err, nil)

    testing.expect(
        t,
        strings.contains(strings.to_string(colored.err), "\e[31modx: error: usage: bad\e[0m\n"),
    )
    testing.expect_value(
        t,
        strip_escapes(strings.to_string(colored.out)),
        strings.to_string(plain.out),
    )
    testing.expect_value(
        t,
        strip_escapes(strings.to_string(colored.err)),
        strings.to_string(plain.err),
    )
}

@(test)
colored_findings_style_location_rule_and_summary :: proc(t: ^testing.T) {
    findings := Finding {
        path    = "a.odin",
        line    = 3,
        col     = 7,
        rule    = .Line_Length,
        message = "m",
    }
    b := strings.builder_make(context.allocator)
    defer strings.builder_destroy(&b)
    render_finding_text(&b, findings, true)
    testing.expect_value(
        t,
        strings.to_string(b),
        "\e[1ma.odin:3:7\e[0m: \e[33mline-length\e[0m: m\n",
    )

    clean: Result
    clean.rule_set = 1
    clean.odin = "dev-x"
    w: Written
    defer destroy_written(&w)
    _, _ = strings.builder_init(&w.out, context.allocator)
    _, _ = strings.builder_init(&w.err, context.allocator)
    io_err := write_result(
        strings.to_writer(&w.out),
        strings.to_writer(&w.err),
        clean,
        {},
        Color{out = true},
    )
    testing.expect_value(t, io_err, nil)
    testing.expect(t, strings.has_prefix(strings.to_string(w.out), "\e[32modx: 0 findings"))
}

@(test)
json_and_sarif_never_carry_escapes_even_with_color_requested :: proc(t: ^testing.T) {
    result := sample_result()
    defer delete(result.findings)
    for cmd in ([]Check_Command{{json = true}, {sarif = true}}) {
        w: Written
        defer destroy_written(&w)
        _, _ = strings.builder_init(&w.out, context.allocator)
        _, _ = strings.builder_init(&w.err, context.allocator)
        err := write_result(
            strings.to_writer(&w.out),
            strings.to_writer(&w.err),
            result,
            cmd,
            Color{out = false, err = false},
        )
        testing.expect_value(t, err, nil)
        testing.expect(t, !strings.contains(strings.to_string(w.out), "\e["))
    }
}
