package odx

import "base:runtime"
import "core:fmt"
import "core:mem/virtual"
import "core:odin/ast"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sys/posix"

Path_Kind :: enum u8 {
    Import,
    Foreign_Import,
    Load,
    Load_Directory,
    Load_Hash,
    File_Symlink,
}

Path_Kind_Info :: struct {
    name:             string,
    // The directive's name in source, or "" for a kind that isn't a directive.
    directive:        string,
    allows_odin_code: bool,
    // Odin source spells the path, so collections apply, `path-case` checks it, and it resolves
    // from the directory of the package's path.
    in_source:        bool,
}

@(rodata)
PATH_KINDS := [Path_Kind]Path_Kind_Info {
    .Import = {name = "import", allows_odin_code = true, in_source = true},
    .Foreign_Import = {name = "foreign import", allows_odin_code = true, in_source = true},
    .Load = {name = "#load", directive = "load", allows_odin_code = true, in_source = true},
    .Load_Directory = {
        name = "#load_directory",
        directive = "load_directory",
        allows_odin_code = true,
        in_source = true,
    },
    .Load_Hash = {
        name = "#load_hash",
        directive = "load_hash",
        allows_odin_code = true,
        in_source = true,
    },
    .File_Symlink = {name = "symlink"},
}

@(rodata)
ODIN_CODE_DIRS := [?]string{"base", "core", "vendor"}

Path_Ref :: struct {
    kind:      Path_Kind,
    // TODO-UPDATE-COMMENT: a constant path holds its evaluated value
    // ---
    // Unquoted, as the source or the link spells it.
    written:   string,
    // The import, `foreign import` or directive, or 1:1 for a file symlink.
    line:      u32,
    col:       u32,
    // TODO-UPDATE-COMMENT: a constant path has no literal, only the argument
    // ---
    // The string literal, where `path-case` reports.
    path_line: u32,
    path_col:  u32,
    offset:    u32,
    terms:     []Path_Term,
}

file_symlink_ref :: proc(link_text: string) -> Path_Ref {
    return {kind = .File_Symlink, written = link_text, line = 1, col = 1}
}

// Real paths without a trailing `/`.
Roots :: struct {
    repo:      string,
    odin_code: [len(ODIN_CODE_DIRS)]string,
}

escapes :: proc(kind: Path_Kind, real: string, roots: Roots) -> bool {
    if is_within(real, roots.repo) {
        return false
    }
    if PATH_KINDS[kind].allows_odin_code {
        for dir in roots.odin_code {
            if is_within(real, dir) {
                return false
            }
        }
    }
    return true
}

// TODO-UPDATE-COMMENT: a constant path is lowered to terms and evaluated by check_paths
// ---
// A path given by a constant expression has no text to resolve.
// Clones the paths with `refs`' allocator and unquotes them with `context.allocator`.
collect_path_refs :: proc(
    file: ^ast.File,
    refs: ^[dynamic]Path_Ref,
    consts: ^[dynamic]Path_Const,
) {
    collect_consts(file.decls[:], 0, 0, consts)
    visitor := ast.Visitor {
        visit = visit_path_node,
        data  = &Path_Collector{file.src, refs, consts},
    }
    for decl in file.decls {
        ast.walk(&visitor, decl)
    }
}

@(private = "file")
Path_Collector :: struct {
    source: string,
    refs:   ^[dynamic]Path_Ref,
    consts: ^[dynamic]Path_Const,
}

@(private = "file")
visit_path_node :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return v
    }
    c := (^Path_Collector)(v.data)
    #partial switch n in node.derived {
    case ^ast.Import_Decl:
        add_path_ref(c, .Import, u32(n.pos.offset), u32(n.relpath.pos.offset), n.relpath.text)
    case ^ast.Foreign_Import_Decl:
        for path in n.fullpaths {
            add_expr_ref(c, .Foreign_Import, u32(n.pos.offset), path)
        }
    case ^ast.Block_Stmt:
        collect_consts(n.stmts, u32(n.pos.offset), u32(n.end.offset), c.consts)
    case ^ast.Case_Clause:
        collect_consts(n.body, u32(n.pos.offset), u32(n.end.offset), c.consts)
    case ^ast.Call_Expr:
        directive, is_directive := n.expr.derived.(^ast.Basic_Directive)
        if !is_directive || len(n.args) == 0 {
            break
        }
        for info, kind in PATH_KINDS {
            if info.directive == directive.name {
                add_expr_ref(c, kind, u32(n.pos.offset), n.args[0])
                break
            }
        }
    }
    return v
}

@(private = "file")
add_expr_ref :: proc(c: ^Path_Collector, kind: Path_Kind, offset: u32, path: ^ast.Expr) {
    path_offset := u32(path.pos.offset)
    if lit, is_lit := path.derived.(^ast.Basic_Lit); is_lit {
        if lit.tok.kind == .String {
            add_path_ref(c, kind, offset, path_offset, lit.tok.text)
        }
        return
    }
    terms := lower_path(path, c.refs.allocator)
    if len(terms) == 0 {
        return
    }
    ref := Path_Ref {
        kind  = kind,
        terms = terms,
    }
    place_ref(c, &ref, offset, path_offset)
    _, _ = append(c.refs, ref)
}

@(private = "file")
place_ref :: proc(c: ^Path_Collector, ref: ^Path_Ref, offset, path_offset: u32) {
    line, col := text_position(c.source, i64(offset))
    path_line, path_col := text_position(c.source, i64(path_offset))
    ref.line, ref.col = u32(line), u32(col)
    ref.path_line, ref.path_col = u32(path_line), u32(path_col)
    ref.offset = path_offset
}

@(private = "file")
add_path_ref :: proc(
    c: ^Path_Collector,
    kind: Path_Kind,
    offset, path_offset: u32,
    literal: string,
) {
    allocator := c.refs.allocator
    written, allocated, unquote_err := strconv.unquote_string(literal, context.allocator)
    if unquote_err != nil {
        return
    }
    defer if allocated {
        delete(written, context.allocator)
    }
    ref := Path_Ref {
        kind    = kind,
        written = strings.clone(written, allocator),
    }
    place_ref(c, &ref, offset, path_offset)
    _, _ = append(c.refs, ref)
}

// One component the source spells in a different case than the directory entry it resolves to.
Case_Difference :: struct {
    written: string,
    on_disk: string,
}

Path_Resolver :: struct {
    roots:       Roots,
    // As `odin root` printed it, where the compiler finds the Odin root's collections.
    odin_root:   string,
    collections: []Collection,
    // Each directory's entries sorted by name, read once per run.
    listings:    map[string][]os.File_Info,
    allocator:   runtime.Allocator,
}

@(private = "file")
check_ref :: proc(
    r: ^Path_Resolver,
    file: ^Source_File,
    ref: Path_Ref,
    pkg_dir, odin_code_reach: string,
    allocator: runtime.Allocator,
) {
    info := PATH_KINDS[ref.kind]
    real, difference := resolve_path(r, ref, pkg_dir)
    if real, named := real.?; named && escapes(ref.kind, real, r.roots) {
        reach := odin_code_reach if info.allows_odin_code else "the repo"
        message := fmt.aprintf(
            "%s '%s' resolves outside %s",
            info.name,
            ref.written,
            reach,
            allocator = allocator,
        )
        add_file_finding(
            file,
            Finding {
                path = file.path,
                line = ref.line,
                col = ref.col,
                rule = .Import_Escape,
                message = message,
            },
        )
    }
    if d, differs := difference.?; differs {
        message := fmt.aprintf(
            "%s '%s' names '%s', which is '%s' on disk",
            info.name,
            ref.written,
            d.written,
            d.on_disk,
            allocator = allocator,
        )
        add_file_finding(
            file,
            Finding {
                path = file.path,
                line = ref.path_line,
                col = ref.path_col,
                rule = .Path_Case,
                message = message,
            },
        )
    }
}

// Adds `import-escape` and `path-case` to the findings of each file that names an
// escaping or miscased path. `repo_root` and `odin_root` need not be real paths. Allocates what it
// adds with `allocator`.
check_paths :: proc(
    packages: []Package,
    repo_root, odin_root: string,
    collections: []Collection,
    allocator: runtime.Allocator,
) {
    work: virtual.Arena
    arena_init_or_die(&work)
    defer virtual.arena_destroy(&work)
    scratch := virtual.arena_allocator(&work)

    r := Path_Resolver {
        roots = {repo = real_root(repo_root, scratch)},
        odin_root = odin_root,
        collections = collections,
        listings = make(map[string][]os.File_Info, scratch),
        allocator = scratch,
    }
    for dir, i in ODIN_CODE_DIRS {
        r.roots.odin_code[i] = real_root(
            fmt.aprintf("%s/%s", odin_root, dir, allocator = scratch),
            scratch,
        )
    }
    last := len(ODIN_CODE_DIRS) - 1
    odin_code_reach := fmt.aprintf(
        "the repo and the Odin root's %s and %s",
        strings.join(ODIN_CODE_DIRS[:last], ", ", scratch),
        ODIN_CODE_DIRS[last],
        allocator = scratch,
    )

    for &pkg in packages {
        pkg_dir := pkg_real_dir(&r, pkg)
        for &file in pkg.files {
            for ref in file.paths {
                if ref.terms == nil {
                    check_ref(&r, &file, ref, pkg_dir, odin_code_reach, allocator)
                    continue
                }
                for value in path_values(&r, packages, {&pkg, &file, ref.offset}, ref.terms) {
                    valued := ref
                    valued.written = value
                    check_ref(&r, &file, valued, pkg_dir, odin_code_reach, allocator)
                }
            }
        }
    }
}

pkg_real_dir :: proc(r: ^Path_Resolver, pkg: Package) -> string {
    if pkg.dir == "." {
        return r.roots.repo
    }
    return strings.concatenate({r.roots.repo, "/", pkg.dir}, r.allocator)
}

@(private = "file")
LINKS_MAX :: 40
#assert(LINKS_MAX >= posix._POSIX_SYMLOOP_MAX)

// Returns the path with every symlink followed, or nil for a `system:` library or a collection odx
// doesn't know, which name no path, and the first spelled component whose case differs from the
// directory entry it names. `dir` is the real path of the directory it resolves from. A missing
// part is taken as written, so a link or path into a tree that isn't there escapes on every machine
// alike.
@(require_results)
resolve_path :: proc(
    r: ^Path_Resolver,
    ref: Path_Ref,
    dir: string,
) -> (
    real: Maybe(string),
    difference: Maybe(Case_Difference),
) {
    assert(r != nil)
    start, rest := dir, ref.written
    in_source := PATH_KINDS[ref.kind].in_source
    if colon := strings.index_byte(ref.written, ':'); colon > 0 && in_source {
        name := ref.written[:colon]
        rest = ref.written[colon + 1:]
        if slice.contains(RESERVED_COLLECTIONS[:], name) {
            start = real_root(
                fmt.aprintf("%s/%s", r.odin_root, name, allocator = r.allocator),
                r.allocator,
            )
        } else {
            found := false
            for c in r.collections {
                if c.name == name {
                    start, found = c.path, true
                    break
                }
            }
            if !found {
                return nil, nil
            }
        }
    } else if strings.has_prefix(rest, "/") {
        start = "/"
    }

    steps := make([dynamic]Step, r.allocator)
    push_in_pop_order(&steps, rest, in_source)

    current := start
    missing_depth := 0
    links := 0
    for len(steps) > 0 {
        step := pop(&steps)
        switch step.name {
        case "", ".":
            continue
        case "..":
            current = parent_dir(current)
            missing_depth = max(missing_depth - 1, 0)
            continue
        }
        entry: os.File_Info
        found := false
        if missing_depth == 0 {
            entry, found = find_entry(r, current, step.name)
        }
        if !found {
            current = join_dir(current, step.name, r.allocator)
            missing_depth += 1
            continue
        }
        if step.spelled && entry.name != step.name && difference == nil {
            difference = Case_Difference{step.name, entry.name}
        }
        current = join_dir(current, entry.name, r.allocator)
        if entry.type != .Symlink {
            continue
        }
        links += 1
        target, err := os.read_link(current, r.allocator)
        if err != nil || links > LINKS_MAX {
            missing_depth += 1
            continue
        }
        current = "/" if strings.has_prefix(target, "/") else parent_dir(current)
        push_in_pop_order(&steps, target, false)
    }
    return current, difference
}

// One path component, and whether Odin source spells it rather than a symlink.
@(private = "file")
Step :: struct {
    name:    string,
    spelled: bool,
}

@(private = "file")
push_in_pop_order :: proc(steps: ^[dynamic]Step, path: string, spelled: bool) {
    parts := strings.split(path, "/", steps.allocator)
    #reverse for part in parts {
        _, _ = append(steps, Step{name = part, spelled = spelled})
    }
}

// Matches the exact name first, so a case-sensitive filesystem holding both spellings resolves the
// way the compiler does there.
@(private = "file", require_results)
find_entry :: proc(r: ^Path_Resolver, dir, name: string) -> (entry: os.File_Info, found: bool) {
    entries, cached := r.listings[dir]
    if !cached {
        entries, _ = list_dir(dir, r.allocator)
        r.listings[strings.clone(dir, r.allocator)] = entries
    }
    for e in entries {
        if e.name == name {
            return e, true
        }
    }
    for e in entries {
        if strings.equal_fold(e.name, name) {
            return e, true
        }
    }
    return {}, false
}

parent_dir :: proc(path: string) -> string {
    i := strings.last_index_byte(path, '/')
    return path[:i] if i > 0 else "/"
}

@(private = "file")
join_dir :: proc(dir, name: string, allocator: runtime.Allocator) -> string {
    if dir == "/" {
        return strings.concatenate({"/", name}, allocator)
    }
    return strings.concatenate({dir, "/", name}, allocator)
}
