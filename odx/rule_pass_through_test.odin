package odx

import "core:strings"
import "core:testing"

@(private = "file")
file_of_source :: proc(path, source: string) -> Source_File {
    tree, parse_error := parse_source(source, context.allocator)
    assert(parse_error == nil)
    return Source_File {
        path = path,
        parsed = true,
        findings = make([dynamic]Finding, context.allocator),
        ir = lower_file(tree, context.allocator),
    }
}

@(private = "file")
package_of_sources :: proc(dir: string, sources: []string) -> Package {
    pkg := Package {
        dir   = dir,
        files = make([dynamic]Source_File, context.allocator),
    }
    for source, i in sources {
        path := strings.concatenate(
            {dir, "/", string([]u8{u8('a' + i)}), ".odin"},
            context.allocator,
        )
        _, _ = append(&pkg.files, file_of_source(path, source))
    }
    return pkg
}

@(private = "file")
pass_through_findings :: proc(packages: []Package) -> [dynamic]Finding {
    found := make([dynamic]Finding, context.allocator)
    check_pass_through_procs(packages, context.allocator)
    for p in packages {
        for f in p.files {
            for finding in f.findings {
                _, _ = append(&found, finding)
            }
        }
    }
    return found
}

@(private = "file")
findings_of :: proc(decls: string) -> [dynamic]Finding {
    source := strings.concatenate({"package a\n\n", decls, "\n"}, context.allocator)
    return pass_through_findings({package_of_sources("a", {source})})
}

@(test)
pass_through_proc_reports_a_proc_that_only_forwards_its_parameters :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    F :: "f :: proc(a: int) { g(a) }"
    cases := []struct {
        name:      string,
        decls:     string,
        line:      u32,
        col:       u32,
        forwarder: string,
        callee:    string,
    } {
        {"a call", "f :: proc(a: int, b: int) {\n    g(a, b)\n}", 3, 1, "f", "g"},
        {"a return of a call", "f :: proc(a: int) -> int {\n    return g(a)\n}", 3, 1, "f", "g"},
        {"a package-qualified callee", "h :: proc(x: ^T) { pkg.free(x) }", 3, 1, "h", "pkg.free"},
        {"a private proc", "@(private)\n" + F, 4, 1, "f", "g"},
        {"a file-private proc", "@(private = \"file\")\n" + F, 4, 1, "f", "g"},
        {"a body on one line with do", "f :: proc(a: int) do g(a)", 3, 1, "f", "g"},
        {"a grouped parameter", "f :: proc(a, b: int) { g(a, b) }", 3, 1, "f", "g"},
        {"the second name of a declaration", "é, f :: proc() {}, " + F[5:], 3, 4, "f", "g"},
        {
            "a return of several values",
            "f :: proc(a: int) -> (int, bool) { return g(a) }",
            3,
            1,
            "f",
            "g",
        },
        {
            "a conversion to a type that is not builtin",
            "convert :: proc(x: int) -> Foo { return Foo(x) }",
            3,
            1,
            "convert",
            "Foo",
        },
    }
    for c in cases {
        got := findings_of(c.decls)
        if !testing.expectf(t, len(got) == 1, "%s: got %v", c.name, got) {
            continue
        }
        message := strings.concatenate(
            {"`", c.forwarder, "` only forwards its parameters to `", c.callee, "`"},
            context.temp_allocator,
        )
        testing.expectf(t, got[0].rule == .Pass_Through_Proc, "%s: rule %v", c.name, got[0].rule)
        testing.expectf(t, got[0].path == "a/a.odin", "%s: path %q", c.name, got[0].path)
        testing.expectf(
            t,
            u32(got[0].line) == c.line && u32(got[0].col) == c.col,
            "%s: at %d:%d",
            c.name,
            got[0].line,
            got[0].col,
        )
        testing.expectf(t, got[0].message == message, "%s: message %q", c.name, got[0].message)
    }
}

@(test)
pass_through_proc_skips_anything_that_is_not_a_plain_forward :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:  string,
        decls: string,
    } {
        {"reordered arguments", "f :: proc(a, b: int) { g(b, a) }"},
        {"a literal argument", "f :: proc(a: int) { g(a, 1) }"},
        {"an extra argument", "f :: proc(a: int) { g(a, b) }"},
        {"a missing argument", "f :: proc(a, b: int) { g(a) }"},
        {"a repeated argument", "f :: proc(a, b: int) { g(a, a) }"},
        {"an expression argument", "f :: proc(a: int) { g(a + 1) }"},
        {"a parenthesized argument", "f :: proc(a: int) { g((a)) }"},
        {"a named argument", "f :: proc(a: int) { g(x = a) }"},
        {"a spread argument", "f :: proc(a: []int) { g(..a) }"},
        {"an inlined call", "f :: proc(a: int) { #force_inline g(a) }"},
        {"no parameters", "f :: proc() { g() }"},
        {"a callee that is a parameter", "f :: proc(a: int) { a(a) }"},
        {"a callee read through a parameter", "f :: proc(x: ^T) { x.destroy(x) }"},
        {"two statements", "f :: proc(a: int) {\n    g(a)\n    h(a)\n}"},
        {"a statement before the call", "f :: proc(a: int) {\n    x := 1\n    g(a)\n}"},
        {"an assignment", "f :: proc(a: int) { x := g(a) }"},
        {"a body that does more", "f :: proc(a: int) -> int { return g(a) + 1 }"},
        {"a return of two values", "f :: proc(a: int) -> (int, int) { return a, g(a) }"},
        {"an empty body", "f :: proc(a: int) {}"},
        {"a call in a nested proc", "f :: proc(a: int) {\n    p := proc() { g(a) }\n}"},
        {"a proc variable", "f := proc(a: int) { g(a) }"},
        {"a declaration with no body", "foreign lib {\n    f :: proc(a: int) ---\n}"},
        {"a test", "@(test)\nf :: proc(a: int) { g(a) }"},
        {"an exported proc", "@(export)\nf :: proc(a: int) { g(a) }"},
        {"a proc with a link name", "@(link_name = \"x\")\nf :: proc(a: int) { g(a) }"},
        {
            "an attribute beside private",
            "@(private)\n@(deprecated = \"x\")\nf :: proc(a: int) { g(a) }",
        },
        {"require_results", "@(require_results)\nf :: proc(a: int) -> int { return g(a) }"},
        {"force_inline", "f :: #force_inline proc(a: int) { g(a) }"},
        {"force_no_inline", "f :: #force_no_inline proc(a: int) { g(a) }"},
        {"a c convention", "f :: proc \"c\" (a: int) { g(a) }"},
        {"a contextless convention", "f :: proc \"contextless\" (a: int) { g(a) }"},
        {"a polymorphic type", "f :: proc(a: $T) { g(a) }"},
        {"a polymorphic constant", "f :: proc($N: int, a: [N]int) { g(N, a) }"},
        {"a default value", "f :: proc(a: int = 1) { g(a) }"},
        {"an inferred default value", "f :: proc(a := 1) { g(a) }"},
        {"a variadic", "f :: proc(a: ..int) { g(a) }"},
        {"a by_ptr parameter", "f :: proc(#by_ptr a: int) { g(a) }"},
        {"a using parameter", "f :: proc(using a: Foo) { g(a) }"},
        {"a named result", "f :: proc(a: int) -> (r: int) { return g(a) }"},
        {"a struct", "S :: struct {\n    f: proc(a: int),\n}"},
        {"a conversion to u32", "to_u32 :: proc(x: int) -> u32 { return u32(x) }"},
        {"a conversion to int", "to_int :: proc(x: u32) -> int { return int(x) }"},
        {"a conversion to f64", "to_f64 :: proc(x: int) -> f64 { return f64(x) }"},
        {
            "a conversion to a sized endian type",
            "to_le :: proc(x: int) -> u32le { return u32le(x) }",
        },
        {"a conversion to string", "to_string :: proc(x: cstring) -> string { return string(x) }"},
    }
    for c in cases {
        got := findings_of(c.decls)
        testing.expectf(t, len(got) == 0, "%s: got %v", c.name, got)
    }
}

@(test)
pass_through_proc_skips_a_member_of_a_proc_group_in_any_file_of_the_package :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    HEAD :: "package a\n\n"
    F :: "f :: proc(a: int) { g(a) }\n"
    G2 :: "g2 :: proc(a: int) { g(a) }\n"
    cases := []struct {
        name:    string,
        sources: []string,
        want:    []string,
    } {
        {"in the same file", {HEAD + F + G2 + "G :: proc{f}\n"}, {"a/a.odin:g2"}},
        {"in a later file", {HEAD + F, HEAD + "G :: proc{f, g2}\n"}, {}},
        {"in an earlier file", {HEAD + "G :: proc{f}\n", HEAD + F + G2}, {"a/b.odin:g2"}},
        {"a distinct group", {HEAD + F + "G :: distinct proc{f}\n"}, {}},
        {"a qualified member", {HEAD + F + "G :: proc{pkg.f}\n"}, {"a/a.odin:f"}},
        {"no group", {HEAD + F + G2}, {"a/a.odin:f", "a/a.odin:g2"}},
    }
    for c in cases {
        got := pass_through_findings({package_of_sources("a", c.sources)})
        names := make([dynamic]string, context.allocator)
        for f in got {
            name := f.message[1:strings.index_byte(f.message[1:], '`') + 1]
            _, _ = append(&names, strings.concatenate({f.path, ":", name}, context.temp_allocator))
        }
        testing.expectf(t, len(names) == len(c.want), "%s: got %v, want %v", c.name, names, c.want)
        if len(names) == len(c.want) {
            for want, i in c.want {
                testing.expectf(t, names[i] == want, "%s: got %v, want %v", c.name, names, c.want)
            }
        }
    }
}

@(test)
pass_through_proc_reads_groups_per_package :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    FORWARD :: "package a\n\nf :: proc(a: int) { g(a) }\n"
    packages := []Package {
        package_of_sources("a", {FORWARD}),
        package_of_sources("b", {"package b\n\nG :: proc{f}\n"}),
    }
    got := pass_through_findings(packages)
    if testing.expect_value(t, len(got), 1) {
        testing.expect_value(t, got[0].path, "a/a.odin")
    }
}

@(test)
pass_through_proc_skips_a_file_odx_could_not_read_whole_and_still_reads_its_groups :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    source := "package a\n\nf :: proc(a: int) { g(a) }\n"
    unparsed := package_of_sources("a", {source})
    unparsed.files[0].parsed = false
    degraded := package_of_sources("a", {source})
    degraded.files[0].ir.degraded = true
    grouped := package_of_sources("a", {source, "package a\n\nG :: proc{f}\n"})
    grouped.files[1].ir.degraded = true
    for pkg, i in ([]Package{unparsed, degraded, grouped}) {
        got := pass_through_findings({pkg})
        testing.expectf(t, len(got) == 0, "case %d: got %v", i, got)
    }
}

@(test)
pass_through_proc_reports_each_branch_of_a_file_level_when_once :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := findings_of(
        "when A {\n    f :: proc(a: int) { g(a) }\n} else {\n    f :: proc(a: int) { h(a) }\n}",
    )
    if !testing.expect_value(t, len(got), 2) {
        return
    }
    testing.expect_value(t, got[0].line, 4)
    testing.expect_value(t, got[1].line, 6)
}
