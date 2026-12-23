package odx

import "core:slice"
import "core:testing"

@(private = "file")
keys_of :: proc(source: string) -> []string {
    file, parse_error := parse_source(source, context.temp_allocator)
    assert(parse_error == nil)
    findings := make([dynamic]Finding, context.temp_allocator)
    layout := Layout {
        gaps               = make([dynamic]Alignment_Gap, context.allocator),
        foreign_decl_lines = make([dynamic]Line_Run, context.allocator),
    }
    walk_file(file, "a.odin", &findings, &layout)
    sort_and_dedupe_findings(&findings)
    assign_finding_keys(findings[:], context.allocator)
    keys := make([]string, len(findings), context.allocator)
    for f, i in findings {
        keys[i] = f.key
    }
    slice.sort(keys)
    return keys
}

@(test)
keys_do_not_change_when_lines_are_added_above_or_decls_are_reordered :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    BASE ::
        "package a\n\nfirst :: proc() {\n    x := transmute(i64)1.0\n}\n\n" +
        "second :: proc() {\n    y := transmute(i64)2.0\n}\n"
    MOVED ::
        "package a\n\n// a comment\n\n\n\nsecond :: proc() {\n    y := transmute(i64)2.0\n}\n\n" +
        "first :: proc() {\n    x := transmute(i64)1.0\n}\n"

    base := keys_of(BASE)
    moved := keys_of(MOVED)

    testing.expect_value(t, len(base), 2)
    testing.expect_value(t, len(moved), 2)
    for key, i in base {
        testing.expect_value(t, moved[i], key)
    }
}

@(test)
keys_of_syntax_rules_ignore_order_blank_lines_comments_and_local_names :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    Variance :: struct {
        rule:    string,
        base:    string,
        variant: string,
    }
    cases := [?]Variance {
        {
            "loop-bound",
            "package a\n\nfirst :: proc() {\n    n := 0\n    for {\n        n += 1\n    }\n}\n\n" +
            "second :: proc() {\n    m := 0\n    for {\n        m += 1\n    }\n}\n",
            "package a\n\n// a comment\n\n" +
            "\nsecond :: proc() {\n    k := 0\n    for {\n        k += 1\n    }\n}\n\n" +
            "first :: proc() {\n    j := 0\n    for {\n        j += 1\n    }\n}\n",
        },
        {
            "condition-complexity",
            "package a\n\n" +
            "first :: proc(a, b, c, d, e: bool) -> bool {\n" +
            "    return a && b && c && d && e\n}\n\n" +
            "second :: proc(a, b, c, d, e: bool) -> bool {\n" +
            "    return a || b || c || d || e\n}\n",
            "package a\n\n// a comment\n\n" +
            "\nsecond :: proc(v, w, x, y, z: bool) -> bool {\n" +
            "    return v || w || x || y || z\n}\n\n" +
            "first :: proc(p, q, r, s, u: bool) -> bool {\n" +
            "    return p && q && r && s && u\n}\n",
        },
        {
            "assert-split",
            "package a\n\nfirst :: proc(a, b: bool) {\n    assert(a && b)\n}\n\n" +
            "second :: proc(a, b: bool) {\n    assert(a && b)\n}\n",
            "package a\n\n// a comment\n\n" +
            "\nsecond :: proc(x, y: bool) {\n    assert(x && y)\n}\n\n" +
            "first :: proc(p, q: bool) {\n    assert(p && q)\n}\n",
        },
        {
            "assert-density",
            "package a\n\nfirst :: proc(a: []i64) {\n    x := a[0] + a[1] + a[2] + 1\n" +
            "    _ = x\n}\n\n" +
            "second :: proc(a: []i64) {\n    y := a[0] + a[1] + a[2] + 1\n    _ = y\n}\n",
            "package a\n\n// a comment\n\n" +
            "\nsecond :: proc(a: []i64) {\n    k := a[0] + a[1] + a[2] + 1\n    _ = k\n}\n\n" +
            "first :: proc(a: []i64) {\n    j := a[0] + a[1] + a[2] + 1\n    _ = j\n}\n",
        },
        {
            "time-in-test",
            "package a\n\nimport \"core:time\"\n\n" +
            "@(test)\nfirst :: proc(t: ^i64) {\n    a := time.now()\n    _ = a\n}\n\n" +
            "@(test)\nsecond :: proc(t: ^i64) {\n    b := time.now()\n    _ = b\n}\n",
            "package a\n\n// a comment\n\nimport \"core:time\"\n\n" +
            "\n@(test)\nsecond :: proc(t: ^i64) {\n    c := time.now()\n    _ = c\n}\n\n" +
            "@(test)\nfirst :: proc(t: ^i64) {\n    d := time.now()\n    _ = d\n}\n",
        },
    }

    for c in cases {
        base := keys_of(c.base)
        variant := keys_of(c.variant)

        testing.expectf(t, len(base) == 2, "%s: base has %d keys, want 2", c.rule, len(base))
        testing.expectf(
            t,
            len(variant) == 2,
            "%s: variant has %d keys, want 2",
            c.rule,
            len(variant),
        )
        if len(base) == 2 && len(variant) == 2 {
            for key, i in base {
                testing.expectf(
                    t,
                    variant[i] == key,
                    "%s: key %q became %q",
                    c.rule,
                    key,
                    variant[i],
                )
            }
        }
    }
}

@(test)
keys_name_the_enclosing_decl_and_count_repeats_from_zero :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    SOURCE ::
        "package a\n\nouter :: proc() {\n    a := transmute(i64)1.0\n" +
        "    inner := proc() {\n        b := transmute(i64)2.0\n    }\n    _ = inner\n}\n"

    keys := keys_of(SOURCE)

    testing.expect_value(t, len(keys), 2)
    if len(keys) == 2 {
        testing.expect_value(t, keys[0], "transmute:a.odin:outer:0")
        testing.expect_value(t, keys[1], "transmute:a.odin:outer:1")
    }
}

@(test)
fallback_keys_hash_the_message_without_digits_or_extra_space :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    findings := []Finding {
        {path = "a.odin", line = 3, rule = .Odin, message = "Error: bad  thing at 12:5"},
        {path = "a.odin", line = 90, rule = .Odin, message = "Error: bad thing at 7:100"},
        {path = "a.odin", line = 5, rule = .Odin, message = "Error: other"},
        {path = "a.odin", line = 6, rule = .Format, message = "Error: other"},
    }

    assign_finding_keys(findings, context.allocator)

    testing.expect(t, findings[0].key != findings[2].key)
    testing.expect(t, findings[2].key != findings[3].key)
    prefix := findings[0].key[:len("odin:a.odin:#") + 16]
    testing.expect_value(t, findings[1].key[:len(prefix)], prefix)
    testing.expect_value(t, findings[0].key[len(prefix):], ":0")
    testing.expect_value(t, findings[1].key[len(prefix):], ":1")
}

@(test)
a_finding_at_file_scope_has_an_empty_decl_path :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    keys := keys_of("package a\n\n/* c */\n")

    testing.expect_value(t, len(keys), 1)
    if len(keys) == 1 {
        testing.expect_value(t, keys[0], "block-comment:a.odin::0")
    }
}
