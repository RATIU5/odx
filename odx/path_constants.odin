package odx

import "base:runtime"
import "core:odin/ast"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

Path_Term_Kind :: enum u8 {
    Text,
    Name,
    Directory,
}

Path_Term :: struct {
    kind:      Path_Term_Kind,
    qualifier: string,
    text:      string,
}

Path_Const :: struct {
    name:  string,
    terms: []Path_Term,
    start: u32,
    end:   u32,
}

lower_path :: proc(expr: ^ast.Expr, allocator: runtime.Allocator) -> []Path_Term {
    terms := make([dynamic]Path_Term, allocator)
    todo := make([dynamic]^ast.Expr, context.allocator)
    defer delete(todo)
    _, _ = append(&todo, expr)
    for len(todo) > 0 {
        node := pop(&todo)
        #partial switch n in node.derived {
        case ^ast.Basic_Lit:
            if n.tok.kind != .String {
                return nil
            }
            text, allocated, err := strconv.unquote_string(n.tok.text, context.allocator)
            if err != nil {
                return nil
            }
            defer if allocated {
                delete(text, context.allocator)
            }
            _, _ = append(&terms, Path_Term{kind = .Text, text = strings.clone(text, allocator)})
        case ^ast.Ident:
            _, _ = append(&terms, Path_Term{kind = .Name, text = strings.clone(n.name, allocator)})
        case ^ast.Selector_Expr:
            base, is_ident := n.expr.derived.(^ast.Ident)
            if !is_ident || n.field == nil {
                return nil
            }
            qualifier := strings.clone(base.name, allocator)
            name := strings.clone(n.field.name, allocator)
            _, _ = append(&terms, Path_Term{.Name, qualifier, name})
        case ^ast.Basic_Directive:
            if n.name != "directory" {
                return nil
            }
            _, _ = append(&terms, Path_Term{kind = .Directory})
        case ^ast.Paren_Expr:
            _, _ = append(&todo, n.expr)
        case ^ast.Type_Cast:
            _, _ = append(&todo, n.expr)
        case ^ast.Binary_Expr:
            if n.op.kind != .Add {
                return nil
            }
            _, _ = append(&todo, n.right, n.left)
        case ^ast.Call_Expr:
            arg := passed_through(n)
            if arg == nil {
                return nil
            }
            _, _ = append(&todo, arg)
        case:
            return nil
        }
    }
    return terms[:]
}

@(private = "file")
passed_through :: proc(call: ^ast.Call_Expr) -> ^ast.Expr {
    #partial switch callee in call.expr.derived {
    case ^ast.Ident, ^ast.Selector_Expr:
        if len(call.args) == 1 {
            return call.args[0]
        }
    case ^ast.Basic_Directive:
        if callee.name == "config" && len(call.args) == 2 {
            return call.args[1]
        }
    }
    return nil
}

collect_consts :: proc(stmts: []^ast.Stmt, start, end: u32, consts: ^[dynamic]Path_Const) {
    allocator := consts.allocator
    todo := make([dynamic]^ast.Stmt, context.allocator)
    defer delete(todo)
    _, _ = append(&todo, ..stmts)
    for len(todo) > 0 {
        stmt := pop(&todo)
        if stmt == nil {
            continue
        }
        #partial switch n in stmt.derived {
        case ^ast.When_Stmt:
            push_branch(&todo, n.body)
            push_branch(&todo, n.else_stmt)
        case ^ast.Value_Decl:
            if n.is_mutable {
                continue
            }
            for target, i in n.names {
                ident := target.derived.(^ast.Ident) or_continue
                c := Path_Const {
                    name  = strings.clone(ident.name, allocator),
                    start = start,
                    end   = end,
                }
                if i < len(n.values) {
                    c.terms = lower_path(n.values[i], allocator)
                }
                _, _ = append(consts, c)
            }
        }
    }
}

@(private = "file")
push_branch :: proc(todo: ^[dynamic]^ast.Stmt, branch: ^ast.Stmt) {
    if branch == nil {
        return
    }
    if block, is_block := branch.derived.(^ast.Block_Stmt); is_block {
        _, _ = append(todo, ..block.stmts)
        return
    }
    _, _ = append(todo, branch)
}

Path_Site :: struct {
    pkg:    ^Package,
    file:   ^Source_File,
    offset: u32,
}

@(private = "file")
Path_Binding :: struct {
    terms: []Path_Term,
    site:  Path_Site,
}

@(private = "file")
Pending_Term :: struct {
    term: Path_Term,
    site: Path_Site,
    next: ^Pending_Term,
}

@(private = "file")
Path_Branch :: struct {
    built: string,
    todo:  ^Pending_Term,
}

@(private = "file")
EXPANSIONS_MAX :: 4096
#assert(EXPANSIONS_MAX > 0)

path_values :: proc(
    r: ^Path_Resolver,
    packages: []Package,
    site: Path_Site,
    terms: []Path_Term,
) -> []string {
    values := make([dynamic]string, r.allocator)
    branches := make([dynamic]Path_Branch, r.allocator)
    _, _ = append(&branches, Path_Branch{todo = prepend_terms(r, {terms, site}, nil)})
    for steps := 0; len(branches) > 0 && steps < EXPANSIONS_MAX; steps += 1 {
        branch := pop(&branches)
        pending := branch.todo
        if pending == nil {
            _, _ = append(&values, branch.built)
            continue
        }
        text := pending.term.text
        switch pending.term.kind {
        case .Text:
        case .Directory:
            rel, err := filepath.rel(site.pkg.dir, pending.site.pkg.dir, r.allocator)
            if err != nil {
                continue
            }
            text = strings.concatenate({rel, "/"}, r.allocator)
        case .Name:
            for binding in bindings(r, packages, pending.site, pending.term) {
                if len(binding.terms) > 0 {
                    todo := prepend_terms(r, binding, pending.next)
                    _, _ = append(&branches, Path_Branch{branch.built, todo})
                }
            }
            continue
        }
        built := strings.concatenate({branch.built, text}, r.allocator)
        _, _ = append(&branches, Path_Branch{built, pending.next})
    }
    return values[:]
}

@(private = "file")
prepend_terms :: proc(
    r: ^Path_Resolver,
    binding: Path_Binding,
    next: ^Pending_Term,
) -> ^Pending_Term {
    head := next
    #reverse for term in binding.terms {
        pending := new(Pending_Term, r.allocator)
        pending^ = {term, binding.site, head}
        head = pending
    }
    return head
}

@(private = "file")
bindings :: proc(
    r: ^Path_Resolver,
    packages: []Package,
    site: Path_Site,
    term: Path_Term,
) -> []Path_Binding {
    found := make([dynamic]Path_Binding, r.allocator)
    if term.qualifier != "" {
        if pkg := imported_package(r, packages, site, term.qualifier); pkg != nil {
            for &file in pkg.files {
                add_file_bindings(&found, {pkg, &file, 0}, term.text)
            }
        }
        return found[:]
    }
    innermost := max(u32)
    for c in site.file.consts {
        if c.name != term.text || site.offset < c.start || site.offset >= c.end {
            continue
        }
        span := c.end - c.start
        if span < innermost {
            clear(&found)
            innermost = span
        }
        if span == innermost {
            _, _ = append(&found, Path_Binding{c.terms, {site.pkg, site.file, c.start}})
        }
    }
    if len(found) == 0 {
        add_file_bindings(&found, site, term.text)
    }
    if len(found) == 0 {
        for &file in site.pkg.files {
            add_file_bindings(&found, {site.pkg, &file, 0}, term.text)
        }
    }
    return found[:]
}

@(private = "file")
add_file_bindings :: proc(found: ^[dynamic]Path_Binding, site: Path_Site, name: string) {
    for c in site.file.consts {
        if c.end == 0 && c.name == name {
            _, _ = append(found, Path_Binding{c.terms, {site.pkg, site.file, 0}})
        }
    }
}

@(private = "file")
imported_package :: proc(
    r: ^Path_Resolver,
    packages: []Package,
    site: Path_Site,
    qualifier: string,
) -> ^Package {
    for imported in site.file.ir.imports {
        if imported.is_foreign || imported.name != qualifier {
            continue
        }
        ref := Path_Ref {
            kind    = .Import,
            written = imported.path,
        }
        real, _ := resolve_path(r, ref, pkg_real_dir(r, site.pkg^))
        dir := real.? or_continue
        for &pkg in packages {
            if pkg_real_dir(r, pkg) == dir {
                return &pkg
            }
        }
    }
    return nil
}
