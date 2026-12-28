package normalize

import "core:strings"
import "core:testing"

SUMMARY ::
    `"summary":{"findings":3,"ignored":0,"pending":0,"skipped":0,"rules":1,` +
    `"release":"0.7.0","odin":"dev-2026-12-nightly:709b1cf",` +
    `"targets":["darwin_arm64","linux_amd64"]}`

SHUFFLED ::
    `{"version":1,"findings":[` +
    `{"path":"b.odin","line":2,"col":1,"rule":"line-length","message":"m2"},` +
    `{"path":"a.odin","line":9,"col":1,"rule":"name-case","message":"m1"},` +
    `{"path":"a.odin","line":3,"col":5,"rule":"format","message":"say \"hi\""}],` +
    `"errors":[],` +
    SUMMARY +
    `}`

REORDERED ::
    `{"version":1,"findings":[` +
    `{"path":"a.odin","line":3,"col":5,"rule":"format","message":"say \"hi\""},` +
    `{"path":"b.odin","line":2,"col":1,"rule":"line-length","message":"m2"},` +
    `{"path":"a.odin","line":9,"col":1,"rule":"name-case","message":"m1"}],` +
    `"errors":[],` +
    SUMMARY +
    `}`

HEADER_FULL ::
    `{"odx":"0.7.0","rules":1,"odin":"dev-2026-12-nightly:709b1cf",` +
    `"targets":["darwin_arm64","linux_amd64"],"mode":"full","reported":3}` +
    "\n"

FULL_EXPECTED ::
    HEADER_FULL +
    `{"path":"a.odin","line":3,"col":5,"rule":"format","message":"say \"hi\""}` +
    "\n" +
    `{"path":"a.odin","line":9,"col":1,"rule":"name-case","message":"m1"}` +
    "\n" +
    `{"path":"b.odin","line":2,"col":1,"rule":"line-length","message":"m2"}` +
    "\n"

@(test)
findings_sort_by_path_line_column_rule_and_message :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    text, ok := normalize(SHUFFLED, .Full, context.temp_allocator)
    testing.expect(t, ok)
    testing.expect_value(t, text, FULL_EXPECTED)
}

@(test)
two_orders_of_the_same_findings_give_the_same_bytes :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    first, first_ok := normalize(SHUFFLED, .Full, context.temp_allocator)
    second, second_ok := normalize(REORDERED, .Full, context.temp_allocator)
    testing.expect(t, first_ok && second_ok)
    testing.expect_value(t, first, second)
}

@(test)
counts_mode_groups_findings_by_rule_and_directory :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    document :=
        `{"version":1,"findings":[` +
        `{"path":"pkg/x.odin","line":1,"col":1,"rule":"name-case","message":"a"},` +
        `{"path":"pkg/y.odin","line":4,"col":2,"rule":"name-case","message":"b"},` +
        `{"path":"top.odin","line":1,"col":1,"rule":"name-case","message":"c"},` +
        `{"path":"pkg/x.odin","line":8,"col":1,"rule":"line-length","message":"d"}],` +
        `"errors":[],` +
        SUMMARY +
        `}`
    want :=
        `{"odx":"0.7.0","rules":1,"odin":"dev-2026-12-nightly:709b1cf",` +
        `"targets":["darwin_arm64","linux_amd64"],"mode":"counts","reported":4}` +
        "\n" +
        `{"rule":"line-length","dir":"pkg","count":1}` +
        "\n" +
        `{"rule":"name-case","dir":".","count":1}` +
        "\n" +
        `{"rule":"name-case","dir":"pkg","count":2}` +
        "\n"
    text, ok := normalize(document, .Counts, context.temp_allocator)
    testing.expect(t, ok)
    testing.expect_value(t, text, want)
}

@(test)
a_message_with_control_characters_stays_one_line :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    document :=
        `{"version":1,"findings":[` +
        `{"path":"a.odin","line":1,"col":1,"rule":"format","message":"tab\there\nnext \\ end"}],` +
        `"errors":[],` +
        SUMMARY +
        `}`
    text, ok := normalize(document, .Full, context.temp_allocator)
    testing.expect(t, ok)
    want :=
        `{"path":"a.odin","line":1,"col":1,"rule":"format","message":"tab\there\nnext \\ end"}` +
        "\n"
    testing.expect(t, len(text) > len(want))
    testing.expect_value(t, text[len(text) - len(want):], want)
}

@(test)
an_absolute_path_is_refused :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    document :=
        `{"version":1,"findings":[` +
        `{"path":"/Users/someone/a.odin","line":1,"col":1,"rule":"format","message":"m"}],` +
        `"errors":[],` +
        SUMMARY +
        `}`
    _, ok := normalize(document, .Full, context.temp_allocator)
    testing.expect(t, !ok)
}

@(test)
a_placeholder_path_for_the_odin_root_is_kept :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    document :=
        `{"version":1,"findings":[` +
        `{"path":"$ODIN_ROOT/vendor/x.odin","line":1,"col":1,"rule":"format","message":"m"}],` +
        `"errors":[],` +
        SUMMARY +
        `}`
    _, ok := normalize(document, .Full, context.temp_allocator)
    testing.expect(t, ok)
}

@(test)
a_document_that_is_not_odx_output_is_refused :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    documents := []string{"", "not json", `{"findings":[]}`, `{"summary":{}}`, SHUFFLED + "x"}
    for document in documents {
        _, ok := normalize(document, .Full, context.temp_allocator)
        testing.expect(t, !ok)
    }
}

@(test)
compiler_errors_are_left_out_because_the_compiler_does_not_repeat_them :: proc(t: ^testing.T) {
    defer free_all(context.temp_allocator)
    document :=
        `{"version":1,"findings":[` +
        `{"path":"a.odin","line":3,"col":5,"rule":"odin","message":"x declared but not used"},` +
        `{"path":"b.odin","line":2,"col":1,"rule":"line-length","message":"m2"}],` +
        `"errors":[],` +
        SUMMARY +
        `}`
    want :=
        `{"odx":"0.7.0","rules":1,"odin":"dev-2026-12-nightly:709b1cf",` +
        `"targets":["darwin_arm64","linux_amd64"],"mode":"full","reported":1}` +
        "\n" +
        `{"path":"b.odin","line":2,"col":1,"rule":"line-length","message":"m2"}` +
        "\n"
    text, ok := normalize(document, .Full, context.temp_allocator)
    testing.expect(t, ok)
    testing.expect_value(t, text, want)
    counted, counted_ok := normalize(document, .Counts, context.temp_allocator)
    testing.expect(t, counted_ok)
    testing.expect(t, !strings.contains(counted, `"rule":"odin"`))
}
