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
                "MSGS2 :: 1\nRead_Bufs :: struct {}",
                {
                    "constant 'MSGS2' abbreviates with 'MSGS'",
                    "type 'Read_Bufs' abbreviates with 'Bufs'",
                },
            },
            {"two banned words", "src_buf: int", {"variable 'src_buf' abbreviates with 'src'"}},
            {
                "kinds",
                "import str \"core:strings\"\n" +
                "foreign import obj \"system:c\"\n" +
                "f :: proc(ptr: int) -> (ret: int) {\n" +
                "    cur: for val in 0 ..< 1 {}\n    switch num in ptr {}\n" +
                "}\nS :: struct {\n    cb: int,\n}\nE :: enum {\n    Dst,\n}",
                {
                    "import alias 'str' abbreviates with 'str'",
                    "foreign import name 'obj' abbreviates with 'obj'",
                    "parameter 'ptr' abbreviates with 'ptr'",
                    "result 'ret' abbreviates with 'ret'",
                    "label 'cur' abbreviates with 'cur'",
                    "loop variable 'val' abbreviates with 'val'",
                    "type-switch variable 'num' abbreviates with 'num'",
                    "field 'cb' abbreviates with 'cb'",
                    "enum member 'Dst' abbreviates with 'Dst'",
                },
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
                "foreign lib {\n    str_len :: proc(str: cstring) -> int ---\n" +
                "    errno_val: int\n}",
                {},
            },
            {
                "test proc name",
                "@(test)\nbuf_is_empty :: proc(t: ^testing.T) {\n    tmp := 1\n}",
                {"variable 'tmp' abbreviates with 'tmp'"},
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
