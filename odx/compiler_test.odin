package odx

import "core:slice"
import "core:testing"

@(test)
check_compiler_reports_a_mismatch_before_support :: proc(t: ^testing.T) {
    allocator := context.temp_allocator

    cases := []struct {
        running: string,
        pin:     Maybe(string),
        want:    []Error_Code,
    } {
        {PIN, PIN, {}},
        {PIN, nil, {}},
        {"dev-2020-01:x", nil, {.Compiler_Unsupported}},
        {"dev-2020-01:x", "dev-2020-01:x", {.Compiler_Unsupported}},
        {"dev-2020-01:x", PIN, {.Compiler_Mismatch}},
        {PIN, "dev-2020-01:x", {.Compiler_Mismatch}},
    }
    for c in cases {
        errors := make([dynamic]Error, allocator)
        check_compiler(&errors, c.running, c.pin, allocator)
        got := make([dynamic]Error_Code, allocator)
        for e in errors {
            _, _ = append(&got, e.code)
        }
        testing.expectf(t, slice.equal(got[:], c.want), "%v: got %v, want %v", c, got, c.want)
    }
}

@(test)
parse_odin_version_reads_the_text_after_whatever_name_the_compiler_ran_as :: proc(t: ^testing.T) {
    cases := []struct {
        stdout: string,
        want:   string,
    } {
        {"odin version dev-2026-12:abc\n", "dev-2026-12:abc"},
        {"/opt/odin/libexec/odin version dev-2026-12:abc\n", "dev-2026-12:abc"},
        {"/a b/odin version x/odin version dev-2026-12:abc\n", "dev-2026-12:abc"},
        {"", ""},
        {"this is not odin\n", ""},
        {"odin version \n", ""},
        {" version dev-2026-12:abc\n", ""},
        {"a shim's banner\nodin version dev-2026-12:abc\n", ""},
    }
    for c in cases {
        got, ok := parse_odin_version(c.stdout)
        testing.expectf(
            t,
            got == c.want && ok == (c.want != ""),
            "%q: got %q, %v",
            c.stdout,
            got,
            ok,
        )
    }
}
