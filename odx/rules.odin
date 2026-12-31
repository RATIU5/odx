package odx

import "core:fmt"

RELEASE :: "0.8.0-rc.1"

// The one rule set this release runs, with or without `odx.json`.
RULE_SET :: 1

Rule :: enum u8 {
    Odin,
    Parse_Unsupported,
    Import_Escape,
    Path_Case,
    Line_Length,
    Ignore_Invalid,
    Ignore_Unused,
    Pending_Stale,
    Block_Comment,
    One_Line_Block,
    Auto_Cast,
    Fallthrough,
    Bounds_Check_Directive,
    Vet_Disabled,
    Feature_Relaxed,
    Transmute,
    Format,
    Proc_Length,
    Nesting_Depth,
    Name_Case,
    Package_Name,
    File_Name,
    Import_Alias,
    Import_Order,
    Assert_Split,
    Time_In_Test,
    Long_File,
    Wide_Directory,
    Pass_Through_Proc,
    Memory_Leak,
    Bad_Free,
    Test_Failed,
    Test_Timeout,
    Address_Sanitizer,
    Struct_Size_Assert,
    Condition_Complexity,
    No_Recursion,
    Loop_Bound,
    Unchecked_Error,
    Assert_Pure,
    Assert_On_Error,
    Assert_Density,
    Implicit_Allocator,
    Resource_Defer,
    Shallow_Module,
    Field_Leak,
    Tangle,
    Raw_Int_Width,
    No_Using,
    Unchecked_Allocator_Error,
    Static_Limits,
    Name_Qualifier_Order,
    Name_Abbreviation,
    Assert_Alias,
    Unused_Proc,
    Temp_Escape,
    Partial_Switch,
}

Ignore_Mode :: enum u8 {
    Never,
    With_Reason,
}

Rule_Info :: struct {
    id:              string,
    ignore:          Ignore_Mode,
    runs_when_muted: bool,
    // False for `odin`, whose warnings `finish_compile` holds back itself.
    held_back:       bool,
    needs_parse:     bool,
    // TODO_UPDATE_COMMENT: --json findings now carry fix
    // What the rule protects, and what to change in the code. Findings carry neither (principle 6).
    why:             string,
    fix:             string,
}

// IDs are permanent and never reused.
@(rodata)
RULES := [Rule]Rule_Info {
    .Odin = {
        id = "odin",
        ignore = .Never,
        runs_when_muted = true,
        held_back = false,
        needs_parse = false,
        why = "Every package must compile under odx's strict flags, since odx's rules need valid " +
        "Odin.",
        fix = "Fix the compiler error or warning that the message quotes.",
    },
    .Parse_Unsupported = {
        id = "parse-unsupported",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = false,
        needs_parse = false,
        why = "A file odx can't read or parse gets none of the rules that need its syntax tree.",
        fix = "Make it a regular .odin file with a package clause that core:odin/parser can parse.",
    },
    .Import_Escape = {
        id = "import-escape",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = false,
        needs_parse = true,
        why = "A result must depend only on the repo and the Odin root, not on code outside them.",
        fix = "Bring the code into the repo, or import it from the Odin root's base, core or " +
        "vendor.",
    },
    .Path_Case = {
        id = "path-case",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = false,
        needs_parse = true,
        why = "A miscased path works on a case-insensitive disk and breaks on a case-sensitive " +
        "one.",
        fix = "Spell the path in the exact case of the entries on disk.",
    },
    .Line_Length = {
        id = "line-length",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "Lines stay within 100 columns, with a tab counted as 4, so code reads without " +
        "wrapping.",
        fix = "Break the line to fit 100 columns; an ignore with a reason is the exception.",
    },
    .Ignore_Invalid = {
        id = "ignore-invalid",
        ignore = .Never,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
        why = "An ignore odx can't apply looks like an exception while it suppresses nothing.",
        fix = "Write // odx:ignore <rules> <reason> above the code, naming only ignorable rules.",
    },
    .Ignore_Unused = {
        id = "ignore-unused",
        ignore = .Never,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "An ignore that suppresses nothing is a stale exception that could hide a later " +
        "finding.",
        fix = "Delete the ignore, or move it directly above the code that has the finding.",
    },
    .Pending_Stale = {
        id = "pending-stale",
        ignore = .Never,
        runs_when_muted = true,
        held_back = false,
        needs_parse = false,
        why = "Pending is debt to fix, so an entry with nothing left to fix leaves the list.",
        fix = "Remove the entry from pending in odx.json, or correct it to name a package odx " +
        "checks.",
    },
    .Block_Comment = {
        id = "block-comment",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Line comments are the one comment form, so every comment reads the same way.",
        fix = "Rewrite the comment as // line comments; an ignore with a reason is the exception.",
    },
    .One_Line_Block = {
        id = "one-line-block",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A short body has two forms only: do on one line, or braces on lines of their own.",
        fix = "Write the body with do on one line, or put each brace on its own line; an ignore " +
        "with a reason is the exception.",
    },
    .Auto_Cast = {
        id = "auto-cast",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "auto_cast hides the target type, so a reader can't see what the conversion does.",
        fix = "Name the type, as cast(T)x or T(x); an ignore with a reason is the exception.",
    },
    .Fallthrough = {
        id = "fallthrough",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Each switch case stands alone, so no case's code runs on into the next one.",
        fix = "Share code via one case list or a procedure; an ignore with a reason is the " +
        "exception.",
    },
    .Bounds_Check_Directive = {
        id = "bounds-check-directive",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Bounds and type assertion checks follow the build's flags, not a directive that " +
        "changes them for one block.",
        fix = "Remove the directive; only a bounds check directive can be ignored, with a reason.",
    },
    .Vet_Disabled = {
        id = "vet-disabled",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "Every file gets the compiler's vet checks, analyses and divide-by-zero trap, so " +
        "a #+vet, #+analysis or #+feature tag can't turn one off for a file.",
        fix = "Remove the items that turn checks off, and fix what the compiler then reports.",
    },
    .Feature_Relaxed = {
        id = "feature-relaxed",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "A #+feature tag turns off a compiler error that protects the file, such as " +
        "using-stmt.",
        fix = "Remove the tag and fix what it hid.",
    },
    .Transmute = {
        id = "transmute",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "transmute reinterprets bits with no check that they make sense as the new type.",
        fix = "Use a cast, a conversion, or `simd.from_array`; " +
        "an ignore with a reason is the exception.",
    },
    .Format = {
        id = "format",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "All code has the formatter's layout, so a diff shows only real changes.",
        fix = "Run odinfmt with the odinfmt.json that odx init writes, and keep its output.",
    },
    .Proc_Length = {
        id = "proc-length",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A procedure body of over 70 counted lines is too long to read as one unit.",
        fix = "Split the procedure into smaller ones; an ignore with a reason is the exception.",
    },
    .Nesting_Depth = {
        id = "nesting-depth",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Blocks nested more than 6 deep are hard to follow.",
        fix = "Return early or extract a procedure; an ignore with a reason is the exception.",
    },
    .Name_Case = {
        id = "name-case",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Each kind of name has one case, so a name shows if it is a type, procedure or " +
        "constant.",
        fix = "Rename it in the case the message names, using @(link_name) for a foreign symbol.",
    },
    .Package_Name = {
        id = "package-name",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "A package is named for its directory, in snake_case, so an import path shows its " +
        "name.",
        fix = "Rename the package or its directory to one snake_case name, or name the package " +
        "main.",
    },
    .File_Name = {
        id = "file-name",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "File names are snake_case like package names, so every path in the repo has one " +
        "form.",
        fix = "Rename the file in snake_case, such as my_file.odin.",
    },
    .Import_Alias = {
        id = "import-alias",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "An alias equal to the import's own name is noise that looks like a rename.",
        fix = "Remove the alias.",
    },
    .Import_Order = {
        id = "import-order",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Imports keep one order, so a reader finds each one where the order puts it.",
        fix = "Order imports base and core, vendor, collections, relative, a blank line between " +
        "groups; an ignore with a reason is the exception.",
    },
    .Assert_Split = {
        id = "assert-split",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "An assert with && hides which condition failed, so each condition gets its own " +
        "assert.",
        fix = "Write one assert per condition; an ignore with a reason is the exception.",
    },
    .Time_In_Test = {
        id = "time-in-test",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A test that waits on or reads the real clock is slow or flaky, and sleeping is a " +
        "common cure for flakiness that hides the race.",
        fix = "Inject a clock parameter or wait on a sync primitive; an ignore with a reason is " +
        "the exception.",
    },
    .Long_File = {
        id = "long-file",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "A file of over 2000 lines is too long to hold in mind and mixes concerns that " +
        "belong in separate files.",
        fix = "Split the file by concern; an ignore with a reason is the exception.",
    },
    .Wide_Directory = {
        id = "wide-directory",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = false,
        why = "A directory of over 40 files and directories, or over 100 with its test files, is " +
        "hard to scan, and its package likely does more than one job.",
        fix = "Move files into subpackages; an ignore with a reason is the exception.",
    },
    .Pass_Through_Proc = {
        id = "pass-through-proc",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A proc that only forwards its parameters to another call adds a name and a hop " +
        "without adding behavior.",
        fix = "Call the target directly, or give the proc work to do; an ignore with a reason is " +
        "the exception.",
    },
    .Memory_Leak = {
        id = "memory-leak",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
        why = "A test that allocates through context.allocator and never frees it leaks, and " +
        "every caller of that code leaks the same way.",
        fix = "Free the allocation in the test or in the code it calls, or give the test an " +
        "arena that it deletes.",
    },
    .Bad_Free = {
        id = "bad-free",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
        why = "Freeing a pointer twice, or one the allocator never gave out, corrupts the heap.",
        fix = "Free each allocation once, with the allocator that made it.",
    },
    .Test_Failed = {
        id = "test-failed",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
        why = "A failing test shows code that doesn't do what its test says it does.",
        fix = "Fix the code or the test, and rerun the package with the seed odx prints to " +
        "reproduce a failure that depends on it.",
    },
    .Test_Timeout = {
        id = "test-timeout",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
        why = "The test runner has no time limit, so one test that never returns hangs the " +
        "whole run.",
        fix = "Find the test that doesn't return, or give it testing.set_fail_timeout.",
    },
    .Address_Sanitizer = {
        id = "address-sanitizer",
        ignore = .With_Reason,
        runs_when_muted = true,
        held_back = true,
        needs_parse = false,
        why = "AddressSanitizer found memory used after it was freed or past its end, and it " +
        "ends the whole test run at the first one.",
        fix = "Fix the access at the reported line, and rerun to see the next finding.",
    },
    .Struct_Size_Assert = {
        id = "struct-size-assert",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A packed struct's layout is a contract with disk, wire or hardware and changes " +
        "silently when a field changes.",
        fix = "Add `#assert(size_of(NAME) == N)` in the package.",
    },
    .Condition_Complexity = {
        id = "condition-complexity",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A condition that joins many operands is hard to read and to test.",
        fix = "Name the parts or split the condition; an ignore with a reason is the exception.",
    },
    .No_Recursion = {
        id = "no-recursion",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Recursion has no static bound on stack use or run time.",
        fix = "Use a loop with an explicit stack; an ignore with a reason is the exception.",
    },
    .Loop_Bound = {
        id = "loop-bound",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A loop with no visible bound can run forever, so its exit must be argued.",
        fix = "Give the loop a bound (a range, a counter limit or a condition on a bounded " +
        "value); an ignore with a reason saying why it ends is the exception.",
    },
    .Unchecked_Error = {
        id = "unchecked-error",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Odin compiles a dropped error or `bool` result, so a failure is silently lost.",
        fix = "Bind the error and handle it, return it with or_return, or discard it visibly " +
        "with _ =.",
    },
    .Assert_Pure = {
        id = "assert-pure",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Asserts can be compiled out, so a call in one that changes state makes the " +
        "program behave differently with asserts off.",
        fix = "Make the call before the assert and assert on its result; an ignore with a " +
        "reason is the exception.",
    },
    .Assert_On_Error = {
        id = "assert-on-error",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "An assert can be compiled out, so it must not guard a failure that can happen " +
        "in production.",
        fix = "Use ensure, or handle the error; an ignore with a reason is the exception.",
    },
    .Assert_Density = {
        id = "assert-density",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Operations that index, calculate or dereference are where a wrong assumption " +
        "turns into a wrong answer, so each proc doing many of them states what it assumes.",
        fix = "Add an `assert` for an invariant of your own code, or an `ensure` for something " +
        "that must hold in every build; an ignore with a reason is the exception.",
    },
    .Implicit_Allocator = {
        id = "implicit-allocator",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A call that leaves out its allocator argument quietly uses context.allocator, so " +
        "the code never says where its memory comes from.",
        fix = "Pass the allocator explicitly, as allocator = a or in its position; an ignore " +
        "with a reason is the exception.",
    },
    .Resource_Defer = {
        id = "resource-defer",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A local that owns an allocation and never frees it leaks on every path out of " +
        "the proc.",
        fix = "Free it with a defer next to the allocation, return it, or store it where its " +
        "owner frees it; an ignore with a reason is the exception.",
    },
    .Shallow_Module = {
        id = "shallow-module",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A package that shows as much as it hides gives its callers about as much to " +
        "learn as it saves them.",
        fix = "Show fewer procs by joining the steps callers make into one; an ignore with a " +
        "reason is the exception.",
    },
    .Field_Leak = {
        id = "field-leak",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A field that other code writes can't keep the rules that the type's own procs " +
        "keep.",
        fix = "Add a proc on the type that makes the change; an ignore with a reason is the " +
        "exception.",
    },
    .Unused_Proc = {
        id = "unused-proc",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A proc that nothing but tests calls, or that no package calls, is code to read " +
        "and keep working for no caller.",
        fix = "Delete it, or call it from the code that needs it; an ignore with a reason is " +
        "the exception.",
    },
    .Temp_Escape = {
        id = "temp-escape",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Memory from the temp allocator is freed at the next `free_all`, so a long-lived " +
        "field that keeps it later reads freed memory.",
        fix = "Clone the value into an allocator that lives as long as the field; an ignore " +
        "with a reason is the exception.",
    },
    .Partial_Switch = {
        id = "partial-switch",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "`#partial` on a switch over your own enum or union silences the compiler's " +
        "missing case error, so a variant added later is dropped with no error.",
        fix = "Add a `case:` that says what happens to the rest, or list every variant and drop " +
        "`#partial`; an ignore with a reason is the exception.",
    },
    .Tangle = {
        id = "tangle",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "Declarations that know each other in a circle can't be read, tested or changed " +
        "one at a time.",
        fix = "Remove one reference so the circle breaks, such as by giving a proc another " +
        "first parameter; an ignore with a reason is the exception.",
    },
    .Raw_Int_Width = {
        id = "raw-int-width",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "The width of int, uint and uintptr changes with the target, so a value that fits " +
        "on one build can overflow on another.",
        fix = "Write a type with an explicit width, such as i64 or u32; an ignore with a reason " +
        "is the exception.",
    },
    .No_Using = {
        id = "no-using",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "using brings a value's fields into scope, so a reader can't see where a name " +
        "comes from.",
        fix = "Remove using and name the field or parameter at each use; an ignore with a reason " +
        "is the exception.",
    },
    .Unchecked_Allocator_Error = {
        id = "unchecked-allocator-error",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "#optional_allocator_error lets a call drop its error, so a failed allocation goes " +
        "unnoticed.",
        fix = "Bind the error and handle it, return it with or_return, or discard it visibly " +
        "with _ =; an ignore with a reason is the exception.",
    },
    .Static_Limits = {
        id = "static-limits",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A fixed limit that no assert mentions is an unchecked assumption, so changing it " +
        "can silently break the code that relies on it.",
        fix = "Name the constant in an `assert` or `#assert` that states what it must satisfy; " +
        "an ignore with a reason is the exception.",
    },
    .Name_Qualifier_Order = {
        id = "name-qualifier-order",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A qualifier at the end of a name keeps related names together, as latency_ms_max " +
        "and latency_ms_min.",
        fix = "Move max, min or total to the end of the name, after the unit.",
    },
    .Name_Abbreviation = {
        id = "name-abbreviation",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "A whole word reads the same to everyone, but an abbreviation has to be decoded.",
        fix = "Write the word out, such as message for msg.",
    },
    .Assert_Alias = {
        id = "assert-alias",
        ignore = .With_Reason,
        runs_when_muted = false,
        held_back = true,
        needs_parse = true,
        why = "An assert under another name is not recognised as one, so it slips past every " +
        "rule that reads asserts.",
        fix = "Call the assert by its own name; an ignore with a reason is the exception.",
    },
}

@(require_results)
rule_by_id :: proc(id: string) -> (rule: Rule, known: bool) {
    for info, r in RULES {
        if info.id == id {
            return r, true
        }
    }
    return
}

Error_Code :: enum u8 {
    Usage,
    Compiler_Mismatch,
    Compiler_Unsupported,
    Config_Invalid,
    Odin_Missing,
    Compiler_Output,
    Init_Exists,
    Init_Write,
    Dir_Unreadable,
    Format_Timeout,
    Format_Failed,
    Sanitizer_Skipped,
}

// Codes are permanent and never reused.
@(rodata)
ERROR_CODES := [Error_Code]string {
    .Usage                = "usage",
    .Compiler_Mismatch    = "compiler-mismatch",
    .Compiler_Unsupported = "compiler-unsupported",
    .Config_Invalid       = "config-invalid",
    .Odin_Missing         = "odin-missing",
    .Compiler_Output      = "compiler-output",
    .Init_Exists          = "init-exists",
    .Init_Write           = "init-write",
    .Dir_Unreadable       = "dir-unreadable",
    .Format_Timeout       = "format-timeout",
    .Format_Failed        = "format-failed",
    .Sanitizer_Skipped    = "sanitizer-skipped",
}

// Adds `finding` as `pkg`'s. A nil `pkg` leaves it unowned and adds it as given, with no mute or
// hold-back. Otherwise it is dropped when `pkg` is muted and the rule doesn't run when muted, and
// held back in a pending package per the rule's row in `RULES`. A dropped finding is counted
// unless an ignore covers it, which uses the ignore as a shown finding would. So a muted package
// must get its findings before its unused ignores are looked for. A finding that arrives held back
// stays held back. The added finding borrows its strings and `pkg`'s dir.
add_rule_finding :: proc(result: ^Result, pkg: ^Package, finding: Finding) {
    info := RULES[finding.rule]
    if pkg == nil {
        _, _ = append(&result.findings, finding)
        return
    }
    if pkg.muted && !info.runs_when_muted {
        if ignore := ignore_covering(pkg, finding); ignore != nil {
            ignore.used = true
        } else {
            count_muted(pkg)
        }
        return
    }
    held_back := finding.held_back || (pkg.status == .Pending && info.held_back)
    if ignore := ignore_covering(pkg, finding); ignore != nil {
        ignore.used = true
        if !held_back {
            result.ignored += 1
        }
        return
    }
    finding := finding
    finding.owner_dir = pkg.dir
    finding.held_back = held_back
    _, _ = append(&result.findings, finding)
}

// Notes the packages whose compile errors hid a finding, in the order of `packages`. A pending
// package's dropped findings are all held back, because every rule that a mute drops is. Allocates
// the lines with `context.allocator`.
note_muted :: proc(packages: []Package, result: ^Result) {
    for p in packages {
        if p.muted_count > 0 {
            _, _ = append(
                &result.notes,
                Note {
                    fmt.aprintf(MUTED_LINE, p.dir, allocator = context.allocator),
                    p.status == .Pending,
                },
            )
        }
    }
}

// Notes the packages that hold a file tagged `#+test`, in the order of `packages`, with how many.
// It counts the files odx reads, so one that is also tagged `#+build ignore` doesn't count.
// Allocates the lines with `context.allocator`.
note_test_tagged :: proc(packages: []Package, result: ^Result) {
    for p in packages {
        files: u32
        for file in p.files {
            files += u32(file.is_test)
        }
        if files > 0 {
            line := fmt.aprintf(TEST_TAGGED_LINE, p.dir, files, allocator = context.allocator)
            _, _ = append(&result.notes, Note{line, p.status == .Pending})
        }
    }
}

// The added findings borrow their strings from `packages`.
add_file_findings :: proc(packages: []Package, result: ^Result) {
    for &pkg in packages {
        for file in pkg.files {
            for f in file.findings {
                add_rule_finding(result, &pkg, f)
            }
        }
    }
}
