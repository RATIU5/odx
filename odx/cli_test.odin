package odx

import "core:testing"

@(test)
parse_args_accepts_each_command :: proc(t: ^testing.T) {
    cases := []struct {
        args: []string,
        want: Parsed_Args,
    } {
        {{"check"}, Check_Command{}},
        {{"check", "--json"}, Check_Command{json = true}},
        {{"check", "--pending"}, Check_Command{pending = true}},
        {{"check", "--pending", "--json"}, Check_Command{json = true, pending = true}},
        {{"check", "--max-findings", "2"}, Check_Command{findings_max = 2}},
        {{"check", "--max-findings", "1"}, Check_Command{findings_max = 1}},
        {{"check", "--max-findings", "1000000000"}, Check_Command{findings_max = 1_000_000_000}},
        {
            {"check", "--pending", "--max-findings", "3"},
            Check_Command{pending = true, findings_max = 3},
        },
        {
            {"check", "--max-findings", "3", "--pending"},
            Check_Command{pending = true, findings_max = 3},
        },
        {
            {"check", "--max-findings", "9223372036854775807"},
            Check_Command{findings_max = max(i64)},
        },
        {{"check", "--summary-line"}, Check_Command{summary_line = true}},
        {
            {"check", "--summary-line", "--max-findings", "2"},
            Check_Command{summary_line = true, findings_max = 2},
        },
        {{"check", "--sarif"}, Check_Command{sarif = true}},
        {{"check", "--pending", "--sarif"}, Check_Command{pending = true, sarif = true}},
        {{"test"}, Test_Command{}},
        {{"test", "--json"}, Test_Command{json = true}},
        {{"test", "--sarif", "--pending"}, Test_Command{sarif = true, pending = true}},
        {
            {"test", "--summary-line", "--max-findings", "4"},
            Test_Command{summary_line = true, findings_max = 4},
        },
        {{"run"}, Run_Command{}},
        {{"run", "--json"}, Run_Command{output = {json = true}}},
        {{"run", "app"}, Run_Command{dir = "app"}},
        {{"run", "--", "a", "b"}, Run_Command{arg_count = 2}},
        {{"run", "--"}, Run_Command{}},
        {
            {"run", "app", "--pending", "--max-findings", "3", "--", "--json", "x"},
            Run_Command{output = {pending = true, findings_max = 3}, dir = "app", arg_count = 2},
        },
        {{"run", "--", "app", "--"}, Run_Command{arg_count = 2}},
        {{"run", "--", "--nope"}, Run_Command{arg_count = 1}},
        {{"init"}, Init_Command{}},
        {{"--help"}, Help_Command{}},
        {{"--version"}, Version_Command{}},
        {{"rules"}, Rules_Command{}},
        {{"rules", "--json"}, Rules_Command{json = true}},
        {{"explain", "transmute"}, Explain_Command{rule = .Transmute}},
        {{"explain", "odin", "--json"}, Explain_Command{rule = .Odin, json = true}},
        {
            {"explain", "--json", "import-order"},
            Explain_Command{rule = .Import_Order, json = true},
        },
        {{"__format", "app/app.odin"}, Format_Child_Command{"app/app.odin"}},
        {{"__format", "--json"}, Format_Child_Command{"--json"}},
        {{"__group", "5", "odin", "test"}, Group_Child_Command{lifeline = 5}},
    }
    for c in cases {
        got := parse_args(c.args, context.allocator)
        testing.expectf(t, got == c.want, "%v: got %v, want %v", c.args, got, c.want)
    }
}

@(test)
parse_args_reports_usage :: proc(t: ^testing.T) {
    cases := []struct {
        args:    []string,
        message: string,
    } {
        {{}, "no command; run 'odx --help'"},
        {{"frob"}, "unknown command 'frob'; run 'odx --help'"},
        {{"--json"}, "unknown command '--json'; run 'odx --help'"},
        {{"check", "--nope"}, "unknown flag '--nope' for 'check'; run 'odx --help'"},
        {{"check", "src"}, "unexpected argument 'src' for 'check'; run 'odx --help'"},
        {{"init", "--json"}, "unknown flag '--json' for 'init'; run 'odx --help'"},
        {{"__format"}, "unknown command '__format'; run 'odx --help'"},
        {{"__group"}, "unknown command '__group'; run 'odx --help'"},
        {{"__group", "5"}, "unknown command '__group'; run 'odx --help'"},
        {{"__group", "odin", "test"}, "unknown command '__group'; run 'odx --help'"},
        {{"__format", "a.odin", "b.odin"}, "unknown command '__format'; run 'odx --help'"},
        {{"help"}, "unknown command 'help'; run 'odx --help'"},
        {{"-h"}, "unknown command '-h'; run 'odx --help'"},
        {{"version"}, "unknown command 'version'; run 'odx --help'"},
        {{"-V"}, "unknown command '-V'; run 'odx --help'"},
        {{"check", "--help"}, "unknown flag '--help' for 'check'; run 'odx --help'"},
        {{"init", "--version"}, "unknown flag '--version' for 'init'; run 'odx --help'"},
        {{"--help", "check"}, "unexpected argument 'check' for '--help'; run 'odx --help'"},
        {{"--version", "--json"}, "unknown flag '--json' for '--version'; run 'odx --help'"},
        {{"rules", "odin"}, "unexpected argument 'odin' for 'rules'; run 'odx --help'"},
        {{"rules", "--pending"}, "unknown flag '--pending' for 'rules'; run 'odx --help'"},
        {{"explain"}, "'explain' needs a rule; run 'odx --help'"},
        {{"explain", "--json"}, "'explain' needs a rule; run 'odx --help'"},
        {{"explain", "frob"}, "unknown rule 'frob' for 'explain'; run 'odx --help'"},
        {{"explain", "all"}, "unknown rule 'all' for 'explain'; run 'odx --help'"},
        {{"explain", "Odin"}, "unknown rule 'Odin' for 'explain'; run 'odx --help'"},
        {
            {"explain", "odin", "format"},
            "unexpected argument 'format' for 'explain'; run 'odx --help'",
        },
        {{"explain", "--nope", "odin"}, "unknown flag '--nope' for 'explain'; run 'odx --help'"},
        {{"explain", "odin", "--nope"}, "unknown flag '--nope' for 'explain'; run 'odx --help'"},
        {
            {"check", "--max-findings"},
            "'--max-findings' for 'check' needs a number; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "two"},
            "'--max-findings' for 'check' needs a positive number, not 'two'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "0"},
            "'--max-findings' for 'check' needs a positive number, not '0'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "-3"},
            "'--max-findings' for 'check' needs a positive number, not '-3'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "+3"},
            "'--max-findings' for 'check' needs a positive number, not '+3'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "9223372036854775808"},
            "'--max-findings' for 'check' needs a positive number, not " +
            "'9223372036854775808'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "1_000"},
            "'--max-findings' for 'check' needs a positive number, not '1_000'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "99999999999999999999"},
            "'--max-findings' for 'check' needs a positive number, not '99999999999999999999'; " +
            "run 'odx --help'",
        },
        {
            {"check", "--json", "--summary-line"},
            "'--summary-line' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "2", "--json"},
            "'--max-findings' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"check", "--json", "--max-findings", "2"},
            "'--max-findings' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "2", "--max-findings", "3"},
            "'--max-findings' given twice for 'check'; run 'odx --help'",
        },
    }
    for c in cases {
        got := parse_args(c.args, context.allocator)
        err, is_err := got.(Error)
        testing.expectf(
            t,
            is_err && err.code == .Usage,
            "%v: got %v, want a usage error",
            c.args,
            got,
        )
        testing.expect_value(t, err.message, c.message)
        delete(err.message, context.allocator)
    }
}

@(test)
parse_args_reports_test_usage :: proc(t: ^testing.T) {
    cases := []struct {
        args:    []string,
        message: string,
    } {
        {{"test", "--nope"}, "unknown flag '--nope' for 'test'; run 'odx --help'"},
        {{"test", "src"}, "unexpected argument 'src' for 'test'; run 'odx --help'"},
        {
            {"test", "--json", "--summary-line"},
            "'--summary-line' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"test", "--json", "--max-findings", "2"},
            "'--max-findings' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"test", "--sarif", "--json"},
            "'--sarif' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"test", "--sarif", "--max-findings", "2"},
            "'--max-findings' can't be combined with '--sarif'; run 'odx --help'",
        },
        {
            {"test", "--sarif", "--summary-line"},
            "'--summary-line' can't be combined with '--sarif'; run 'odx --help'",
        },
        {
            {"test", "--max-findings"},
            "'--max-findings' for 'test' needs a number; run 'odx --help'",
        },
    }
    for c in cases {
        got := parse_args(c.args, context.allocator)
        err, is_err := got.(Error)
        testing.expectf(
            t,
            is_err && err.code == .Usage,
            "%v: got %v, want a usage error",
            c.args,
            got,
        )
        testing.expect_value(t, err.message, c.message)
        delete(err.message, context.allocator)
    }
}

@(test)
parse_args_reports_sarif_conflicts :: proc(t: ^testing.T) {
    cases := []struct {
        args:    []string,
        message: string,
    } {
        {
            {"check", "--sarif", "--json"},
            "'--sarif' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"check", "--json", "--sarif"},
            "'--sarif' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"check", "--sarif", "--max-findings", "2"},
            "'--max-findings' can't be combined with '--sarif'; run 'odx --help'",
        },
        {
            {"check", "--max-findings", "2", "--sarif"},
            "'--max-findings' can't be combined with '--sarif'; run 'odx --help'",
        },
        {
            {"check", "--sarif", "--summary-line"},
            "'--summary-line' can't be combined with '--sarif'; run 'odx --help'",
        },
    }
    for c in cases {
        got := parse_args(c.args, context.allocator)
        err, is_err := got.(Error)
        testing.expectf(
            t,
            is_err && err.code == .Usage,
            "%v: got %v, want a usage error",
            c.args,
            got,
        )
        testing.expect_value(t, err.message, c.message)
        delete(err.message, context.allocator)
    }
}

@(test)
parse_args_reports_run_usage :: proc(t: ^testing.T) {
    cases := []struct {
        args:    []string,
        message: string,
    } {
        {{"run", "--nope"}, "unknown flag '--nope' for 'run'; run 'odx --help'"},
        {{"run", "app", "lib"}, "unexpected argument 'lib' for 'run'; run 'odx --help'"},
        {{"run", "--nope", "--", "a"}, "unknown flag '--nope' for 'run'; run 'odx --help'"},
        {
            {"run", "--json", "--sarif"},
            "'--sarif' can't be combined with '--json'; run 'odx --help'",
        },
        {
            {"run", "--max-findings", "--", "a"},
            "'--max-findings' for 'run' needs a number; run 'odx --help'",
        },
        {
            {"run", "--summary-line", "--sarif", "--", "a"},
            "'--summary-line' can't be combined with '--sarif'; run 'odx --help'",
        },
    }
    for c in cases {
        got := parse_args(c.args, context.allocator)
        err, is_err := got.(Error)
        testing.expectf(
            t,
            is_err && err.code == .Usage,
            "%v: got %v, want a usage error",
            c.args,
            got,
        )
        testing.expect_value(t, err.message, c.message)
        delete(err.message, context.allocator)
    }
}
