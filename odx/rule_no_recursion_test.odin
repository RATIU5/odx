package odx

import "core:fmt"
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
        _, _ = append(
            &pkg.files,
            file_of_source(
                path,
                strings.concatenate({"package ", dir, "\n\n", source, "\n"}, context.allocator),
            ),
        )
    }
    return pkg
}

@(private = "file")
recursion_lines :: proc(packages: []Package) -> [dynamic]string {
    found := make([dynamic]Finding, context.allocator)
    for p in packages {
        graph := recursion_graph(p, context.allocator)
        add_recursion_findings(&found, p, graph, context.allocator)
    }
    return finding_lines(found[:])
}

@(private = "file")
finding_lines :: proc(findings: []Finding) -> [dynamic]string {
    lines := make([dynamic]string, context.allocator)
    for finding in findings {
        if finding.rule != .No_Recursion {
            continue
        }
        text := fmt.aprintf(
            "%s:%d:%d %s",
            finding.path,
            finding.line,
            finding.col,
            finding.message,
            allocator = context.allocator,
        )
        _, _ = append(&lines, text)
    }
    return lines
}

@(private = "file")
expect_lines :: proc(t: ^testing.T, name: string, got: [dynamic]string, want: []string) {
    if !testing.expectf(t, len(got) == len(want), "%s: got %v, want %v", name, got, want) {
        return
    }
    for line, i in want {
        testing.expectf(t, got[i] == line, "%s: got %q, want %q", name, got[i], line)
    }
}

@(private = "file")
edge_to :: proc(to: u32) -> []u32 {
    edge := make([]u32, 1, context.allocator)
    edge[0] = to
    return edge
}

@(test)
cycle_paths_names_one_cycle_through_each_proc_on_a_cycle :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:  string,
        names: []string,
        edges: [][]u32,
        want:  []string,
    } {
        {"a self loop", {"a"}, {{0}}, {"a -> a"}},
        {"a 2-cycle", {"a", "b"}, {{1}, {0}}, {"a -> b -> a", "b -> a -> b"}},
        {
            "a 3-cycle",
            {"a", "b", "c"},
            {{1}, {2}, {0}},
            {"a -> b -> c -> a", "b -> c -> a -> b", "c -> a -> b -> c"},
        },
        {"a diamond", {"a", "b", "c", "d"}, {{1, 2}, {3}, {3}, {}}, {"", "", "", ""}},
        {"no edges", {"a", "b"}, {{}, {}}, {"", ""}},
        {
            "two disjoint cycles and a tail into one",
            {"a", "b", "c", "d", "e"},
            {{1}, {0}, {3}, {2}, {0}},
            {"a -> b -> a", "b -> a -> b", "c -> d -> c", "d -> c -> d", ""},
        },
        {
            "the smallest name first, not the first index",
            {"a", "c", "b"},
            {{1, 2}, {0}, {0}},
            {"a -> b -> a", "c -> a -> c", "b -> a -> b"},
        },
        {
            "a depth first path that is not the shortest",
            {"a", "b", "c"},
            {{1, 2}, {2}, {0}},
            {"a -> b -> c -> a", "b -> c -> a -> b", "c -> a -> b -> c"},
        },
        {"repeated edges", {"a", "b"}, {{1, 1, 1}, {0, 0}}, {"a -> b -> a", "b -> a -> b"}},
        {
            "a cycle behind a proc that is not on one",
            {"a", "b", "c"},
            {{1}, {2}, {1}},
            {"", "b -> c -> b", "c -> b -> c"},
        },
    }
    for c in cases {
        got := cycle_paths(c.names, c.edges, context.allocator)
        if !testing.expectf(t, len(got) == len(c.want), "%s: got %q", c.name, got) {
            continue
        }
        for want, i in c.want {
            testing.expectf(
                t,
                got[i] == want,
                "%s: node %d got %q, want %q",
                c.name,
                i,
                got[i],
                want,
            )
        }
    }
}

@(test)
cycle_paths_caps_a_long_path_at_six_hops :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    for n in 6 ..= 8 {
        names := make([]string, n, context.temp_allocator)
        edges := make([][]u32, n, context.temp_allocator)
        for i in 0 ..< n {
            names[i] = fmt.aprintf("n%d", i, allocator = context.temp_allocator)
            edges[i] = edge_to(u32((i + 1) % n))
        }
        got := cycle_paths(names, edges, context.allocator)
        want := "n0 -> n1 -> n2 -> n3 -> n4 -> n5 -> n0"
        if n > 6 {
            want = "n0 -> n1 -> n2 -> n3 -> n4 -> n5 -> n6 -> ..."
        }
        testing.expectf(t, got[0] == want, "cycle of %d: got %q, want %q", n, got[0], want)
    }
}

@(test)
cycle_paths_survives_a_chain_ten_thousand_deep :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    N :: 10000
    names := make([]string, N, context.temp_allocator)
    edges := make([][]u32, N, context.temp_allocator)
    for i in 0 ..< N {
        names[i] = fmt.aprintf("p%05d", i, allocator = context.temp_allocator)
        edges[i] = edge_to(u32(i + 1)) if i + 1 < N else {}
    }
    got := cycle_paths(names, edges, context.allocator)
    reported := 0
    for path in got {
        reported += 1 if path != "" else 0
    }
    testing.expect_value(t, reported, 0)
    edges[N - 1] = edge_to(N - 1)
    got = cycle_paths(names, edges, context.allocator)
    reported = 0
    for path in got {
        reported += 1 if path != "" else 0
    }
    testing.expect_value(t, reported, 1)
    testing.expect_value(t, got[N - 1], "p09999 -> p09999")
}

@(test)
no_recursion_reports_a_proc_on_a_cycle :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:    string,
        sources: []string,
        want:    []string,
    } {
        {
            "a self call",
            {"f :: proc(n: int) -> int {\n    return f(n - 1)\n}"},
            {"a/a.odin:3:1 `f` is recursive: f -> f"},
        },
        {
            "a mutual call across two files",
            {"f :: proc() { g() }", "g :: proc() { f() }"},
            {
                "a/a.odin:3:1 `f` is recursive: f -> g -> f",
                "a/b.odin:3:1 `g` is recursive: g -> f -> g",
            },
        },
        {
            "a 3-cycle",
            {"a :: proc() { b() }\nb :: proc() { c() }\nc :: proc() { a() }"},
            {
                "a/a.odin:3:1 `a` is recursive: a -> b -> c -> a",
                "a/a.odin:4:1 `b` is recursive: b -> c -> a -> b",
                "a/a.odin:5:1 `c` is recursive: c -> a -> b -> c",
            },
        },
        {
            "a call from a nested proc literal",
            {"f :: proc() {\n    p := proc() { f() }\n    p()\n}"},
            {"a/a.odin:3:1 `f` is recursive: f -> f"},
        },
        {
            "a private proc and the cycle's tail",
            {"@(private)\nf :: proc() { g() }\ng :: proc() { g() }"},
            {"a/a.odin:5:1 `g` is recursive: g -> g"},
        },
        {
            "a proc that only calls into a cycle",
            {"f :: proc() { g() }\ng :: proc() { h() }\nh :: proc() { g() }"},
            {
                "a/a.odin:4:1 `g` is recursive: g -> h -> g",
                "a/a.odin:5:1 `h` is recursive: h -> g -> h",
            },
        },
        {
            "a call in a condition",
            {"f :: proc() {\n    if f() {\n        return\n    }\n}"},
            {"a/a.odin:3:1 `f` is recursive: f -> f"},
        },
    }
    for c in cases {
        got := recursion_lines({package_of_sources("a", c.sources)})
        expect_lines(t, c.name, got, c.want)
    }
}

@(test)
no_recursion_skips_what_is_not_a_call_of_a_proc_of_the_package :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:    string,
        sources: []string,
    } {
        {"a chain", {"f :: proc() { g() }\ng :: proc() { h() }\nh :: proc() {}"}},
        {
            "a diamond",
            {"f :: proc() { g(); h() }\ng :: proc() { i() }\nh :: proc() { i() }\ni :: proc() {}"},
        },
        {"a similar name", {"f :: proc() { f2() }\nf2 :: proc() { f3() }\nf3 :: proc() {}"}},
        {"a package-qualified call of the same name", {"f :: proc() { pkg.f() }"}},
        {"a method style selector of the same name", {"f :: proc(x: ^T) { x.f() }"}},
        {
            "a parameter named like the other proc",
            {"f :: proc(g: proc()) { g() }\ng :: proc() { f(nil) }"},
        },
        {"a proc typed parameter named like the proc itself", {"f :: proc(f: proc()) { f() }"}},
        {
            "a call through a group that has the proc as a member",
            {"f :: proc(x: int) { G(x) }\nG :: proc{f}"},
        },
        {
            "a group member that calls its own group",
            {"f :: proc(x: int) { G(x) }\ng :: proc(x: f32) { f(1) }\nG :: proc{f, g}"},
        },
        {"a call that is not a bare name", {"f :: proc() { (f)() }"}},
        {
            "a call of a call result",
            {"f :: proc() -> proc() { return nil }\ng :: proc() { f()() }"},
        },
        {"a mention that is not a call", {"f :: proc() { x := f }"}},
        {"a proc variable of the same name", {"f := proc() { f() }"}},
        {
            "a struct that has a proc field",
            {"S :: struct {\n    f: proc(),\n}\nf :: proc(s: S) { s.f() }"},
        },
        {
            "a proc without a body",
            {"foreign import lib \"x\"\nforeign lib {\n    f :: proc() ---\n}"},
        },
    }
    for c in cases {
        got := recursion_lines({package_of_sources("a", c.sources)})
        expect_lines(t, c.name, got, {})
    }
}

@(test)
no_recursion_reads_each_package_on_its_own :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    packages := []Package {
        package_of_sources("a", {"f :: proc() { g() }"}),
        package_of_sources("b", {"g :: proc() { f() }\nf :: proc() {}"}),
    }
    expect_lines(t, "two packages", recursion_lines(packages), {})
}

@(test)
no_recursion_skips_a_file_odx_could_not_read_whole :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    sources := []string{"f :: proc() { g() }", "g :: proc() { f() }"}
    for i in 0 ..< 2 {
        unparsed := package_of_sources("a", sources)
        unparsed.files[i].parsed = false
        degraded := package_of_sources("a", sources)
        degraded.files[i].ir.degraded = true
        expect_lines(t, "unparsed", recursion_lines({unparsed}), {})
        expect_lines(t, "degraded", recursion_lines({degraded}), {})
    }
}

@(test)
a_call_through_a_local_named_like_a_proc_is_no_recursion :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:   string,
        source: string,
        want:   []string,
    } {
        {
            "a local bound to a field",
            "close :: proc(h: ^H) {\n    close := h.close\n    close(h)\n}",
            {},
        },
        {"a local bound to an element", "f :: proc(h: ^H) {\n    f := h.all[0]\n    f(h)\n}", {}},
        {
            "a local declared without a value",
            "f :: proc(h: ^H) {\n    f: proc(h: ^H)\n    f(h)\n}",
            {},
        },
        {
            "a range variable",
            "f :: proc(h: ^H) {\n    for f in h.all {\n        f(h)\n    }\n}",
            {},
        },
        {
            "a call before the local exists",
            "f :: proc(h: ^H) {\n    f(h)\n    f := h.close\n    _ = f\n}",
            {"a/a.odin:3:1 `f` is recursive: f -> f"},
        },
        {
            "a call after the local's block ends",
            "f :: proc(h: ^H) {\n    if h != nil {\n        f := h.close\n        _ = f\n" +
            "    }\n    f(h)\n}",
            {"a/a.odin:3:1 `f` is recursive: f -> f"},
        },
    }
    for c in cases {
        pkg := package_of_sources("a", {c.source})
        expect_lines(t, c.name, recursion_lines({pkg}), c.want)
    }
}

@(test)
a_call_without_compiler_data_finds_the_proc_the_name_can_reach :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:    string,
        sources: []string,
        want:    []string,
    } {
        {
            "a file-private proc of another file is out of reach",
            {
                "@(private = \"file\")\nstep :: proc() { enter() }",
                "enter :: proc() { step() }\n\n@(private = \"file\")\nstep :: proc() {}",
            },
            {},
        },
        {
            "the file's own private proc wins over an earlier file's",
            {
                "@(private = \"file\")\nf :: proc() {}",
                "@(private = \"file\")\nf :: proc() { f() }",
            },
            {"a/b.odin:4:1 `f` is recursive: f -> f"},
        },
        {
            "a nested proc that calls itself",
            {"f :: proc() {\n    g :: proc() { g() }\n    g()\n}"},
            {"a/a.odin:4:5 `g` is recursive: g -> g"},
        },
        {
            "a nested proc and its enclosing proc",
            {"f :: proc() {\n    g :: proc() { f() }\n    g()\n}"},
            {
                "a/a.odin:3:1 `f` is recursive: f -> g -> f",
                "a/a.odin:4:5 `g` is recursive: g -> f -> g",
            },
        },
        {
            "a nested proc hides the package's proc of the same name",
            {"f :: proc() {\n    g :: proc() {}\n    g()\n}\ng :: proc() { f() }"},
            {},
        },
        {
            "a proc in a file level when block",
            {"when true {\n    f :: proc() { f() }\n}"},
            {"a/a.odin:4:5 `f` is recursive: f -> f"},
        },
        {
            "the same names in both branches of a file level when",
            {
                "when true {\n    f :: proc() { g() }\n    g :: proc() {}\n} else {\n" +
                "    g :: proc() {}\n    f :: proc() { g() }\n}",
            },
            {},
        },
    }
    for c in cases {
        got := recursion_lines({package_of_sources("a", c.sources)})
        expect_lines(t, c.name, got, c.want)
    }
}

@(test)
a_file_tagged_private_keeps_its_procs_to_itself :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    pkg := package_of_sources("a", {"f :: proc() { g() }"})
    tagged := "#+private file\npackage a\n\ng :: proc() { f() }\n"
    _, _ = append(&pkg.files, file_of_source("a/b.odin", tagged))
    expect_lines(t, "tagged private", recursion_lines({pkg}), {})
}

@(test)
no_recursion_matches_the_proc_the_compiler_picked :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := `package main

main :: proc() {
    pick(1)
    pick(f32(1))
    aliased()
}

pick :: proc{pick_int, pick_f32}
pick_int :: proc(a: int) { pick(f32(1)) }
pick_f32 :: proc(a: f32) { pick(1) }

other :: aliased
aliased :: proc() { other() }

once :: proc{once_int, once_f32}
once_int :: proc(a: int) { once(f32(1)) }
once_f32 :: proc(a: f32) {}
`
    fx, _ := checked_fixture(t, {{path = "app/main.odin", text = source}})
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    want := []string {
        "app/main.odin:10:1 `pick_int` is recursive: pick_int -> pick_f32 -> pick_int",
        "app/main.odin:11:1 `pick_f32` is recursive: pick_f32 -> pick_int -> pick_f32",
        "app/main.odin:14:1 `aliased` is recursive: aliased -> aliased",
    }
    expect_lines(t, "compiler data", finding_lines(result.findings[:]), want)
}
