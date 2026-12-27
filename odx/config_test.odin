package odx

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

PIN :: "dev-2026-12-nightly:709b1cf"

@(test)
parse_config_rejects_json_that_is_not_strict :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    cases := []struct {
        text, message: string,
    } {
        {`{"version": 1,}`, "odx.json:1:14: not strict JSON: trailing comma"},
        {`{"vendored": ["a",]}`, "odx.json:1:18: not strict JSON: trailing comma"},
        {"{\"version\": 1}\x00junk", "odx.json:1:15: not strict JSON: unexpected NUL byte"},
        {"{\"version\": 1}\v", "odx.json:1:15: not strict JSON: unexpected character"},
        {"{\"version\": 1} // c", "odx.json:1:16: not strict JSON: unexpected character"},
        {`{'version': 1}`, "odx.json:1:2: not strict JSON: unexpected character"},
        {`{"version": 01}`, "odx.json:1:13: not strict JSON: invalid number"},
        {
            `{"version": 1} {}`,
            "odx.json:1:16: not strict JSON: unexpected text after the JSON value",
        },
        {`{"odin": "a\x"}`, "odx.json:1:10: not strict JSON: invalid string"},
        {"{\"odin\": \"a\tb\"}", "odx.json:1:10: not strict JSON: invalid string"},
        {
            `{"version": 1, "version": 1}`,
            "odx.json:1:16: not strict JSON: duplicate key 'version'",
        },
        {`{"version": 1`, "odx.json:1:14: not strict JSON: unexpected end of file"},
        {"", "odx.json:1:1: not strict JSON: unexpected end of file"},
        {`{version: 1}`, "odx.json:1:2: not strict JSON: expected a quoted key"},
        {`{"version" 1}`, "odx.json:1:12: not strict JSON: expected ':'"},
        {`{"version": 1 "odin": ""}`, "odx.json:1:15: not strict JSON: expected ',' or '}'"},
        {
            "{\n  \"é\": 1,\n  \"version\": NaN}",
            "odx.json:3:14: not strict JSON: expected a value",
        },
    }
    for c in cases {
        _, errors := parse_config(c.text, ".", allocator)
        testing.expectf(
            t,
            len(errors) == 1,
            "%q: got %d errors, want 1: %v",
            c.text,
            len(errors),
            errors,
        )
        if len(errors) == 1 {
            testing.expect_value(t, errors[0].code, Error_Code.Config_Invalid)
            testing.expectf(
                t,
                errors[0].message == c.message,
                "%q: got %q, want %q",
                c.text,
                errors[0].message,
                c.message,
            )
        }
    }
}

@(test)
parse_config_keeps_pending_keys_in_order_with_positions :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    text := fmt.tprintf(
        "{{\n  \"version\": %d,\n  \"odin\": \"%s\",\n" +
        "  \"pending\": {{\"zeta\": \"r1\",\n\t\"é/b\": \"r2\", \"a\": \"r3\"}}\n}}\n",
        RULE_SET,
        PIN,
    )
    config, errors := parse_config(text, ".", allocator)
    testing.expectf(t, len(errors) == 0, "unexpected errors: %v", errors)
    want := []Pending_Entry {
        {dir = "zeta", reason = "r1", line = 4, col = 15},
        {dir = "é/b", reason = "r2", line = 5, col = 2},
        {dir = "a", reason = "r3", line = 5, col = 15},
    }
    testing.expect_value(t, len(config.pending), len(want))
    for w, i in want {
        if i < len(config.pending) {
            testing.expect_value(t, config.pending[i], w)
        }
    }
    testing.expect_value(t, config.rule_set, RULE_SET)
    testing.expect_value(t, config.odin, PIN)
}

@(test)
parse_config_takes_only_the_rule_set_this_release_runs :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    cases := []struct {
        version: u32,
        message: string,
    } {
        {RULE_SET, ""},
        {
            RULE_SET + 1,
            fmt.tprintf(
                "'version' %d is newer than rule set %d, the newest this release supports",
                RULE_SET + 1,
                RULE_SET,
            ),
        },
        {0, "'version' 0 is not a rule set"},
    }
    for c in cases {
        text := fmt.tprintf(`{{"version": %d, "odin": "%s"}}`, c.version, PIN)
        config, errors := parse_config(text, ".", allocator)
        if c.message == "" {
            testing.expectf(t, len(errors) == 0, "version %d: errors %v", c.version, errors)
            testing.expect_value(t, config.rule_set, c.version)
            continue
        }
        testing.expectf(t, len(errors) == 1, "version %d: errors %v", c.version, errors)
        if len(errors) == 1 {
            testing.expect_value(t, errors[0].code, Error_Code.Config_Invalid)
            testing.expect_value(t, errors[0].message, c.message)
        }
    }
}

@(test)
parse_config_reports_every_schema_problem_in_source_order :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    text := `{"odin": 7, "bogus": [], "version": 0, "pending": {"lib": "  "}, "vendored": ["lib/"]}`
    _, errors := parse_config(text, ".", allocator)
    want := []string {
        "'odin' must be a string",
        "unknown key 'bogus'",
        "'version' 0 is not a rule set",
        "'pending' entry 'lib' has an empty reason",
        "'lib/' is listed under both 'vendored' and 'pending'",
    }
    testing.expect_value(t, len(errors), len(want))
    for w, i in want {
        if i < len(errors) {
            testing.expect_value(t, errors[i].message, w)
        }
    }
}

@(test)
parse_config_rejects_only_the_test_defines_that_can_hide_a_failure :: proc(t: ^testing.T) {
    Case :: struct {
        define:   string,
        rejected: bool,
    }
    cases := []Case {
        {"ODIN_TEST_TRACK_MEMORY=false", true},
        {"ODIN_TEST_TRACK_MEMORY=true", false},
        {"ODIN_TEST_NAMES=p.nothing", true},
        {`ODIN_TEST_NAMES=\"\"`, true},
        {"ODIN_TEST_INLINE=true", true},
        {"ODIN_TEST_INLINE=false", false},
        {"ODIN_TEST_LOG_LEVEL=fatal", true},
        {"ODIN_TEST_LOG_LEVEL=error", false},
        {"ODIN_TEST_THREADS=1", false},
        {"ODIN_TEST_RANDOM_SEED=7", false},
        {"ODIN_TEST_FANCY=false", false},
        {"TEST_NAMES=p.nothing", false},
    }
    for c in cases {
        text := fmt.tprintf(
            `{{"version": %d, "odin": "%s", "defines": ["%s"]}}`,
            RULE_SET,
            PIN,
            c.define,
        )
        config, errors := parse_config(text, ".", context.temp_allocator)
        testing.expectf(t, len(errors) == (1 if c.rejected else 0), "%s: %v", c.define, errors)
        testing.expectf(t, len(config.defines) == (0 if c.rejected else 1), "%s", c.define)
    }

    text := fmt.tprintf(
        `{{"version": %d, "odin": "%s", "defines": ["ODIN_TEST_NAMES=a"]}}`,
        RULE_SET,
        PIN,
    )
    _, errors := parse_config(text, ".", context.temp_allocator)
    testing.expect_value(t, len(errors), 1)
    if len(errors) == 1 {
        testing.expect_value(t, errors[0].code, Error_Code.Config_Invalid)
        testing.expect_value(
            t,
            errors[0].message,
            "define 'ODIN_TEST_NAMES=a' can hide a failing test or a leak",
        )
    }
}

@(test)
parse_config_rejects_a_collection_symlinked_outside_the_repo :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    temporary_dir, temporary_error := os.make_directory_temp("", "odx-config-*", allocator)
    testing.expect_value(t, temporary_error, nil)
    defer _ = os.remove_all(temporary_dir)
    root := fmt.aprintf("%s/repo", temporary_dir, allocator = allocator)
    testing.expect_value(
        t,
        os.make_directory_all(fmt.aprintf("%s/inside", root, allocator = allocator)),
        nil,
    )
    testing.expect_value(
        t,
        os.make_directory(fmt.aprintf("%s/outside", temporary_dir, allocator = allocator)),
        nil,
    )
    testing.expect_value(
        t,
        os.symlink("../outside", fmt.aprintf("%s/out", root, allocator = allocator)),
        nil,
    )
    testing.expect_value(
        t,
        os.symlink("inside", fmt.aprintf("%s/in", root, allocator = allocator)),
        nil,
    )

    text := fmt.aprintf(
        `{{"version": %d, "odin": "%s", "collections": ["a=out", "b=in", "c=%s/inside"]}}`,
        RULE_SET,
        PIN,
        root,
        allocator = allocator,
    )
    config, errors := parse_config(text, root, allocator)
    testing.expect_value(t, len(errors), 1)
    if len(errors) == 1 {
        testing.expect_value(t, errors[0].message, "collection 'a' path 'out' is outside the repo")
    }
    real_root, _ := os.get_absolute_path(root, allocator)
    want := fmt.aprintf("%s/inside", real_root, allocator = allocator)
    testing.expect_value(t, len(config.collections), 2)
    if len(config.collections) == 2 {
        testing.expect_value(t, config.collections[0], Collection{"b", want})
        testing.expect_value(t, config.collections[1], Collection{"c", want})
    }
}

@(test)
find_repo_prefers_the_nearest_odx_json_then_git_then_cwd :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    raw_temporary_dir, temporary_error := os.make_directory_temp("", "odx-root-*", allocator)
    testing.expect_value(t, temporary_error, nil)
    defer _ = os.remove_all(raw_temporary_dir)
    temporary_dir, _ := os.get_absolute_path(raw_temporary_dir, allocator)
    path :: proc(temporary_dir, rel: string, allocator := context.allocator) -> string {
        return fmt.aprintf("%s/%s", temporary_dir, rel, allocator = allocator)
    }
    for dir in ([]string{"top/.git", "top/a/b/.git", "top/a/b/c", "plain/x", "bare/y"}) {
        testing.expect_value(t, os.make_directory_all(path(temporary_dir, dir, allocator)), nil)
    }
    testing.expect_value(
        t,
        os.write_entire_file(path(temporary_dir, "top/a/odx.json", allocator), "{}"),
        nil,
    )
    testing.expect_value(t, os.make_directory(path(temporary_dir, "plain/.git", allocator)), nil)

    cases := []struct {
        cwd, root:  string,
        has_config: bool,
    } {
        {"top/a/b/c", "top/a", true},
        {"top/a", "top/a", true},
        {"top", "top", false},
        {"plain/x", "plain", false},
        {"bare/y", "bare/y", false},
    }
    for c in cases {
        repo := find_repo(path(temporary_dir, c.cwd, allocator), allocator)
        testing.expectf(
            t,
            repo.root == path(temporary_dir, c.root, allocator),
            "%s: root %s",
            c.cwd,
            repo.root,
        )
        testing.expectf(
            t,
            repo.has_config == c.has_config,
            "%s: has_config %v",
            c.cwd,
            repo.has_config,
        )
    }
}

@(test)
parse_config_reads_require_sanitizer_as_a_boolean_that_defaults_to_false :: proc(t: ^testing.T) {
    Case :: struct {
        field:   string,
        want:    bool,
        invalid: bool,
    }
    cases := []Case {
        {"", false, false},
        {`, "require_sanitizer": true`, true, false},
        {`, "require_sanitizer": false`, false, false},
        {`, "require_sanitizer": "yes"`, false, true},
    }
    for c in cases {
        text := fmt.tprintf(`{{"version": %d, "odin": "%s"%s}}`, RULE_SET, PIN, c.field)
        config, errors := parse_config(text, ".", context.temp_allocator)
        testing.expectf(t, len(errors) == (1 if c.invalid else 0), "%s: %v", c.field, errors)
        testing.expect_value(t, config.require_sanitizer, c.want)
        if c.invalid && len(errors) == 1 {
            testing.expect_value(t, errors[0].code, Error_Code.Config_Invalid)
            testing.expect_value(t, errors[0].message, "'require_sanitizer' must be true or false")
        }
    }
}

@(test)
parse_config_stops_nesting_past_the_json_depth_limit :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    prefix := `{"version": 1, "x": `
    for depth in ([]i32{1, JSON_DEPTH_LIMIT - 1}) {
        text := strings.concatenate(
            {
                prefix,
                strings.repeat("[", int(depth), context.allocator),
                strings.repeat("]", int(depth), context.allocator),
                "}",
            },
            context.allocator,
        )
        _, errors := parse_config(text, ".", context.allocator)
        for e in errors {
            testing.expectf(
                t,
                !strings.contains(e.message, "nested too deeply"),
                "depth %d: %q",
                depth,
                e.message,
            )
        }
    }
    over := JSON_DEPTH_LIMIT
    text := strings.concatenate(
        {
            prefix,
            strings.repeat("[", over, context.allocator),
            strings.repeat("]", over, context.allocator),
            "}",
        },
        context.allocator,
    )
    _, errors := parse_config(text, ".", context.allocator)
    want := fmt.aprintf(
        "odx.json:1:%d: not strict JSON: nested too deeply",
        len(prefix) + JSON_DEPTH_LIMIT,
        allocator = context.allocator,
    )
    testing.expectf(
        t,
        len(errors) == 1 && errors[0].message == want,
        "got %v, want %q",
        errors,
        want,
    )
    objects := strings.concatenate(
        {
            strings.repeat(`{"a":`, over, context.allocator),
            "1",
            strings.repeat("}", over, context.allocator),
        },
        context.allocator,
    )
    _, object_errors := parse_config(objects, ".", context.allocator)
    testing.expectf(
        t,
        len(object_errors) == 1 && strings.contains(object_errors[0].message, "nested too deeply"),
        "objects: got %v",
        object_errors,
    )
}
