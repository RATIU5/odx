package odx

import "core:fmt"
import "core:odin/ast"
import "core:strings"
import "core:testing"

@(private = "file")
assert_split_positions :: proc(src: string) -> [dynamic][2]int {
    file, parse_error := parse_source(src, context.allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    positions := make([dynamic][2]int, context.allocator)
    for f in findings {
        if f.rule == .Assert_Split {
            append(&positions, [2]int{f.line, f.col})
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
        want: [][2]int,
    } {
        {"assert", "assert(a && b)", {{4, 5}}},
        {"ensure", "ensure(a && b)", {{4, 5}}},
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
        src := strings.concatenate(
            {"package a\n\nf :: proc(a, b, c: bool) {\n    ", c.body, "\n}\n"},
        )
        got := assert_split_positions(src)
        testing.expectf(t, len(got) == len(c.want), "%s: got %v, want %v", c.name, got, c.want)
        if len(got) == len(c.want) {
            for want, i in c.want {
                testing.expectf(t, got[i] == want, "%s: got %v, want %v", c.name, got[i], want)
            }
        }
    }
}

@(private = "file")
Time_In_Test_Want :: struct {
    line:    int,
    col:     int,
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
time_in_test_findings :: proc(src: string) -> [dynamic]Finding {
    file, parse_error := parse_source(src, context.allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    found := make([dynamic]Finding, context.allocator)
    for f in findings {
        if f.rule == .Time_In_Test {
            append(&found, f)
        }
    }
    return found
}

@(test)
time_in_test_reports_one_finding_per_test_that_uses_the_real_clock :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    for c in TIME_IN_TEST_CASES {
        src := strings.concatenate({"package a\n\n", c.imports, "\n\n", c.body})
        first_body_line := 5 + strings.count(c.imports, "\n")
        got := time_in_test_findings(src)
        testing.expectf(t, len(got) == len(c.want), "%s: got %v, want %v", c.name, got, c.want)
        if len(got) == len(c.want) {
            for want, i in c.want {
                line, col := got[i].line - first_body_line + 1, got[i].col
                testing.expectf(
                    t,
                    line == want.line && col == want.col && got[i].message == want.message,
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
condition_findings :: proc(src: string) -> [dynamic]Finding {
    file, parse_error := parse_source(src, context.allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    found := make([dynamic]Finding, context.allocator)
    for f in findings {
        if f.rule == .Condition_Complexity {
            append(&found, f)
        }
    }
    return found
}

@(private = "file")
CONDITION_SRC_HEAD ::
    "package a\n\ng :: proc(a: bool) -> bool {\n    return a\n}\n\n" +
    "f :: proc(a, b, c, d, e: bool, n: int) -> bool {\n    "

@(private = "file")
CONDITION_WANT_MESSAGE ::
    "this condition joins %d operands with && and ||, more than 4; " + "name the parts or split it"

@(test)
condition_complexity_reports_a_tree_of_more_than_four_operands_at_its_root :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:  string,
        body:  string,
        wants: []struct {
            line, col, operands: int,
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
        src := strings.concatenate({CONDITION_SRC_HEAD, c.body, "\n    return a\n}\n"})
        got := condition_findings(src)
        testing.expectf(t, len(got) == len(c.wants), "%s: got %v, want %v", c.name, got, c.wants)
        if len(got) == len(c.wants) {
            for want, i in c.wants {
                message := fmt.tprintf(CONDITION_WANT_MESSAGE, want.operands)
                testing.expectf(
                    t,
                    got[i].line == want.line + 7 &&
                    got[i].col == want.col &&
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
        want: int,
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
            strings.concatenate({"package a\n\nx := ", c.expr, "\n"}),
            context.allocator,
        )
        assert(parse_error == nil)
        decl := file.decls[0].derived.(^ast.Value_Decl)
        got := count_condition_operands(decl.values[0])
        testing.expectf(t, got == c.want, "%s: got %d, want %d", c.expr, got, c.want)
    }
}

@(private = "file")
loop_bound_positions :: proc(t: ^testing.T, src: string) -> [dynamic][2]int {
    file, parse_error := parse_source(src, context.allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    positions := make([dynamic][2]int, context.allocator)
    for f in findings {
        if f.rule == .Loop_Bound {
            testing.expect_value(t, f.message, LOOP_BOUND_MESSAGE)
            append(&positions, [2]int{f.line, f.col})
        }
    }
    return positions
}

@(test)
loop_bound_reports_a_for_with_no_init_condition_or_post_statement :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    head := "package a\n\nf :: proc(cond: bool, n: int, xs: []int) {\n"
    cases := []struct {
        name:  string,
        body:  string,
        wants: [][2]int,
    } {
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
    for c in cases {
        got := loop_bound_positions(t, strings.concatenate({head, c.body, "}\n"}))
        testing.expectf(t, len(got) == len(c.wants), "%s: got %v, want %v", c.name, got, c.wants)
        if len(got) == len(c.wants) {
            for want, i in c.wants {
                testing.expectf(t, got[i] == want, "%s: got %v, want %v", c.name, got[i], want)
            }
        }
    }
}
