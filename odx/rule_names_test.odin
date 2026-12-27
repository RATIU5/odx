package odx

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
Name_Case_Table :: struct {
    name:   string,
    source: string,
    want:   []string,
}

@(private = "file")
name_word_messages :: proc(source: string, rule: Rule) -> [dynamic]string {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    messages := make([dynamic]string, context.allocator)
    for f in findings {
        if f.rule == rule {
            _, _ = append(&messages, f.message)
        }
    }
    return messages
}

@(private = "file")
expect_name_findings :: proc(t: ^testing.T, rule: Rule, cases: []Name_Case_Table) {
    for c in cases {
        source := strings.concatenate({"package a\n\n", c.source, "\n"}, context.temp_allocator)
        got := name_word_messages(source, rule)
        testing.expectf(t, slice.equal(got[:], c.want), "%s: got %q, want %q", c.name, got, c.want)
    }
}

@(test)
name_abbreviation_reports_each_declared_name_once :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_name_findings(
        t,
        .Name_Abbreviation,
        {
            {
                "declaration only",
                "f :: proc() {\n    tmp := 1\n    tmp = tmp + 1\n}",
                {"variable 'tmp' abbreviates with 'tmp'"},
            },
            {
                "plural, digits and capitals",
                "MSGS2 :: 1\nRead_Msgs :: struct {}",
                {
                    "constant 'MSGS2' abbreviates with 'MSGS'",
                    "type 'Read_Msgs' abbreviates with 'Msgs'",
                },
            },
            {"two banned words", "tmp_val: int", {"variable 'tmp_val' abbreviates with 'tmp'"}},
            {
                "names the core library uses",
                "buf: int\nptr: int\nsrc: int\ndst: int\nstr: int\n" +
                "src_buf_ptrs: int\nDst_Str :: struct {}",
                {},
            },
            {
                "words not on the list",
                "pkg_dir_col_pos_len_arg_decl_expr_stmt: int\nbuffer_strings_s_i: int",
                {},
            },
            {
                "project coinages",
                "prj_name: int\nedtr: int\nasts: int\nPrj_Asts :: struct {}",
                {
                    "variable 'prj_name' abbreviates with 'prj'",
                    "variable 'edtr' abbreviates with 'edtr'",
                    "variable 'asts' abbreviates with 'asts'",
                    "type 'Prj_Asts' abbreviates with 'Prj'",
                },
            },
            {"whole words near the coinages", "project_editor_asset_list_ast_nodes: int", {}},
            {"blank", "f :: proc(_: int) {}", {}},
            {"parametric", "f :: proc($Val: typeid, x: [$num]int) {}", {}},
            {
                "foreign block",
                "foreign lib {\n    tmp_len :: proc(tmp: cstring) -> int ---\n" +
                "    errno_val: int\n}",
                {},
            },
            {
                "test proc name",
                "@(test)\ntmp_is_empty :: proc(t: ^testing.T) {\n    tmp := 1\n}",
                {"variable 'tmp' abbreviates with 'tmp'"},
            },
        },
    )
}

@(test)
name_abbreviation_reports_every_kind_of_declared_name :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_name_findings(
        t,
        .Name_Abbreviation,
        {
            {
                "kinds",
                "import fn \"core:strings\"\n" +
                "foreign import obj \"system:c\"\n" +
                "f :: proc(ptr: int) -> (ret: int) {\n" +
                "    cur: for val in 0 ..< 1 {}\n    switch num in ptr {}\n" +
                "}\nS :: struct {\n    cb: int,\n}\nE :: enum {\n    Dest,\n}",
                {
                    "import alias 'fn' abbreviates with 'fn'",
                    "foreign import name 'obj' abbreviates with 'obj'",
                    "result 'ret' abbreviates with 'ret'",
                    "label 'cur' abbreviates with 'cur'",
                    "loop variable 'val' abbreviates with 'val'",
                    "type-switch variable 'num' abbreviates with 'num'",
                    "field 'cb' abbreviates with 'cb'",
                    "enum member 'Dest' abbreviates with 'Dest'",
                },
            },
        },
    )
}

@(test)
name_qualifier_order_reports_a_qualifier_out_of_place :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_name_findings(
        t,
        .Name_Qualifier_Order,
        {
            {
                "max or min first",
                "max_latency_ms: int\nMIN_LINKS :: 1\nMax_Depth :: struct {}",
                {
                    "variable 'max_latency_ms' should end in 'max'",
                    "constant 'MIN_LINKS' should end in 'MIN'",
                    "type 'Max_Depth' should end in 'Max'",
                },
            },
            {
                "max or min before a unit",
                "timeout_max_ms: int\nWAIT_MIN_SECONDS2 :: 1",
                {
                    "variable 'timeout_max_ms' should end in 'max'",
                    "constant 'WAIT_MIN_SECONDS2' should end in 'MIN'",
                },
            },
            {"total first", "total_ram: int", {"variable 'total_ram' should end in 'total'"}},
            {
                "in place",
                "latency_ms_max, bytes_min, ram_total: int\n" +
                "max, total, maximum_x: int\nx_max_count, bytes_read: int",
                {},
            },
            {"parametric", "f :: proc(x: [$MAX_LEN]int) {}", {}},
            {"foreign block", "foreign lib {\n    max_align :: proc(max_size: int) ---\n}", {}},
            {"test proc name", "@(test)\nmax_is_kept :: proc(t: ^testing.T) {}", {}},
        },
    )
}

@(test)
name_case_lets_one_leading_underscore_mark_a_backend_hook :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    expect_name_findings(
        t,
        .Name_Case,
        {
            {
                "hooks keep their kind's case",
                "_init :: proc() {}\n_State :: struct {\n    _used: int,\n}\n" +
                "_LIMIT :: 4\n_value: int",
                {},
            },
            {
                "the case after the underscore still counts",
                "_Init :: proc() {}\n_state :: struct {}\n_limit :: 4",
                {
                    "procedure '_Init' isn't snake_case",
                    "type '_state' isn't Ada_Case",
                    "constant '_limit' isn't SCREAMING_CASE",
                },
            },
            {
                "only one underscore and never a bare name",
                "__init :: proc() {}\n_ :: 1",
                {"procedure '__init' isn't snake_case"},
            },
        },
    )
}

@(test)
a_package_may_be_named_for_its_directory_path_joined_by_underscores :: proc(t: ^testing.T) {
    Row :: struct {
        name: string,
        dir:  string,
        want: bool,
    }
    rows := [?]Row {
        {"json", "json", true},
        {"encoding_json", "core/encoding/json", true},
        {"core_encoding_json", "core/encoding/json", true},
        {"encoding_json", "encoding/json", true},
        {"sys_windows", "windows", false},
        {"encoding_json", "json", false},
        {"coding_json", "encoding/json", false},
        {"json_encoding", "encoding/json", false},
        {"util", "lib", false},
        {"encoding_", "encoding/json", false},
        {"", "json", false},
    }
    for r in rows {
        got := name_joins_directory_path(r.name, r.dir)
        testing.expectf(t, got == r.want, "%q in %q: got %v, want %v", r.name, r.dir, got, r.want)
    }
}

@(private = "file")
Header_Case :: struct {
    name:    string,
    header:  string,
    flagged: bool,
}

@(test)
name_case_skips_a_file_whose_leading_comment_says_generated_do_not_edit :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := [?]Header_Case {
        {"machine generated", "// Machine generated. Do not edit.\n", false},
        {"upper case", "// GENERATED -- tables. DO NOT EDIT.\n", false},
        {"after a blank line", "\n// Code generated by x. DO NOT EDIT.\n\n", false},
        {"block comment", "/* generated, do not edit */\n", false},
        {"split over two lines", "// Generated.\n// Do not edit.\n", false},
        {
            "license block first",
            "/*\nCopyright.\nAll rights reserved.\n*/\n// Code generated. DO NOT EDIT.\n",
            false,
        },
        {"build tag first", "#+build windows\n// Machine generated. Do not edit.\n", false},
        {"generated alone", "// generated by hand\n", true},
        {"hand written note", "// Generated by hand. Please do not edit lightly.\n", true},
        {"negated note", "// Not generated; do not edit the layout.\n", true},
        {"do not edit alone", "// Do not edit this one\n", true},
        {"no comment", "", true},
    }
    for c in cases {
        source := strings.concatenate(
            {c.header, "package a\n\nBad_Proc :: proc() {}\n"},
            context.temp_allocator,
        )
        got := name_word_messages(source, .Name_Case)
        testing.expectf(t, (len(got) == 1) == c.flagged, "%s: got %q", c.name, got)
    }
}

@(test)
name_case_ignores_a_generated_comment_after_the_package_clause :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := "package a\n// generated, do not edit\nBad_Proc :: proc() {}\n"
    got := name_word_messages(source, .Name_Case)
    testing.expectf(t, len(got) == 1, "got %q", got)
}
