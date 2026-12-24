package odx

import "core:fmt"
import "core:strings"
import "core:testing"

@(private = "file")
file_of_text :: proc(source: string, package_line, package_col: u32) -> Source_File {
    file := Source_File {
        path         = "a.odin",
        package_line = package_line,
        package_col  = package_col,
        findings     = make([dynamic]Finding, context.allocator),
    }
    check_long_file(&file, source)
    return file
}

@(test)
long_file_reports_more_than_the_limit_at_the_package_clause :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []struct {
        name:          string,
        lines:         u32,
        final_newline: bool,
        want:          bool,
    } {
        {"empty", 0, true, false},
        {"at the limit", LONG_FILE_LIMIT, true, false},
        {"at the limit without a final newline", LONG_FILE_LIMIT, false, false},
        {"one over", LONG_FILE_LIMIT + 1, true, true},
        {"one over without a final newline", LONG_FILE_LIMIT + 1, false, true},
    }
    for c in cases {
        source := strings.repeat("//\n", int(c.lines), context.temp_allocator)
        if !c.final_newline {
            source = strings.trim_suffix(source, "\n")
        }
        file := file_of_text(source, 3, 1)
        if !c.want {
            testing.expectf(t, len(file.findings) == 0, "%s: got %v", c.name, file.findings)
            continue
        }
        if !testing.expectf(t, len(file.findings) == 1, "%s: got %v", c.name, file.findings) {
            continue
        }
        got := file.findings[0]
        message := fmt.tprintf("this file has %d lines, more than %d", c.lines, LONG_FILE_LIMIT)
        testing.expectf(t, got.rule == .Long_File, "%s: rule %v", c.name, got.rule)
        testing.expectf(t, got.path == "a.odin", "%s: path %q", c.name, got.path)
        testing.expectf(
            t,
            got.line == 3 && got.col == 1,
            "%s: at %d:%d",
            c.name,
            got.line,
            got.col,
        )
        testing.expectf(t, got.message == message, "%s: message %q", c.name, got.message)
    }
}

@(test)
long_file_without_a_package_clause_reports_at_the_start :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    file := file_of_text(strings.repeat("//\n", LONG_FILE_LIMIT + 1, context.temp_allocator), 0, 0)
    if testing.expect_value(t, len(file.findings), 1) {
        testing.expect_value(t, file.findings[0].line, 1)
        testing.expect_value(t, file.findings[0].col, 1)
    }
}

@(private = "file")
package_of :: proc(dir: string, files: u32) -> Package {
    pkg := Package {
        dir   = dir,
        files = make([dynamic]Source_File, context.allocator),
    }
    for i in 0 ..< files {
        file := Source_File {
            path         = fmt.tprintf("%s/f%02d.odin", dir, i),
            package_line = 2,
            package_col  = 1,
            findings     = make([dynamic]Finding, context.allocator),
        }
        _, _ = append(&pkg.files, file)
    }
    return pkg
}

@(private = "file")
wide_findings :: proc(packages: []Package) -> (found: [dynamic]Finding) {
    found = make([dynamic]Finding, context.allocator)
    check_wide_directories(packages, context.allocator)
    for p in packages {
        for f in p.files {
            for finding in f.findings {
                _, _ = append(&found, finding)
            }
        }
    }
    return
}

@(private = "file")
Wide_Case :: struct {
    name:     string,
    packages: []Package,
    want:     u32,
}

@(private = "file")
expect_wide :: proc(t: ^testing.T, c: Wide_Case) {
    for &p in c.packages {
        for &f in p.files {
            clear(&f.findings)
        }
    }
    got := wide_findings(c.packages)
    if c.want == 0 {
        testing.expectf(t, len(got) == 0, "%s: got %v", c.name, got)
        return
    }
    if !testing.expectf(t, len(got) >= 1, "%s: got none", c.name) {
        return
    }
    message := fmt.tprintf(
        "this directory holds %d files and directories, more than %d",
        c.want,
        WIDE_DIRECTORY_LIMIT,
    )
    first := c.packages[0].files[0]
    testing.expectf(t, got[0].rule == .Wide_Directory, "%s: rule %v", c.name, got[0].rule)
    testing.expectf(t, got[0].path == first.path, "%s: path %q", c.name, got[0].path)
    testing.expectf(t, got[0].line == 2 && got[0].col == 1, "%s: at %v", c.name, got[0])
    testing.expectf(t, got[0].message == message, "%s: message %q", c.name, got[0].message)
}

@(test)
wide_directory_counts_files_and_subdirectories_that_hold_source :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    cases := []Wide_Case {
        {"15 files", {package_of("a", WIDE_DIRECTORY_LIMIT)}, 0},
        {"16 files", {package_of("a", WIDE_DIRECTORY_LIMIT + 1)}, 16},
        {
            "10 files and 5 subdirectories",
            {
                package_of("a", 10),
                package_of("a/b1", 1),
                package_of("a/b2", 1),
                package_of("a/b3", 1),
                package_of("a/b4", 1),
                package_of("a/b5", 1),
            },
            0,
        },
        {
            "10 files and 6 subdirectories",
            {
                package_of("a", 10),
                package_of("a/b1", 1),
                package_of("a/b2", 1),
                package_of("a/b3", 1),
                package_of("a/b4", 1),
                package_of("a/b5", 1),
                package_of("a/b6", 1),
            },
            16,
        },
        {
            "a subdirectory holding source only deeper down",
            {package_of("a", 15), package_of("a/b/c", 1)},
            16,
        },
        {
            "a subdirectory and its own subdirectory count once",
            {package_of("a", 14), package_of("a/b", 1), package_of("a/b/c", 1)},
            0,
        },
        {"a subdirectory that holds no source", {package_of("a", 15), package_of("a/b", 0)}, 0},
        {
            "grandchildren don't count for the grandparent",
            {package_of("a", 15), package_of("a/b", 1), package_of("a/b/c", 20)},
            16,
        },
        {"the root counts its subdirectories", {package_of(".", 15), package_of("x", 1)}, 16},
    }
    for c in cases {
        expect_wide(t, c)
    }
}

@(test)
wide_directory_reports_once_at_the_first_file_in_path_order :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    packages := []Package{package_of("a", 20)}
    got := wide_findings(packages)
    if testing.expect_value(t, len(got), 1) {
        testing.expect_value(t, got[0].path, "a/f00.odin")
    }
}

@(test)
wide_directory_without_a_package_clause_reports_at_the_start :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    packages := []Package{package_of("a", 16)}
    packages[0].files[0].package_line = 0
    packages[0].files[0].package_col = 0
    got := wide_findings(packages)
    if testing.expect_value(t, len(got), 1) {
        testing.expect_value(t, got[0].line, 1)
        testing.expect_value(t, got[0].col, 1)
    }
}
