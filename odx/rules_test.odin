package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(test)
add_rule_finding_mutes_and_holds_back_by_the_rule_table :: proc(t: ^testing.T) {
    cases := []struct {
        rule:      Rule,
        status:    Package_Status,
        muted:     bool,
        added:     bool,
        held_back: bool,
    } {
        {.Line_Length, .Strict, false, true, false},
        {.Line_Length, .Pending, false, true, true},
        {.Line_Length, .Pending, true, false, false},
        {.Ignore_Invalid, .Pending, true, true, true},
        {.Ignore_Unused, .Pending, false, true, true},
        {.Ignore_Unused, .Strict, true, false, false},
        {.Import_Escape, .Pending, true, true, false},
        {.Path_Case, .Pending, false, true, false},
        {.Parse_Unsupported, .Pending, false, true, false},
        {.Odin, .Pending, true, true, false},
        {.Odin, .Pending, false, true, false},
        {.Odin, .Strict, false, true, false},
        {.Pending_Stale, .Strict, false, true, false},
        {.Format, .Strict, false, true, false},
        {.Format, .Pending, false, true, true},
        {.Format, .Strict, true, false, false},
        {.Name_Case, .Pending, false, true, true},
        {.Name_Case, .Strict, true, false, false},
        {.Package_Name, .Strict, false, true, false},
        {.Package_Name, .Strict, true, false, false},
        {.File_Name, .Pending, false, true, true},
        {.Import_Alias, .Strict, true, false, false},
        {.Import_Order, .Pending, false, true, true},
    }
    for c in cases {
        result: Result
        pkg := Package {
            dir    = "lib",
            status = c.status,
            muted  = c.muted,
        }
        add_rule_finding(&result, &pkg, Finding{path = "a.odin", line = 1, col = 1, rule = c.rule})
        added := len(result.findings) == 1
        held_back := added && result.findings[0].held_back
        owned := added && result.findings[0].owner_dir == pkg.dir
        delete(result.findings)
        testing.expectf(
            t,
            added == c.added && held_back == c.held_back && owned == c.added,
            "%v on %v (muted %v): added %v held back %v, want %v %v",
            c.rule,
            c.status,
            c.muted,
            added,
            held_back,
            c.added,
            c.held_back,
        )
    }
}

@(test)
add_rule_finding_adds_an_unowned_finding_as_shown :: proc(t: ^testing.T) {
    result: Result
    defer delete(result.findings)
    add_rule_finding(&result, nil, Finding{path = "/elsewhere/a.odin", rule = .Odin})
    testing.expect_value(t, len(result.findings), 1)
    if len(result.findings) == 1 {
        testing.expect_value(t, result.findings[0].held_back, false)
        testing.expect_value(t, result.findings[0].owner_dir, "")
    }
}

@(test)
add_rule_finding_keeps_a_held_back_finding_held_back_in_a_strict_package :: proc(t: ^testing.T) {
    result: Result
    defer delete(result.findings)
    pkg := Package {
        dir    = "lib",
        status = .Strict,
    }
    finding := Finding {
        path      = "lib/a.odin",
        rule      = .Odin,
        held_back = true,
    }
    add_rule_finding(&result, &pkg, finding)
    testing.expect_value(t, len(result.findings), 1)
    if len(result.findings) == 1 {
        testing.expect_value(t, result.findings[0].held_back, true)
        testing.expect_value(t, result.findings[0].owner_dir, "lib")
    }
}

Rule_Flags :: struct {
    id:              string,
    ignore:          Ignore_Mode,
    runs_when_muted: bool,
    held_back:       bool,
    needs_parse:     bool,
}
RULE_FLAGS_WANT := [Rule]Rule_Flags {
    .Odin = {
        id = "odin",
        ignore = .Never,
        runs_when_muted = true,
        held_back = false,
        needs_parse = false,
    },
    .Parse_Unsupported = {
        id = "parse-unsupported",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = false,
        needs_parse = false,
    },
    .Import_Escape = {
        id = "import-escape",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = false,
        needs_parse = true,
    },
    .Path_Case = {
        id = "path-case",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = false,
        needs_parse = true,
    },
    .Line_Length = {
        id = "line-length",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Ignore_Invalid = {
        id = "ignore-invalid",
        ignore = .Never,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
    },
    .Ignore_Unused = {
        id = "ignore-unused",
        ignore = .Never,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Pending_Stale = {
        id = "pending-stale",
        ignore = .Never,
        runs_when_muted = true,
        held_back = false,
        needs_parse = false,
    },
    .Block_Comment = {
        id = "block-comment",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .One_Line_Block = {
        id = "one-line-block",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Auto_Cast = {
        id = "auto-cast",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Fallthrough = {
        id = "fallthrough",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Bounds_Check_Directive = {
        id = "bounds-check-directive",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Vet_Disabled = {
        id = "vet-disabled",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Feature_Relaxed = {
        id = "feature-relaxed",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Transmute = {
        id = "transmute",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Format = {
        id = "format",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Proc_Length = {
        id = "proc-length",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Nesting_Depth = {
        id = "nesting-depth",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Name_Case = {
        id = "name-case",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Package_Name = {
        id = "package-name",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .File_Name = {
        id = "file-name",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Import_Alias = {
        id = "import-alias",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Import_Order = {
        id = "import-order",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Assert_Split = {
        id = "assert-split",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Time_In_Test = {
        id = "time-in-test",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Long_File = {
        id = "long-file",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Wide_Directory = {
        id = "wide-directory",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
    },
    .Pass_Through_Proc = {
        id = "pass-through-proc",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Memory_Leak = {
        id = "memory-leak",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
    },
    .Bad_Free = {
        id = "bad-free",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
    },
    .Test_Failed = {
        id = "test-failed",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
    },
    .Test_Timeout = {
        id = "test-timeout",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
    },
    .Address_Sanitizer = {
        id = "address-sanitizer",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
    },
    .Struct_Size_Assert = {
        id = "struct-size-assert",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Condition_Complexity = {
        id = "condition-complexity",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .No_Recursion = {
        id = "no-recursion",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Loop_Bound = {
        id = "loop-bound",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Unchecked_Error = {
        id = "unchecked-error",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Assert_Pure = {
        id = "assert-pure",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Assert_On_Error = {
        id = "assert-on-error",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Assert_Density = {
        id = "assert-density",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Implicit_Allocator = {
        id = "implicit-allocator",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Resource_Defer = {
        id = "resource-defer",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Shallow_Module = {
        id = "shallow-module",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Field_Leak = {
        id = "field-leak",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Tangle = {
        id = "tangle",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Raw_Int_Width = {
        id = "raw-int-width",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .No_Using = {
        id = "no-using",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Unchecked_Allocator_Error = {
        id = "unchecked-allocator-error",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Static_Limits = {
        id = "static-limits",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Name_Qualifier_Order = {
        id = "name-qualifier-order",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Name_Abbreviation = {
        id = "name-abbreviation",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Assert_Alias = {
        id = "assert-alias",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Unused_Proc = {
        id = "unused-proc",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Temp_Escape = {
        id = "temp-escape",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
    .Partial_Switch = {
        id = "partial-switch",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
    },
}

@(test)
rules_table_matches_the_contract_flag_by_flag :: proc(t: ^testing.T) {
    for got, rule in RULES {
        w := RULE_FLAGS_WANT[rule]
        testing.expectf(t, got.id == w.id, "%v: id %q, want %q", rule, got.id, w.id)
        testing.expectf(
            t,
            got.ignore == w.ignore,
            "%s: ignore %v, want %v",
            w.id,
            got.ignore,
            w.ignore,
        )
        testing.expectf(
            t,
            got.runs_when_muted == w.runs_when_muted,
            "%s: runs when muted %v, want %v",
            w.id,
            got.runs_when_muted,
            w.runs_when_muted,
        )
        testing.expectf(
            t,
            got.held_back == w.held_back,
            "%s: held back %v, want %v",
            w.id,
            got.held_back,
            w.held_back,
        )
        testing.expectf(
            t,
            got.needs_parse == w.needs_parse,
            "%s: needs parse %v, want %v",
            w.id,
            got.needs_parse,
            w.needs_parse,
        )
    }
}

@(test)
add_rule_finding_counts_what_a_muted_package_hides :: proc(t: ^testing.T) {
    cases := []struct {
        rule:        Rule,
        muted:       bool,
        line:        u32,
        muted_count: u32,
    } {
        {.Transmute, true, 9, 1},
        {.Format, true, 9, 1},
        {.Ignore_Unused, true, 9, 1},
        {.Transmute, false, 9, 0},
        {.Odin, true, 9, 0},
        {.Ignore_Invalid, true, 9, 0},
        // Line 3 is under an ignore for `transmute` alone.
        {.Transmute, true, 3, 0},
        {.Proc_Length, true, 3, 1},
    }
    for c in cases {
        result: Result
        defer delete(result.findings)
        covers := [1]Line_Run{{3, 3}}
        ignores := [1]Ignore{{line = 2, col = 1, rules = {.Transmute}, covers = covers[:]}}
        files := [1]Source_File{{path = "lib/a.odin"}}
        pkg := Package {
            dir   = "lib",
            muted = c.muted,
            files = slice.into_dynamic(files[:]),
        }
        _, _ = append(&pkg.files, files[0])
        pkg.files[0].ignores = slice.into_dynamic(ignores[:])
        _, _ = append(&pkg.files[0].ignores, ignores[0])
        add_rule_finding(
            &result,
            &pkg,
            Finding{path = "lib/a.odin", line = c.line, col = 1, rule = c.rule},
        )
        testing.expectf(
            t,
            pkg.muted_count == c.muted_count,
            "%v at line %d (muted %v): muted_count %d, want %d",
            c.rule,
            c.line,
            c.muted,
            pkg.muted_count,
            c.muted_count,
        )
        covered := c.muted && c.rule == .Transmute && c.line == 3
        testing.expectf(
            t,
            pkg.files[0].ignores[0].used == covered,
            "%v at line %d (muted %v): the ignore is used %v",
            c.rule,
            c.line,
            c.muted,
            pkg.files[0].ignores[0].used,
        )
    }
}

@(test)
add_rule_finding_consumes_a_finding_that_an_ignore_covers :: proc(t: ^testing.T) {
    cases := []struct {
        rule:      Rule,
        status:    Package_Status,
        muted:     bool,
        held_back: bool,
        line:      u32,
        consumed:  bool,
        ignored:   u32,
    } {
        {.Transmute, .Strict, false, false, 3, true, 1},
        {.Transmute, .Strict, false, false, 9, false, 0},
        {.Transmute, .Pending, false, false, 3, true, 0},
        {.Proc_Length, .Pending, false, false, 3, false, 0},
        {.Transmute, .Strict, false, true, 3, true, 0},
        {.Transmute, .Strict, true, false, 3, true, 0},
        {.Transmute, .Pending, true, false, 3, true, 0},
        {.Ignore_Unused, .Strict, false, false, 3, false, 0},
    }
    for c in cases {
        result: Result
        defer delete(result.findings)
        covers := [1]Line_Run{{3, 3}}
        ignores := [1]Ignore {
            {line = 2, col = 1, rules = {.Transmute, .Ignore_Unused}, covers = covers[:]},
        }
        files := [1]Source_File{{path = "lib/a.odin"}}
        pkg := Package {
            dir    = "lib",
            status = c.status,
            muted  = c.muted,
            files  = slice.into_dynamic(files[:]),
        }
        _, _ = append(&pkg.files, files[0])
        pkg.files[0].ignores = slice.into_dynamic(ignores[:])
        _, _ = append(&pkg.files[0].ignores, ignores[0])
        finding := Finding {
            path      = "lib/a.odin",
            line      = c.line,
            col       = 1,
            rule      = c.rule,
            held_back = c.held_back,
        }
        add_rule_finding(&result, &pkg, finding)
        testing.expectf(
            t,
            (len(result.findings) == 0) == c.consumed &&
            ignores[0].used == (c.consumed && c.rule == .Transmute) &&
            result.ignored == c.ignored &&
            pkg.muted_count == 0,
            "%v at line %d (%v, muted %v, held back %v): findings %d used %v ignored %d muted %d",
            c.rule,
            c.line,
            c.status,
            c.muted,
            c.held_back,
            len(result.findings),
            ignores[0].used,
            result.ignored,
            pkg.muted_count,
        )
    }
}

@(test)
add_rule_finding_consumes_a_finding_under_an_ignore_for_every_rule_that_allows_one :: proc(
    t: ^testing.T,
) {
    for info, rule in RULES {
        if info.ignore != .With_Reason {
            continue
        }
        for status in Package_Status {
            result: Result
            defer delete(result.findings)
            covers := [1]Line_Run{{3, 3}}
            ignores := [1]Ignore{{line = 2, col = 1, rules = {rule}, covers = covers[:]}}
            files := [1]Source_File{{path = "lib/a.odin"}}
            pkg := Package {
                dir    = "lib",
                status = status,
                files  = slice.into_dynamic(files[:]),
            }
            _, _ = append(&pkg.files, files[0])
            pkg.files[0].ignores = slice.into_dynamic(ignores[:])
            _, _ = append(&pkg.files[0].ignores, ignores[0])
            add_rule_finding(
                &result,
                &pkg,
                Finding{path = "lib/a.odin", line = 3, col = 1, rule = rule},
            )
            testing.expectf(
                t,
                len(result.findings) == 0 &&
                pkg.files[0].ignores[0].used &&
                result.ignored == (0 if status == .Pending && info.held_back else 1),
                "%s on %v: findings %d used %v ignored %d",
                info.id,
                status,
                len(result.findings),
                pkg.files[0].ignores[0].used,
                result.ignored,
            )
        }
    }
}

@(test)
note_muted_notes_each_package_with_a_dropped_finding_in_package_order :: proc(t: ^testing.T) {
    packages := []Package {
        {dir = ".", muted = true, muted_count = 1},
        {dir = "a", muted = true},
        {dir = "b", muted = true, muted_count = 2, status = .Pending},
        {dir = "c"},
    }
    context.allocator = context.temp_allocator
    result: Result
    note_muted(packages, &result)
    want := []Note {
        {text = "odx: .: compile errors hide this package's other findings"},
        {"odx: b: compile errors hide this package's other findings", true},
    }
    testing.expectf(t, slice.equal(result.notes[:], want), "got %v", result.notes)
}

@(test)
note_test_tagged_counts_each_package_s_test_tagged_files_in_package_order :: proc(t: ^testing.T) {
    files :: proc(tagged: ..bool) -> [dynamic]Source_File {
        list := make([dynamic]Source_File, context.temp_allocator)
        for is_test in tagged {
            _, _ = append(&list, Source_File{is_test = is_test, targets = ALL_TARGETS})
        }
        return list
    }
    packages := []Package {
        {dir = ".", files = files(false, true)},
        {dir = "a", files = files(false, false)},
        {dir = "b", files = files(true, true, false, true), status = .Pending},
        {dir = "c", files = files(true), compile = Skipped{}},
        {dir = "d", files = files()},
    }
    context.allocator = context.temp_allocator
    result: Result
    note_test_tagged(packages, &result)
    want := []Note {
        {text = "odx: .: the compiler doesn't check 1 files tagged #+test"},
        {"odx: b: the compiler doesn't check 3 files tagged #+test", true},
        {text = "odx: c: the compiler doesn't check 1 files tagged #+test"},
    }
    testing.expectf(t, slice.equal(result.notes[:], want), "got %v", result.notes)
}

@(test)
every_rule_says_in_one_sentence_why_it_exists_and_how_to_fix_a_finding :: proc(t: ^testing.T) {
    // These two report ignores, so only they may name one without being ignorable.
    about_ignores := bit_set[Rule]{.Ignore_Invalid, .Ignore_Unused}
    for info, rule in RULES {
        for sentence in ([]string{info.why, info.fix}) {
            testing.expectf(t, sentence != "", "%s: a why or a fix is empty", info.id)
            testing.expectf(
                t,
                strings.has_suffix(sentence, ".") && !strings.contains(sentence, ". "),
                "%s: %q isn't one sentence ending with a period",
                info.id,
                sentence,
            )
            if info.ignore == .Never && rule not_in about_ignores {
                testing.expectf(
                    t,
                    !strings.contains(sentence, "ignore"),
                    "%s can't be ignored, but %q names an ignore",
                    info.id,
                    sentence,
                )
            }
        }
    }
}
