package odx

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"

@(private = "file")
OUT_OF_REPO :: "resolves outside the repo and the Odin root's base, core and vendor"

@(private = "file")
path_findings :: proc(t: ^testing.T, files: []Fixture_File) -> string {
    ta := context.temp_allocator
    root, err := os.make_directory_temp("", "odx-paths-*", ta)
    testing.expect_value(t, err, nil)
    defer _ = os.remove_all(root)
    for f in files {
        path := fmt.tprintf("%s/%s", root, f.path)
        _ = os.make_directory_all(filepath.dir(path))
        testing.expect_value(t, os.write_entire_file(path, f.text), nil)
    }
    result: Result
    packages := discover(root, {}, &result, ta)
    defer delete(packages)
    check_paths(packages[:], root, "/nowhere", nil, ta)
    got := make([dynamic]string, ta)
    for pkg in packages {
        for file in pkg.files {
            for f in file.findings {
                if f.rule == .Import_Escape {
                    _, _ = append(&got, fmt.tprintf("%s:%d: %s", f.path, f.line, f.message))
                }
            }
        }
    }
    return strings.join(got[:], "\n", ta)
}

@(private = "file")
expect_escape :: proc(
    t: ^testing.T,
    line: u32,
    directive, written: string,
    files: ..Fixture_File,
) {
    got := path_findings(t, files)
    want := fmt.tprintf("app/a.odin:%d: %s '%s' %s", line, directive, written, OUT_OF_REPO)
    testing.expect_value(t, got, want)
}

@(private = "file")
expect_inside :: proc(t: ^testing.T, files: ..Fixture_File) {
    testing.expect_value(t, path_findings(t, files), "")
}

@(private = "file")
app :: proc(text: string) -> Fixture_File {
    return {path = "app/a.odin", text = text}
}

@(test)
a_constant_that_escapes_is_reported_in_every_file_of_a_package :: proc(t: ^testing.T) {
    expect_escape(t, 3, "#load", "../../x", app(`package app
P :: "../../x"
A := #load(P)
`))
    chain := Fixture_File {
        path = "app/b.odin",
        text = `package app
P :: Q
Q: string : "../../x"
`,
    }
    loads := app(`package app
A := #load_hash(P, "crc32")
`)
    expect_escape(t, 2, "#load_hash", "../../x", loads, chain)
}

@(test)
a_constant_expression_that_escapes_is_reported :: proc(t: ^testing.T) {
    expect_escape(
        t,
        4,
        "#load_directory",
        "../../x",
        app(
            `package app
UP :: "../"
T :: distinct string
A := #load_directory((UP + T(UP)) + "x")
`,
        ),
    )
    expect_escape(
        t,
        2,
        "#load",
        "../../x",
        app(`package app
A := #load(#config(NAME, "../../x"))
`),
    )
    expect_escape(
        t,
        2,
        "#load",
        "./../../x",
        app(`package app
A := #load(#directory + "../../x")
`),
    )
}

@(test)
a_constant_of_another_package_that_escapes_is_reported :: proc(t: ^testing.T) {
    other := Fixture_File {
        path = "other/o.odin",
        text = `package other
UP :: "../../"
`,
    }
    loads := app(`package app
import o "../other"
A := #load(o.UP + "x")
`)
    expect_escape(t, 3, "#load", "../../x", loads, other)
}

@(test)
a_local_or_foreign_import_constant_that_escapes_is_reported :: proc(t: ^testing.T) {
    expect_escape(
        t,
        8,
        "#load",
        "../../x",
        app(
            `package app
f :: proc() {
    when ODIN_DEBUG {
        P :: "in"
    } else {
        P :: "../../x"
    }
    _ = #load(P)
}
`,
        ),
    )
    expect_escape(
        t,
        3,
        "foreign import",
        "../../x.a",
        app(`package app
P :: "../../x.a"
foreign import lib {
    P,
    "system:" + "c",
}
`),
    )
}

@(test)
the_constant_in_scope_decides_the_path :: proc(t: ^testing.T) {
    expect_inside(
        t,
        app(`package app
P :: "../../x"
f :: proc() {
    P :: "in"
    _ = #load(P)
}
`),
    )
    own := app(`package app
@(private = "file")
P :: "in"
A := #load(P)
`)
    elsewhere := Fixture_File {
        path = "app/b.odin",
        text = `package app
@(private = "file")
P :: "../../x"
`,
    }
    expect_inside(t, own, elsewhere)
}

@(test)
a_constant_path_resolves_from_the_file_that_loads_it :: proc(t: ^testing.T) {
    loads := Fixture_File {
        path = "a/b/a.odin",
        text = `package b
import "../../other"
A := #load(other.P)
`,
    }
    other := Fixture_File {
        path = "other/o.odin",
        text = `package other
P :: "../../x"
`,
    }
    expect_inside(t, loads, other)
}

@(test)
a_path_with_no_static_value_is_not_judged :: proc(t: ^testing.T) {
    expect_inside(
        t,
        app(
            `package app
P :: P
f :: proc($Q: string) {
    _ = #load(Q)
}
A := #load(P)
B := #load("../../x"[:2])
`,
        ),
    )
}
