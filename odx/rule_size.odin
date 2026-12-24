package odx

import "base:runtime"
import "core:fmt"
import "core:strings"

LONG_FILE_LIMIT :: 2000
WIDE_DIRECTORY_LIMIT :: 15
#assert(WIDE_DIRECTORY_LIMIT < max(u32))

// The finding sits on the file's `package` clause, or at 1:1 when it has none. Its message is
// allocated with the findings' allocator.
check_long_file :: proc(file: ^Source_File, source: string) {
    lines := strings.count(source, "\n")
    if len(source) > 0 && source[len(source) - 1] != '\n' {
        lines += 1
    }
    if lines <= LONG_FILE_LIMIT {
        return
    }
    message := fmt.aprintf(
        "this file has %d lines, more than %d",
        lines,
        LONG_FILE_LIMIT,
        allocator = file.findings.allocator,
    )
    add_file_finding(file, package_finding(file, .Long_File, message))
}

// A member is a file odx reads or a subdirectory with such a file anywhere beneath it. The finding
// goes on the directory's first file, which holds the finding's message allocated with its
// findings' allocator. A directory with no file has nowhere to anchor it. `scratch` holds the
// counts.
check_wide_directories :: proc(packages: []Package, scratch: runtime.Allocator) {
    seen := make(Dir_Set, len(packages), scratch)
    holders := make(map[string]u32, len(packages), scratch)
    for p in packages {
        if len(p.files) == 0 {
            continue
        }
        for dir := p.dir; dir != "." && !(dir in seen); dir = parent_dir(dir) {
            seen[dir] = {}
            holders[parent_dir(dir)] += 1
        }
    }
    assert(len(holders) <= len(seen))
    for &p in packages {
        members := u32(len(p.files)) + holders[p.dir]
        if len(p.files) == 0 || members <= WIDE_DIRECTORY_LIMIT {
            continue
        }
        first := &p.files[0]
        message := fmt.aprintf(
            "this directory holds %d files and directories, more than %d",
            members,
            WIDE_DIRECTORY_LIMIT,
            allocator = first.findings.allocator,
        )
        add_file_finding(first, package_finding(first, .Wide_Directory, message))
    }
}

@(private = "file", require_results)
parent_dir :: proc(dir: string) -> string {
    slash := strings.last_index_byte(dir, '/')
    return dir[:slash] if slash >= 0 else "."
}

@(require_results)
package_finding :: proc(file: ^Source_File, rule: Rule, message: string) -> Finding {
    return Finding {
        path = file.path,
        line = max(file.package_line, 1),
        col = max(file.package_col, 1),
        rule = rule,
        message = message,
    }
}
