package odx

import "core:fmt"
import "core:odin/ast"
import "core:strings"
import "core:testing"

@(private = "file")
assert_split_positions :: proc(source: string) -> [dynamic][2]u32 {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    positions := make([dynamic][2]u32, context.allocator)
    for f in findings {
        if f.rule == .Assert_Split {
            _, _ = append(&positions, [2]u32{u32(f.line), u32(f.col)})
        }
    }
    return positions
}

@(test)
assert_split_reports_a_top_level_and_in_assert_or_ensure :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name: string,
        body: string,
        want: [][2]u32,
    } {
        {"assert", "assert(a && b)", {{4, 5}}},
        {"ensure", "ensure(a && b)", {{4, 5}}},
        {"assert_contextless", "assert_contextless(a && b)", {{4, 5}}},
        {"ensure_contextless", "ensure_contextless(a && b)", {{4, 5}}},
        {"fmt.assertf", `fmt.assertf(a && b, "m")`, {{4, 5}}},
        {"fmt.ensuref", `fmt.ensuref(a && b, "m")`, {{4, 5}}},
        {"log.assert", "log.assert(a && b)", {{4, 5}}},
        {"log.assertf", `log.assertf(a && b, "m")`, {{4, 5}}},
        {"log.ensure", "log.ensure(a && b)", {{4, 5}}},
        {"log.ensuref", `log.ensuref(a && b, "m")`, {{4, 5}}},
        {"runtime.assert", "runtime.assert(a && b)", {{4, 5}}},
        {"a compile-time assert", "#assert(true && true)", {{4, 5}}},
        {"a compile-time or", "#assert(true || false)", {}},
        {"a chain fires once", "assert(a && b && c)", {{4, 5}}},
        {"parentheses are stripped", "assert((a && b))", {{4, 5}}},
        {"a message after the condition", `assert(a && b, "m")`, {{4, 5}}},
        {"a plain condition", "assert(a)", {}},
        {"an or", "assert(a || b)", {}},
        {"an and nested in a call", "assert(f(a && b))", {}},
        {"an and under an or", "assert(a || b && c)", {}},
        {"a selector callee", "x.assert(a && b)", {}},
        {"another callee", "check(a && b)", {}},
        {"no arguments", "assert()", {}},
    }
    for c in cases {
        source := strings.concatenate(
            {
                "package a\n",
                `import "base:runtime"; import "core:fmt"; import "core:log"`,
                "\nf :: proc(a, b, c: bool) {\n    ",
                c.body,
                "\n}\n",
            },
            context.temp_allocator,
        )
        got := assert_split_positions(source)
        testing.expectf(t, len(got) == len(c.want), "%s: got %v, want %v", c.name, got, c.want)
        if len(got) == len(c.want) {
            for want, i in c.want {
                testing.expectf(t, got[i] == want, "%s: got %v, want %v", c.name, got[i], want)
            }
        }
    }
}

@(test)
assert_split_reports_a_file_scope_compile_time_and :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := assert_split_positions("package a\n\n#assert(true && true)\n#assert(true, \"m\")\n")
    testing.expectf(t, len(got) == 1 && got[0] == {3, 1}, "got %v", got)
}

@(private = "file")
Time_In_Test_Want :: struct {
    line:    u32,
    col:     u32,
    message: string,
}

@(private = "file")
Time_In_Test_Case :: struct {
    name:    string,
    imports: string,
    body:    string,
    want:    []Time_In_Test_Want,
}

@(private = "file", rodata)
TIME_IN_TEST_CASES := [?]Time_In_Test_Case {
    {
        "sleep",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n    time.sleep(time.Second)\n}\n",
        {{2, 1, "`slow` uses the real clock: time.sleep"}},
    },
    {
        "now",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n    _ = time.now()\n}\n",
        {{2, 1, "`slow` uses the real clock: time.now"}},
    },
    {
        "an aliased import",
        `import clk "core:time"`,
        "@(test)\nslow :: proc() {\n    clk.sleep(1)\n}\n",
        {{2, 1, "`slow` uses the real clock: clk.sleep"}},
    },
    {
        "the default name of an aliased import",
        `import clk "core:time"`,
        "@(test)\nslow :: proc() {\n    time.sleep(1)\n}\n",
        {},
    },
    {
        "a nested proc literal",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n    f := proc() {\n        time.sleep(1)\n    }\n    f()\n}\n",
        {{2, 1, "`slow` uses the real clock: time.sleep"}},
    },
    {
        "several calls are one finding with each callee once",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n" +
        "    time.sleep(1)\n    _ = time.now()\n    time.sleep(2)\n    _ = time.tick_now()\n}\n",
        {{2, 1, "`slow` uses the real clock: time.sleep, time.now, time.tick_now"}},
    },
    {
        "more than seven callees",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n" +
        "    time.sleep(1)\n    _ = time.now()\n    _ = time.tick_now()\n" +
        "    _ = time.tick_since({})\n    _ = time.since({})\n    sw: time.Stopwatch\n" +
        "    time.stopwatch_start(&sw)\n    time.stopwatch_stop(&sw)\n" +
        "    time.accurate_sleep(1)\n}\n",
        {
            {
                2,
                1,
                "`slow` uses the real clock: time.sleep, time.now, time.tick_now, " +
                "time.tick_since, time.since, time.stopwatch_start, time.stopwatch_stop, " +
                "and 1 more",
            },
        },
    },
    {
        "two tests are two findings",
        `import "core:time"`,
        "@(test)\na :: proc() {\n    time.sleep(1)\n}\n\n" +
        "@(test)\nb :: proc() {\n    _ = time.now()\n}\n",
        {
            {2, 1, "`a` uses the real clock: time.sleep"},
            {7, 1, "`b` uses the real clock: time.now"},
        },
    },
    {
        "a test with other attributes",
        `import "core:time"`,
        "@(private)\n@(test)\nslow :: proc() {\n    time.sleep(1)\n}\n",
        {{3, 1, "`slow` uses the real clock: time.sleep"}},
    },
    {
        "a sync timed wait",
        "import \"core:sync\"\nimport \"core:time\"",
        "@(test)\nslow :: proc(c: ^sync.Cond, m: ^sync.Mutex) {\n" +
        "    _ = sync.cond_wait_with_timeout(c, m, 1)\n}\n",
        {{2, 1, "`slow` uses the real clock: sync.cond_wait_with_timeout"}},
    },
    {
        "a sync timed wait without a sync import",
        `import "core:time"`,
        "@(test)\nslow :: proc(c: ^sync.Cond, m: ^sync.Mutex) {\n" +
        "    _ = sync.cond_wait_with_timeout(c, m, 1)\n}\n",
        {},
    },
    {
        "a plain sync wait",
        `import "core:sync"`,
        "@(test)\nslow :: proc(c: ^sync.Cond, m: ^sync.Mutex) {\n    sync.cond_wait(c, m)\n}\n",
        {},
    },
    {"not a test", `import "core:time"`, "slow :: proc() {\n    time.sleep(1)\n}\n", {}},
    {
        "another attribute",
        `import "core:time"`,
        "@(private)\nslow :: proc() {\n    time.sleep(1)\n}\n",
        {},
    },
    {"no time import", "", "@(test)\nslow :: proc() {\n    time.sleep(1)\n}\n", {}},
    {
        "a sleep of zero",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n    time.sleep(0)\n}\n",
        {},
    },
    {
        "a sleep of zero beside another clock call",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n    time.sleep(0)\n    _ = time.now()\n}\n",
        {{2, 1, "`slow` uses the real clock: time.now"}},
    },
    {
        "pure helpers",
        `import "core:time"`,
        "@(test)\nfast :: proc() {\n    _ = time.duration_seconds(time.Second)\n" +
        "    _ = time.diff({}, {})\n    _ = time.tick_diff({}, {})\n" +
        "    _ = time.tick_add({}, 1)\n}\n",
        {},
    },
    {
        "another package's sleep",
        `import "core:time"`,
        "@(test)\nslow :: proc() {\n    other.sleep(1)\n}\n",
        {},
    },
}

@(private = "file")
time_in_test_findings :: proc(source: string) -> [dynamic]Finding {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    found := make([dynamic]Finding, context.allocator)
    for f in findings {
        if f.rule == .Time_In_Test {
            _, _ = append(&found, f)
        }
    }
    return found
}

@(test)
time_in_test_reports_one_finding_per_test_that_uses_the_real_clock :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    for c in TIME_IN_TEST_CASES {
        source := strings.concatenate(
            {"package a\n\n", c.imports, "\n\n", c.body},
            context.temp_allocator,
        )
        first_body_line := 5 + u32(strings.count(c.imports, "\n"))
        got := time_in_test_findings(source)
        testing.expectf(t, len(got) == len(c.want), "%s: got %v, want %v", c.name, got, c.want)
        if len(got) == len(c.want) {
            for want, i in c.want {
                line, col := got[i].line - first_body_line + 1, got[i].col
                testing.expectf(
                    t,
                    u32(line) == want.line &&
                    u32(col) == want.col &&
                    got[i].message == want.message,
                    "%s: got %d:%d %q, want %v",
                    c.name,
                    line,
                    col,
                    got[i].message,
                    want,
                )
            }
        }
    }
}

@(private = "file")
condition_findings :: proc(source: string) -> [dynamic]Finding {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    found := make([dynamic]Finding, context.allocator)
    for f in findings {
        if f.rule == .Condition_Complexity {
            _, _ = append(&found, f)
        }
    }
    return found
}

@(private = "file")
CONDITION_SOURCE_HEAD ::
    "package a\n\ng :: proc(a: bool) -> bool {\n    return a\n}\n\n" +
    "f :: proc(a, b, c, d, e: bool, n: int) -> bool {\n    "

@(private = "file")
CONDITION_WANT_MESSAGE :: "this condition joins %d operands with && and ||, more than 4"

@(test)
condition_complexity_reports_a_tree_of_more_than_four_operands_at_its_root :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:  string,
        body:  string,
        wants: []struct {
            line, col, operands: u32,
        },
    } {
        {"a chain of five", "return a && b && c && d && e", {{1, 12, 5}}},
        {"a chain of six fires once", "return a && b && c && d && e && a", {{1, 12, 6}}},
        {"parentheses and mixed operators", "x := (a || b) && (c || d) && e", {{1, 10, 5}}},
        {"mixed precedence", "return a || b && c || d && e", {{1, 12, 5}}},
        {"an if condition", "if a && b && c && d && e {\n    }", {{1, 8, 5}}},
        {"unary operands", "return !a && !b && !c && !d && !e", {{1, 12, 5}}},
        {
            "two trees in one statement",
            "return (a && b && c && d && e) == (a || b || c || d || e)",
            {{1, 13, 5}, {1, 40, 5}},
        },
        {"exactly four", "return a && b && c && d", {}},
        {"an or chain of four", "return a || b || c || d", {}},
        {"four through parentheses", "return (a || b) && (c || d)", {}},
        {"a negated group is one operand", "return !(a && b) && !(c && d) && e", {}},
        {
            "call arguments count on their own",
            "return g(a && b && c) && g(a && b && c) && g(a && b)",
            {},
        },
        {"call arguments over the limit", "return g(a && b && c && d && e) && a", {{1, 14, 5}}},
        {"two statements of three", "x := a && b && c\n    y := d && e && a", {}},
        {
            "comparisons across two statements",
            "x := n > 1 && n < 9 && n != 5\n    y := n != 6 && n != 7",
            {},
        },
    }
    for c in cases {
        source := strings.concatenate(
            {CONDITION_SOURCE_HEAD, c.body, "\n    return a\n}\n"},
            context.temp_allocator,
        )
        got := condition_findings(source)
        testing.expectf(t, len(got) == len(c.wants), "%s: got %v, want %v", c.name, got, c.wants)
        if len(got) == len(c.wants) {
            for want, i in c.wants {
                message := fmt.tprintf(CONDITION_WANT_MESSAGE, want.operands)
                testing.expectf(
                    t,
                    u32(got[i].line) == want.line + 7 &&
                    u32(got[i].col) == want.col &&
                    got[i].message == message,
                    "%s: got %d:%d %q, want %v",
                    c.name,
                    got[i].line,
                    got[i].col,
                    got[i].message,
                    want,
                )
            }
        }
    }
}

@(test)
count_condition_operands_counts_the_leaves_of_an_and_or_tree :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        expr: string,
        want: u32,
    } {
        {"a", 1},
        {"((a))", 1},
        {"a == b", 1},
        {"a && b", 2},
        {"!a && !b", 2},
        {"(a || b) && (c || d)", 4},
        {"a && (b && (c && d))", 4},
        {"f(a && b) && c", 2},
        {"!(a && b)", 1},
    }
    for c in cases {
        file, parse_error := parse_source(
            strings.concatenate({"package a\n\nx := ", c.expr, "\n"}, context.temp_allocator),
            context.allocator,
        )
        assert(parse_error == nil)
        decl := file.decls[0].derived.(^ast.Value_Decl)
        got := count_condition_operands(decl.values[0])
        testing.expectf(t, got == c.want, "%s: got %d, want %d", c.expr, got, c.want)
    }
}

@(private = "file")
loop_bound_positions :: proc(t: ^testing.T, source: string) -> [dynamic][2]u32 {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    positions := make([dynamic][2]u32, context.allocator)
    for f in findings {
        if f.rule == .Loop_Bound {
            testing.expect_value(t, f.message, LOOP_BOUND_MESSAGE)
            _, _ = append(&positions, [2]u32{u32(f.line), u32(f.col)})
        }
    }
    return positions
}

@(private = "file")
Loop_Case :: struct {
    name:  string,
    body:  string,
    wants: [][2]u32,
}

@(private = "file")
expect_loop_cases :: proc(t: ^testing.T, cases: []Loop_Case) {
    head := "package a\n\nf :: proc(cond: bool, n: int, xs: []int) {\n"
    for c in cases {
        got := loop_bound_positions(
            t,
            strings.concatenate({head, c.body, "}\n"}, context.temp_allocator),
        )
        testing.expectf(t, len(got) == len(c.wants), "%s: got %v, want %v", c.name, got, c.wants)
        if len(got) == len(c.wants) {
            for want, i in c.wants {
                testing.expectf(t, got[i] == want, "%s: got %v, want %v", c.name, got[i], want)
            }
        }
    }
}

@(test)
loop_bound_reports_a_for_with_no_init_condition_or_post_statement :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []Loop_Case {
        {"a bare for", "    for {\n        break\n    }\n", {{4, 5}}},
        {"a for on true", "    for true {\n        break\n    }\n", {{4, 5}}},
        {"a for with empty clauses", "    for ;; {\n        break\n    }\n", {{4, 5}}},
        {"a labeled for", "    outer: for {\n        break outer\n    }\n", {{4, 12}}},
        {
            "a proc literal in a bounded loop",
            "    for i in 0 ..< n {\n        g := proc() {\n" +
            "            for {\n            }\n        }\n        g()\n    }\n",
            {{6, 13}},
        },
        {
            "nested infinite loops",
            "    for {\n        for {\n        }\n    }\n",
            {{4, 5}, {5, 9}},
        },
        {"a condition", "    for cond {\n    }\n", {}},
        {"a counter", "    for i := 0; i < n; i += 1 {\n    }\n", {}},
        {"an init with no condition", "    for i := 0; ; i += 1 {\n        break\n    }\n", {}},
        {
            "a post with no condition",
            "    i := 0\n    for ; ; i += 1 {\n        break\n    }\n",
            {},
        },
        {"a range over a slice", "    for x in xs {\n    }\n", {}},
        {"a range over numbers", "    for i in 0 ..< n {\n    }\n", {}},
        {"a condition on a literal other than true", "    for false {\n    }\n", {}},
    }
    expect_loop_cases(t, cases)
}

@(test)
loop_bound_accepts_a_counter_that_exits_at_a_limit :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []Loop_Case {
        {
            "a counter limit that returns",
            "    rounds := 0\n    for {\n        rounds += 1\n        if rounds > 32 {\n" +
            "            return\n        }\n    }\n",
            {},
        },
        {
            "a counter limit that breaks",
            "    rounds := 0\n    for {\n        rounds += 2\n        if rounds >= 32 {\n" +
            "            break\n        }\n    }\n",
            {},
        },
        {
            "a counter limit on a variable",
            "    rounds := 0\n    for {\n        rounds += 1\n        if rounds >= n {\n" +
            "            break\n        }\n    }\n",
            {},
        },
        {
            "a countdown",
            "    left := 8\n    for {\n        left -= 1\n        if left <= 0 {\n" +
            "            break\n        }\n    }\n",
            {},
        },
        {
            "a counter that nothing tests",
            "    rounds := 0\n    for {\n        rounds += 1\n    }\n",
            {{5, 5}},
        },
        {
            "a limit test that does not exit",
            "    rounds := 0\n    for {\n        rounds += 1\n        if rounds > 32 {\n" +
            "            rounds = 0\n        }\n    }\n",
            {{5, 5}},
        },
        {
            "a counter tested in the wrong direction",
            "    rounds := 0\n    for {\n        rounds += 1\n        if rounds < 32 {\n" +
            "            break\n        }\n    }\n",
            {{5, 5}},
        },
        {
            "an increment by zero",
            "    rounds := 0\n    for {\n        rounds += 0\n        if rounds > 32 {\n" +
            "            break\n        }\n    }\n",
            {{5, 5}},
        },
        {
            "a test of another variable",
            "    rounds := 0\n    for {\n        rounds += 1\n        if n > 32 {\n" +
            "            break\n        }\n    }\n",
            {{5, 5}},
        },
    }
    expect_loop_cases(t, cases)
}

@(test)
loop_bound_rejects_a_counter_that_can_miss_the_limit :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []Loop_Case {
        {
            "a step of two tested for equality",
            "    rounds := 1\n    for {\n        rounds += 2\n        if rounds == 10 {\n" +
            "            break\n        }\n    }\n",
            {{5, 5}},
        },
        {
            "a continue before the step",
            "    rounds := 0\n    for {\n        if cond {\n            continue\n        }\n" +
            "        rounds += 1\n        if rounds >= 3 {\n            break\n        }\n    }\n",
            {{5, 5}},
        },
        {
            "a counter declared inside the loop",
            "    for {\n        rounds := 0\n        rounds += 1\n        if rounds >= 10 {\n" +
            "            break\n        }\n    }\n",
            {{4, 5}},
        },
        {
            "a step of one tested for equality",
            "    rounds := 0\n    for {\n        rounds += 1\n        if rounds == 32 {\n" +
            "            break\n        }\n    }\n",
            {},
        },
        {
            "a countdown by one tested for equality",
            "    left := 8\n    for {\n        left -= 1\n        if left == 0 {\n" +
            "            break\n        }\n    }\n",
            {},
        },
        {
            "a continue inside a nested loop before the step",
            "    rounds := 0\n    for {\n        for x in xs {\n            if x == 0 {\n" +
            "                continue\n            }\n        }\n        rounds += 1\n" +
            "        if rounds >= 8 {\n            break\n        }\n    }\n",
            {},
        },
        {
            "a continue after the limit test",
            "    rounds := 0\n    for {\n        rounds += 1\n        if rounds >= 8 {\n" +
            "            break\n        }\n        if cond {\n            continue\n        }\n" +
            "    }\n",
            {},
        },
    }
    expect_loop_cases(t, cases)
}

@(private = "file")
Density_Want :: struct {
    line, col: u32,
    message:   string,
}

@(private = "file")
density_findings :: proc(source, path: string) -> [dynamic]Density_Want {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, path, &findings, &layout)
    got := make([dynamic]Density_Want, context.allocator)
    for f in findings {
        if f.rule == .Assert_Density {
            _, _ = append(&got, Density_Want{u32(f.line), u32(f.col), f.message})
        }
    }
    return got
}

@(private = "file")
density_message :: proc(subject: string, ops: u32) -> string {
    return fmt.aprintf(
        "%s has %d index, arithmetic and dereference operations and no `assert` or `ensure`",
        subject,
        ops,
        allocator = context.allocator,
    )
}

@(private = "file")
Density_Case :: struct {
    name:   string,
    source: string,
    path:   string,
    wants:  []Density_Want,
}

@(private = "file")
SIX_OPERATIONS :: "    x := a[0] + a[1] + a[2] + 1\n    _ = x\n"

@(private = "file")
expect_density :: proc(t: ^testing.T, cases: []Density_Case) {
    for c in cases {
        got := density_findings(c.source, c.path)
        testing.expectf(t, len(got) == len(c.wants), "%s: got %v, want %v", c.name, got, c.wants)
        if len(got) == len(c.wants) {
            for want, i in c.wants {
                testing.expectf(t, got[i] == want, "%s: got %v, want %v", c.name, got[i], want)
            }
        }
    }
}

@(test)
assert_density_counts_index_arithmetic_and_dereference_operations :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := "package a\n\nf :: proc(a: []int, p: ^int, i: int) {\n"
    f := "`f`"
    expect_density(
        t,
        {
            {
                "five operations",
                strings.concatenate(
                    {head, "    x := a[0] + a[1] + a[2]\n    _ = x\n}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
            {
                "six operations",
                strings.concatenate({head, SIX_OPERATIONS, "}\n"}, context.temp_allocator),
                "a.odin",
                {{3, 1, density_message(f, 6)}},
            },
            {
                "constant operations",
                strings.concatenate(
                    {head, "    x := 1 + 2 + 3 + 4 + 5 + 6 + 7\n    _ = x\n}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
            {
                "every listed binary operator",
                strings.concatenate(
                    {
                        head,
                        "    x := i + i - i * i / i % i %% i << i >> i\n",
                        "    y := i & i | i ~ i &~ i\n    _, _ = x, y\n}\n",
                    },
                    context.temp_allocator,
                ),
                "a.odin",
                {{3, 1, density_message(f, 12)}},
            },
            {
                "dereferences and indexes",
                strings.concatenate(
                    {head, "    p^ = a[0]\n    p^ = a[1]\n    p^ = a[2]\n}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {{3, 1, density_message(f, 6)}},
            },
            {
                "comparisons, logic, logical assignment, unary, whole slices and casts",
                strings.concatenate(
                    {
                        head,
                        "    x := -i\n    s := a[:]\n    b := i < 1\n    b &&= i > 0\n",
                        "    b ||= i > 0\n    y := int(i)\n    z := cast(int)i\n    w := ~i\n",
                        "    ok := i < 1 && i > 2 || i == 3 || i != 4 || i <= 5 || i >= 6\n",
                        "    _, _, _, _, _, _, _ = x, s, b, y, z, w, ok\n}\n",
                    },
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
        },
    )
}

@(test)
assert_density_counts_compound_assignments_and_bounded_slices :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := "package a\n\nf :: proc(a: []int, i: int) {\n"
    f := "`f`"
    expect_density(
        t,
        {
            {
                "every compound arithmetic and bit assignment",
                strings.concatenate(
                    {
                        head,
                        "    x := i\n    x += i\n    x -= i\n    x *= i\n    x /= i\n",
                        "    x %= i\n    x %%= i\n    x <<= 1\n    x >>= 1\n    x &= i\n",
                        "    x |= i\n    x ~= i\n    x &~= i\n    _ = x\n}\n",
                    },
                    context.temp_allocator,
                ),
                "a.odin",
                {{3, 1, density_message(f, 12)}},
            },
            {
                "slices with a bound",
                strings.concatenate(
                    {
                        head,
                        "    x, y, z := a[1:], a[:2], a[1:2]\n",
                        "    u, v, w := a[i:], a[:i], a[i:i]\n",
                        "    _, _, _, _, _, _ = x, y, z, u, v, w\n}\n",
                    },
                    context.temp_allocator,
                ),
                "a.odin",
                {{3, 1, density_message(f, 6)}},
            },
        },
    )
}

@(private = "file")
expect_literal_density :: proc(t: ^testing.T, head: string) {
    f := "`f`"
    literal := "this proc literal"
    expect_density(
        t,
        {
            {
                "a literal bound to a local is named by it",
                "package a\n\nf :: proc(a: []int) {\n    g := proc(a: []int) {\n" +
                "    " +
                SIX_OPERATIONS +
                "    }\n    g(a)\n}\n",
                "a.odin",
                {{4, 5, density_message("`g`", 6)}},
            },
            {
                "an unnamed literal is reported at its proc keyword",
                "package a\n\nf :: proc(a: []int) {\n    h(proc(a: []int) {\n" +
                "    " +
                SIX_OPERATIONS +
                "    })\n}\n",
                "a.odin",
                {{4, 7, density_message(literal, 6)}},
            },
            {
                "a nested literal's assert does not satisfy the parent",
                strings.concatenate(
                    {
                        head,
                        SIX_OPERATIONS,
                        "    g := proc() {\n        assert(true)\n    }\n    g()\n}\n",
                    },
                    context.temp_allocator,
                ),
                "a.odin",
                {{3, 1, density_message(f, 6)}},
            },
            {
                "a parent's assert does not satisfy a nested literal",
                "package a\n\nf :: proc(a: []int) {\n    assert(len(a) > 3)\n" +
                "    h(proc(a: []int) {\n    " +
                SIX_OPERATIONS +
                "    })\n}\n",
                "a.odin",
                {{5, 7, density_message(literal, 6)}},
            },
            {
                "a nested literal's operations do not count toward the parent",
                "package a\n\nf :: proc(a: []int) {\n    x := a[0] + a[1]\n" +
                "    g := proc(a: []int) {\n        y := a[0] + a[1]\n        _ = y\n    }\n" +
                "    g(a)\n    _ = x\n}\n",
                "a.odin",
                {},
            },
        },
    )
}

@(test)
assert_density_is_satisfied_by_an_assert_in_the_procs_own_body :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := "package a\n\nf :: proc(a: []int, p: ^int, i: int) {\n"
    expect_density(
        t,
        {
            {
                "an assert",
                strings.concatenate(
                    {head, "    assert(i > 0)\n", SIX_OPERATIONS, "}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
            {
                "an ensure",
                strings.concatenate(
                    {head, SIX_OPERATIONS, "    ensure(i > 0)\n}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
            {
                "an #assert",
                strings.concatenate(
                    {head, "    #assert(size_of(int) == 8)\n", SIX_OPERATIONS, "}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
        },
    )
    expect_literal_density(t, head)
}

@(test)
assert_density_counts_no_compile_time_constant_expression :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := "package a\n\nf :: proc(a: []int, i: int) {\n"
    f := "`f`"
    expect_density(
        t,
        {
            {
                "constant names, sizes and array lengths",
                strings.concatenate(
                    {
                        head,
                        "    x := os.O_RDWR | os.O_CREATE | os.O_TRUNC\n",
                        "    buf: [4 * 1024]u8\n",
                        "    y := (1 << 20) + (1 << 10) + size_of(int) * PAGE_SIZE\n",
                        "    z := -(MAX_A - 1) + MAX_B\n}\n",
                    },
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
            {
                "operations on variables still count",
                strings.concatenate(
                    {head, "    x := i + MAX_A + 1 + i * 2 + a[0] + i - 1\n    _ = x\n}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {{3, 1, density_message(f, 8)}},
            },
        },
    )
}

@(test)
assert_density_is_satisfied_by_the_core_assert_procs :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head :=
        "package a\nimport \"base:runtime\"; import \"core:fmt\"; import \"core:log\"\n" +
        "f :: proc(a: []int, p: ^int, i: int) {\n"
    f := "`f`"
    calls := [?]string {
        "fmt.assertf(i > 0, \"bad %d\", i)",
        "fmt.ensuref(i > 0, \"bad\")",
        "assert_contextless(i > 0)",
        "ensure_contextless(i > 0)",
        "log.assert(i > 0)",
        "log.assertf(i > 0, \"bad\")",
        "runtime.assert(i > 0)",
        "#assert(MAX_A > 0)",
    }
    cases := make([dynamic]Density_Case, context.temp_allocator)
    for call in calls {
        source := strings.concatenate(
            {head, "    ", call, "\n", SIX_OPERATIONS, "}\n"},
            context.temp_allocator,
        )
        _, _ = append(&cases, Density_Case{call, source, "a.odin", {}})
    }
    other := strings.concatenate(
        {head, "    v.assert(i > 0)\n    check.assertf(i > 0)\n", SIX_OPERATIONS, "}\n"},
        context.temp_allocator,
    )
    _, _ = append(
        &cases,
        Density_Case{"another receiver", other, "a.odin", {{3, 1, density_message(f, 6)}}},
    )
    expect_density(t, cases[:])
}

@(test)
assert_density_skips_tests_test_files_and_procs_without_a_body :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    f := "`f`"
    plain := strings.concatenate(
        {"package a\n\nf :: proc(a: []int) {\n", SIX_OPERATIONS, "}\n"},
        context.temp_allocator,
    )
    expect_density(
        t,
        {
            {
                "a test procedure",
                strings.concatenate(
                    {"package a\n\n@(test)\nf :: proc(a: []int) {\n", SIX_OPERATIONS, "}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {},
            },
            {
                "a procedure with another attribute",
                strings.concatenate(
                    {"package a\n\n@(private)\nf :: proc(a: []int) {\n", SIX_OPERATIONS, "}\n"},
                    context.temp_allocator,
                ),
                "a.odin",
                {{4, 1, density_message(f, 6)}},
            },
            {"a file named for tests", plain, "a_test.odin", {}},
            {
                "a foreign procedure and a procedure type",
                "package a\n\nforeign import lib \"system:c\"\n\nforeign lib {\n" +
                "    f :: proc(a: ^int) -> int ---\n}\n\nT :: proc(a: ^int) -> int\n",
                "a.odin",
                {},
            },
        },
    )
}

@(test)
assert_rules_follow_an_aliased_core_import :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package a

import rt "base:runtime"
import f "core:fmt"

g :: proc(a, b: bool) {
    rt.assert(a && b)
    f.assertf(a && b, "m")
}
`
    got := assert_split_positions(source)
    testing.expectf(t, len(got) == 2, "got %v", got)
}

@(test)
a_tag_that_stops_the_divide_by_zero_trap_is_vet_disabled :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name: string,
        tag:  string,
        want: string,
    } {
        {"zero", "integer-division-by-zero:zero", "integer-division-by-zero:zero"},
        {"self", "integer-division-by-zero:self", "integer-division-by-zero:self"},
        {"all-bits", "integer-division-by-zero:all-bits", "integer-division-by-zero:all-bits"},
        {
            "after another feature",
            "using-stmt integer-division-by-zero:zero // why",
            "integer-division-by-zero:zero",
        },
        {"trap", "integer-division-by-zero:trap", ""},
        {"another feature", "dynamic-literals", ""},
        {"in a trailing comment", "using-stmt // integer-division-by-zero:zero", ""},
    }
    for c in cases {
        source := strings.concatenate(
            {"#+feature ", c.tag, "\npackage a\n"},
            context.temp_allocator,
        )
        header := scan_header(source, context.temp_allocator)
        findings := make([dynamic]Finding, context.temp_allocator)
        check_file_tags(&findings, "a.odin", source, header.tags[:], context.temp_allocator)
        got := ""
        for f in findings {
            if f.rule == .Vet_Disabled {
                got = f.message
            }
        }
        want := c.want
        if want != "" {
            parts := []string{"this tag turns off runtime checks: ", want}
            want = strings.concatenate(parts, context.temp_allocator)
        }
        testing.expectf(t, got == want, "%s: got %q, want %q", c.name, got, want)
    }
}
