package odx

import "base:runtime"
import "core:fmt"
import "core:mem/virtual"
import "core:odin/ast"
import "core:os"
import "core:slice"
import "core:strings"

// odx.json's `vendored` trees are never walked, so no package is vendored.
Package_Status :: enum u8 {
    Strict,
    Pending,
}

Source_File :: struct {
    // Repo-relative with `/`. A symlink's own path, never its target's.
    path:         string,
    link_target:  string,
    // The identifier after the file's first `package` token, or "" when it has none.
    name:         string,
    // Where that `package` token starts, or 0 and 0.
    package_line: u32,
    package_col:  u32,
    // The targets the compiler compiles the file for, `#+test` aside. Empty for an unreadable file.
    targets:      Targets,
    is_test:      bool,
    resolved:     bool,
    // False when odx can't read or parse the file, so its parsed rules skip it.
    parsed:       bool,
    size:         u64,
    // The paths the file names, and its own link when it is a symlink, before resolving.
    paths:        [dynamic]Path_Ref,
    consts:       [dynamic]Path_Const,
    findings:     [dynamic]Finding,
    casts:        [dynamic]Boundary_Cast,
    ignores:      [dynamic]Ignore,
    // Empty unless `parsed`. Its strings borrow the file's text, which lives as long as the walk's
    // allocator.
    ir:           IR_File,
}

// `odin check` runs for these targets.
Compiled :: struct {
    targets: Targets,
}

// No non-test file compiles for either target, so the compiler never checks it.
Skipped :: struct {}

// The compiled files disagree on the name, which odx reports itself.
Name_Conflict :: struct {}

// A `.odin` entry of the package isn't a regular file. The compiler opens every `.odin` entry of a
// package it reads and hangs on a FIFO, so `odin check` doesn't run for the package, and the
// entry's own finding fails the run.
Special_Entry :: struct {}

// What `odin check` does for a package. Each of the last three is a reason it never runs.
Compile :: union #no_nil {
    Compiled,
    Skipped,
    Name_Conflict,
    Special_Entry,
}

Package :: struct {
    // Repo-relative with `/`, and "." for the root.
    dir:         string,
    // The name of the first file in path order that compiles for a target and isn't a test file.
    name:        string,
    status:      Package_Status,
    // In path order, without the files odx doesn't read.
    files:       [dynamic]Source_File,
    compile:     Compile,
    // Its own check reported an error in its own files that wasn't relocated, so only the rules
    // that run when muted apply.
    muted:       bool,
    // How many findings were dropped because it is muted, without those an ignore covers.
    muted_count: u32,
    semantics:   [Target]string,
}

add_file_finding :: proc(file: ^Source_File, finding: Finding) {
    _, _ = append(&file.findings, finding)
}

count_muted :: proc(pkg: ^Package) {
    pkg.muted_count += 1
}

@(private = "file")
Walker :: struct {
    config:    Config,
    result:    ^Result,
    packages:  [dynamic]Package,
    allocator: runtime.Allocator,
    // Holds directory listings and the cleaned configured dirs for the whole walk.
    listings:  runtime.Allocator,
    excluded:  Dir_Set,
    vendored:  Dir_Set,
    pending:   Dir_Set,
    // Holds one file's text and AST at a time.
    scratch:   ^virtual.Arena,
}

// Walks the repo at `root` and returns its packages in path order. Each file holds
// the findings odx reads from it, and the first disagreeing file of a package whose files disagree
// on the name holds that `odin` finding. Adds the skipped and pending counts, a note per skipped
// package and a `dir-unreadable` error per directory it can't list to `result`. Allocates the
// packages and what it adds to `result` with `allocator`.
discover :: proc(
    root: string,
    config: Config,
    result: ^Result,
    allocator: runtime.Allocator,
) -> [dynamic]Package {
    assert(result != nil)
    listings, scratch: virtual.Arena
    arena_init_or_die(&listings)
    defer virtual.arena_destroy(&listings)
    arena_init_or_die(&scratch)
    defer virtual.arena_destroy(&scratch)

    w := Walker {
        config    = config,
        result    = result,
        packages  = make([dynamic]Package, allocator),
        allocator = allocator,
        listings  = virtual.arena_allocator(&listings),
        scratch   = &scratch,
    }
    w.excluded = listed_dir_set(config.exclude_dirs[:], w.listings)
    w.vendored = listed_dir_set(config.vendored[:], w.listings)
    w.pending = make(Dir_Set, len(config.pending), w.listings)
    for entry in config.pending {
        add_listed_dir(&w.pending, entry.dir, w.listings)
    }
    walk_dir(&w, ".", root, os.base(real_root(root, w.listings)))

    slice.sort_by(w.packages[:], proc(a, b: Package) -> bool {
        return a.dir != b.dir && (a.dir == "." || (b.dir != "." && a.dir < b.dir))
    })
    check_wide_directories(w.packages[:], w.listings)
    check_pass_through_procs(w.packages[:], w.listings)
    check_struct_size_asserts(w.packages[:])
    for p in w.packages {
        if p.status == .Pending {
            result.pending += 1
        }
    }
    slice.sort_by(result.notes[:], proc(a, b: Note) -> bool {
        return a.text < b.text
    })
    return w.packages
}

@(private = "file")
SKIP_REASON :: "no non-test file compiles for darwin_arm64 or linux_amd64"

Dir_Entry_Kind :: enum u8 {
    Other,
    // A directory itself. A link to one is `Other`, because odx never walks it.
    Dir,
    // A `.odin` file the compiler never compiles, which still makes its directory a package.
    Dot_Source,
    // A `.odin` file odx reads, unless its tags say `#+build ignore`. A link that doesn't resolve
    // is one too, and reading it reports why.
    Source,
    // A `.odin` entry that is neither a regular file nor a link to one, such as a FIFO, a socket,
    // a device or a link to `/dev/zero`. odx never opens it.
    Special_Source,
}

NOT_REGULAR_REASON :: "it isn't a regular file"

SPECIAL_FILE_MESSAGE :: "odx can't read this file: " + NOT_REGULAR_REASON

// The entries of the directory at `abs` in name order, which is the order odx reads its files in.
// A FIFO or a device at `abs` is an error and is never opened. Allocates with `allocator`.
@(require_results)
list_dir :: proc(
    abs: string,
    allocator: runtime.Allocator,
) -> (
    entries: []os.File_Info,
    err: os.Error,
) {
    if disk_kind(abs) == .Special {
        return nil, .Invalid_Dir
    }
    entries = os.read_directory_by_path(abs, -1, allocator) or_return
    slice.sort_by(entries, proc(a, b: os.File_Info) -> bool {return a.name < b.name})
    return
}

// What discovery makes of a directory entry. It follows a link only to learn its kind.
dir_entry_kind :: proc(entry: os.File_Info) -> Dir_Entry_Kind {
    is_regular := entry.type == .Regular
    if entry.type == .Symlink {
        target := disk_kind(entry.fullpath)
        if target == .Dir {
            return .Other
        }
        is_regular = target != .Special
    }
    switch {
    case entry.type == .Directory:
        return .Dir
    case !strings.has_suffix(entry.name, ".odin"):
        return .Other
    case is_dot_file(entry.name):
        return .Dot_Source
    case !is_regular:
        return .Special_Source
    }
    return .Source
}

// `project` is the name the compiler gives a build of this directory.
// odx:ignore no-recursion directory tree walk, depth bounded by the tree
@(private = "file")
walk_dir :: proc(w: ^Walker, rel, abs, project: string) {
    entries, err := list_dir(abs, w.listings)
    if err != nil {
        message := fmt.aprintf(
            "could not list %s: %s",
            rel,
            os.error_string(err),
            allocator = w.allocator,
        )
        _, _ = append(&w.result.errors, Error{.Dir_Unreadable, message})
        return
    }

    package_asserts := declared_assert_names(w, entries, project)
    is_package := false
    pkg := Package {
        dir    = strings.clone(rel, w.allocator),
        status = .Pending if rel in w.pending else .Strict,
        files  = make([dynamic]Source_File, w.allocator),
    }
    has_special := false
    for entry in entries {
        kind := dir_entry_kind(entry)
        if kind == .Other {
            continue
        }
        child := entry.name
        if rel != "." {
            child = fmt.aprintf("%s/%s", rel, entry.name, allocator = w.listings)
        }
        switch kind {
        case .Other:
        case .Dir:
            if strings.has_prefix(entry.name, ".") || child in w.excluded || child in w.vendored {
                continue
            }
            walk_dir(w, child, entry.fullpath, entry.name)
        case .Dot_Source:
            is_package = true
        case .Special_Source:
            is_package = true
            has_special = true
            _, _ = append(&pkg.files, special_file(w, child))
        case .Source:
            is_package = true
            if file, read := read_file(w, rel, child, entry.fullpath, project, package_asserts);
               read {
                if entry.type == .Symlink {
                    // A link that can't be resolved can't be read either, and read_file already
                    // reported that.
                    if target, link_err := os.get_absolute_path(entry.fullpath, w.allocator);
                       link_err == nil {
                        file.link_target = target
                    }
                    if text, link_err := os.read_link(entry.fullpath, w.allocator);
                       link_err == nil {
                        _, _ = append(&file.paths, file_symlink_ref(text))
                    }
                }
                _, _ = append(&pkg.files, file)
            }
        }
    }
    if !is_package {
        return
    }
    name_package(w, &pkg, has_special)
    _, _ = append(&w.packages, pkg)
}

// The entry's file, which holds only the findings odx gives without reading it.
@(private = "file")
special_file :: proc(w: ^Walker, path: string) -> (file: Source_File) {
    file.path = strings.clone(path, w.allocator)
    file.paths = make([dynamic]Path_Ref, w.allocator)
    file.findings = make([dynamic]Finding, w.allocator)
    file.ignores = make([dynamic]Ignore, w.allocator)
    check_file_name(&file.findings, file.path)
    _, _ = append(
        &file.findings,
        Finding {
            path = file.path,
            line = 1,
            col = 1,
            rule = .Parse_Unsupported,
            message = SPECIAL_FILE_MESSAGE,
        },
    )
    return
}

@(private = "file")
add_unsupported :: proc(file: ^Source_File, line, col: u32, message: string) {
    _, _ = append(
        &file.findings,
        Finding {
            path = file.path,
            line = line,
            col = col,
            rule = .Parse_Unsupported,
            message = message,
        },
    )
}

@(private = "file", require_results)
declared_assert_names :: proc(w: ^Walker, entries: []os.File_Info, project: string) -> []string {
    names := make([dynamic]string, w.listings)
    for entry in entries {
        if dir_entry_kind(entry) != .Source {
            continue
        }
        defer virtual.arena_free_all(w.scratch)
        context.allocator = virtual.arena_allocator(w.scratch)
        data, err := os.read_entire_file(entry.fullpath, context.allocator)
        if err != nil || !may_declare_assert(string(data)) {
            continue
        }
        header := scan_header(string(data), context.allocator)
        verdict := judge_tags(header.tags[:], project)
        targets := file_name_targets(entry.name) & verdict.targets
        if verdict.ignored || verdict.is_test || targets == {} {
            continue
        }
        parsed, parse_error := parse_source(string(data), context.allocator)
        if parse_error == nil {
            add_package_assert_names(parsed, &names)
        }
    }
    return names[:]
}

// `read` is false for a file odx doesn't read.
@(private = "file", require_results)
read_file :: proc(
    w: ^Walker,
    dir, path, abs, project: string,
    package_asserts: []string,
) -> (
    file: Source_File,
    read: bool,
) {
    defer virtual.arena_free_all(w.scratch)
    scratch := virtual.arena_allocator(w.scratch)

    file.path = strings.clone(path, w.allocator)
    file.paths = make([dynamic]Path_Ref, w.allocator)
    file.consts = make([dynamic]Path_Const, w.allocator)
    file.findings = make([dynamic]Finding, w.allocator)
    file.casts = make([dynamic]Boundary_Cast, w.allocator)
    file.ignores = make([dynamic]Ignore, w.allocator)
    check_file_name(&file.findings, file.path)
    data, err := os.read_entire_file(abs, scratch)
    if err != nil {
        message := fmt.aprintf(
            "odx can't read this file: %s",
            os.error_string(err),
            allocator = w.allocator,
        )
        add_unsupported(&file, 1, 1, message)
        return file, true
    }
    source := string(data)
    file.size = u64(len(source))
    header := scan_header(source, scratch)
    verdict := judge_tags(header.tags[:], project)
    if verdict.ignored {
        return
    }
    file.name = strings.clone(header.name, w.allocator)
    file.targets = file_name_targets(os.base(abs)) & verdict.targets
    file.is_test = verdict.is_test
    if header.package_offset >= 0 {
        file.package_line, file.package_col = text_position(source, header.package_offset)
    }
    check_package_name(&file, dir)
    check_long_file(&file, source)
    check_file_tags(&file.findings, file.path, source, header.tags[:], scratch)
    parse_error: Maybe(Parse_Error)
    {
        context.allocator = scratch
        parsed: ^ast.File
        parsed, parse_error = parse_source(strings.clone(source, w.allocator), w.allocator)
        layout := Layout {
            gaps               = make([dynamic]Alignment_Gap, scratch),
            foreign_decl_lines = make([dynamic]Line_Run, scratch),
        }
        if parse_error == nil {
            collect_path_refs(parsed, &file.paths, &file.consts)
            walk_file(parsed, file.path, &file.findings, &layout, &file.casts, package_asserts)
            file.ir = lower_file(parsed, w.allocator, package_asserts)
        }
        check_line_length(&file.findings, file.path, source, layout)
        read_ignores(&file, source, parsed, header.package_offset, w.allocator, scratch)
    }
    if e, failed := parse_error.?; failed {
        line, col := text_position(source, i64(e.offset))
        message := fmt.aprintf("odx can't parse this file: %s", e.message, allocator = w.allocator)
        add_unsupported(&file, line, col, message)
    } else {
        file.parsed = true
    }
    return file, true
}

// Names the package, reports the first compiled file whose name differs, and decides which targets
// `odin check` runs for. The compiler blames whichever file it happens to read later, so odx goes
// by path order to give the same finding on every filesystem. `has_special` says the package holds
// an entry that isn't a regular file. Such a package is never skipped, which would count it and not
// fail it.
@(private = "file")
name_package :: proc(w: ^Walker, pkg: ^Package, has_special: bool) {
    compiled: Targets
    for file in pkg.files {
        if file.is_test || file.targets == {} {
            continue
        }
        compiled += file.targets
        if pkg.name == "" {
            pkg.name = file.name
        }
    }
    pkg.compile = Compiled{compiled}
    if has_special {
        pkg.compile = Special_Entry{}
    } else if compiled == {} {
        pkg.compile = Skipped{}
        w.result.skipped += 1
        note := fmt.aprintf("odx: skipped %s: %s", pkg.dir, SKIP_REASON, allocator = w.allocator)
        _, _ = append(&w.result.notes, Note{text = note})
        return
    }
    for &file in pkg.files {
        if file.is_test || file.targets == {} || file.name == "" || file.name == pkg.name {
            continue
        }
        message := fmt.aprintf(
            "Different package name, expected '%s', got '%s'",
            pkg.name,
            file.name,
            allocator = w.allocator,
        )
        finding := Finding {
            path    = file.path,
            line    = file.package_line,
            col     = file.package_col,
            rule    = .Odin,
            message = message,
        }
        _, _ = append(&file.findings, finding)
        if !has_special {
            pkg.compile = Name_Conflict{}
        }
        return
    }
}

Dir_Set :: map[string]struct{}

// odx.json's dirs may carry `./` or a trailing `/`, so the set holds them cleaned. Allocates with
// `allocator`.
@(require_results)
listed_dir_set :: proc(dirs: []string, allocator: runtime.Allocator) -> Dir_Set {
    set := make(Dir_Set, len(dirs), allocator)
    for dir in dirs {
        add_listed_dir(&set, dir, allocator)
    }
    return set
}

add_listed_dir :: proc(set: ^Dir_Set, dir: string, allocator: runtime.Allocator) {
    cleaned, _ := os.clean_path(dir, allocator)
    set[cleaned] = {}
}
