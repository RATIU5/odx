package odx

import "core:odin/ast"
import "core:odin/tokenizer"
import "core:strings"
import "core:unicode/utf8"

Ancestor :: struct {
    node:             ^ast.Node,
    child_depth:      u32,
    opens_proc_frame: bool,
}

File_Walk :: struct {
    path:           string,
    source:         string,
    asserts:        Assert_Scope,
    findings:       ^[dynamic]Finding,
    layout:         ^Layout,
    ancestors:      [dynamic]Ancestor,
    procs:          [dynamic]Proc_Frame,
    code_line_sums: []u32,
    time_alias:     string,
    sync_alias:     string,
    casts:          ^[dynamic]Boundary_Cast,
    boundary_casts: map[u32]struct{},
    non_values:     map[^ast.Node]struct{},
    generated:      bool,
}

// Runs every rule that reads the AST on `file`, and records in `layout` what `line-length` needs
// from the parse. The findings it appends borrow `path`. The working lists are allocated with
// `context.allocator`, and `layout` grows with its lists' own allocator. The caller sets the first
// to its scratch arena, where the `delete`s here do nothing and the caller's `arena_free_all`
// reclaims the lists.
walk_file :: proc(
    file: ^ast.File,
    path: string,
    findings: ^[dynamic]Finding,
    layout: ^Layout,
    casts: ^[dynamic]Boundary_Cast = nil,
    package_asserts: []string = nil,
) {
    w := File_Walk {
        path           = path,
        source         = file.src,
        asserts        = assert_scope(file, package_asserts, context.allocator),
        findings       = findings,
        layout         = layout,
        ancestors      = make([dynamic]Ancestor, context.allocator),
        procs          = make([dynamic]Proc_Frame, context.allocator),
        code_line_sums = code_line_prefix_sums(file.src, file.comments[:]),
        time_alias     = import_local_name(file.decls[:], "core:time"),
        sync_alias     = import_local_name(file.decls[:], "core:sync"),
        casts          = casts,
        boundary_casts = make(map[u32]struct{}, context.allocator),
        non_values     = make(map[^ast.Node]struct{}, context.allocator),
        generated      = has_generated_header(file.src),
    }
    defer {
        delete(w.ancestors)
        delete(w.procs)
        delete(w.code_line_sums, context.allocator)
        delete(w.boundary_casts)
        delete(w.non_values)
        delete(w.asserts.shadowed)
    }
    check_block_comments(&w, file.comments[:])
    check_import_order(&w, file.decls[:])
    visitor := ast.Visitor {
        visit = visit_node,
        data  = &w,
    }
    for decl in file.decls {
        ast.walk(&visitor, decl)
    }
}

@(private = "file")
visit_named_node :: proc(w: ^File_Walk, node, parent: ^ast.Node) {
    #partial switch n in node.derived {
    case ^ast.Struct_Type:
        check_field_names(w, n.poly_params)
        check_field_names(w, n.fields, .Field)
        check_using(w, n.fields)
    case ^ast.Union_Type:
        check_field_names(w, n.poly_params)
    case ^ast.Bit_Field_Type:
        visit_bit_field_type(w, n)
    case ^ast.Enum_Type:
        check_enum_member_names(w, n.fields)
    case ^ast.Poly_Type:
        check_poly_name(w, n, parent)
    case ^ast.Import_Decl:
        check_import_names(w, n)
    case ^ast.Foreign_Import_Decl:
        check_name_expr(w, n.name, .Foreign_Import)
    case ^ast.If_Stmt:
        check_name_expr(w, n.label, .Label)
    case ^ast.For_Stmt:
        check_name_expr(w, n.label, .Label)
        check_loop_bound(w, n)
    case ^ast.Switch_Stmt:
        check_name_expr(w, n.label, .Label)
    case ^ast.Type_Switch_Stmt:
        check_name_expr(w, n.label, .Label)
        check_type_switch_names(w, n.tag)
    case ^ast.Range_Stmt:
        check_name_expr(w, n.label, .Label)
        check_range_names(w, n.vals)
    case ^ast.Unroll_Range_Stmt:
        visit_unroll_range_stmt(w, n)
    case ^ast.Value_Decl:
        check_value_decl_names(w, n)
        check_time_in_test(w, n)
    }
}

@(private = "file")
visit_node :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    w := (^File_Walk)(v.data)
    if node == nil {
        if pop(&w.ancestors).opens_proc_frame {
            close_proc(w)
        }
        return nil
    }
    parent: ^ast.Node
    depth: u32
    opens_proc_frame := false
    if len(w.ancestors) > 0 {
        top := w.ancestors[len(w.ancestors) - 1]
        parent, depth = top.node, top.child_depth
    }
    check_bounds_check(
        w,
        node.pos,
        .Bounds_Check in node.state_flags,
        .No_Bounds_Check in node.state_flags,
    )
    if .No_Type_Assert in node.state_flags {
        report(w, .Bounds_Check_Directive, node.pos, NO_TYPE_ASSERT_MESSAGE)
    }
    record_layout(w, node)
    check_assert_alias(w, node, parent)
    #partial switch n in node.derived {
    case ^ast.Block_Stmt:
        depth = visit_block(w, n, parent, depth)
    case ^ast.Proc_Lit:
        depth, opens_proc_frame = visit_proc_lit(w, n, parent)
    case ^ast.Proc_Type:
        visit_proc_type(w, n)
    case ^ast.Auto_Cast:
        report(w, .Auto_Cast, n.pos, AUTO_CAST_MESSAGE)
    case ^ast.Call_Expr:
        check_assert_split(w, n)
        defer_call_casts(w, n)
    case ^ast.Comp_Lit:
        defer_literal_casts(w, n)
    case ^ast.Assign_Stmt:
        defer_assign_casts(w, n)
    case ^ast.Ident:
        if !in_foreign_block(w) {
            check_raw_int_name(w, n, parent)
        }
    case ^ast.Binary_Expr:
        check_condition_complexity(w, n)
    case ^ast.Type_Cast:
        if n.tok.kind == .Transmute {
            check_transmute(w, n)
        }
    case ^ast.Branch_Stmt:
        if n.tok.kind == .Fallthrough {
            report(w, .Fallthrough, n.tok.pos, FALLTHROUGH_MESSAGE)
        }
    case:
        visit_named_node(w, node, parent)
    }
    _, _ = append(&w.ancestors, Ancestor{node, depth, opens_proc_frame})
    return v
}

@(private = "file")
visit_block :: proc(w: ^File_Walk, n: ^ast.Block_Stmt, parent: ^ast.Node, depth: u32) -> u32 {
    check_name_expr(w, n.label, .Label)
    is_body := is_proc_or_foreign_block_body(parent)
    check_block(w, n, is_body)
    if is_body {
        return depth
    }
    check_nesting_depth(w, n, depth + 1)
    return depth + 1
}

@(private = "file")
visit_proc_lit :: proc(
    w: ^File_Walk,
    n: ^ast.Proc_Lit,
    parent: ^ast.Node,
) -> (
    depth: u32,
    opens_proc_frame: bool,
) {
    if n.body != nil {
        open_proc(w, n, parent)
        check_assert_density(w, n, parent)
        opens_proc_frame = true
        if has_no_type_assert_tag(w.source[n.type.end.offset:n.body.pos.offset]) {
            report(w, .Bounds_Check_Directive, n.type.pos, NO_TYPE_ASSERT_MESSAGE)
        }
    }
    return
}

@(private = "file")
visit_proc_type :: proc(w: ^File_Walk, n: ^ast.Proc_Type) {
    check_bounds_check(w, n.pos, .Bounds_Check in n.tags, .No_Bounds_Check in n.tags)
    check_field_names(w, n.params, .Parameter)
    check_field_names(w, n.results, .Result)
    check_using(w, n.params)
}

@(private = "file")
visit_bit_field_type :: proc(w: ^File_Walk, n: ^ast.Bit_Field_Type) {
    for field in n.fields {
        check_name_expr(w, field.name, .Field)
    }
}

@(private = "file")
visit_unroll_range_stmt :: proc(w: ^File_Walk, n: ^ast.Unroll_Range_Stmt) {
    check_name_expr(w, n.label, .Label)
    values := [2]^ast.Expr{n.val0, n.val1}
    check_range_names(w, values[:1 if n.val1 == nil else 2])
}

@(private = "file")
record_layout :: proc(w: ^File_Walk, node: ^ast.Node) {
    #partial switch n in node.derived {
    case ^ast.Struct_Type:
        record_struct_gaps(w.layout, w.source, n.fields)
    case ^ast.Bit_Field_Type:
        record_bit_field_gaps(w.layout, w.source, n.fields)
    case ^ast.Enum_Type:
        record_value_gaps(w.layout, w.source, n.fields)
    case ^ast.Comp_Lit:
        record_value_gaps(w.layout, w.source, n.elems)
    case ^ast.Value_Decl:
        if in_foreign_block(w) && strings.has_suffix(w.source[n.pos.offset:n.end.offset], "---") {
            _, _ = append(&w.layout.foreign_decl_lines, Line_Run{u32(n.pos.line), u32(n.end.line)})
        }
    }
}

@(private = "file")
is_proc_or_foreign_block_body :: proc(parent: ^ast.Node) -> bool {
    if parent == nil {
        return false
    }
    #partial switch _ in parent.derived {
    case ^ast.Proc_Lit, ^ast.Foreign_Block_Decl:
        return true
    }
    return false
}

// Foreign blocks often sit inside file-scope `when` statements, so any ancestor counts.
in_foreign_block :: proc(w: ^File_Walk) -> bool {
    for ancestor in w.ancestors {
        if _, is_foreign := ancestor.node.derived.(^ast.Foreign_Block_Decl); is_foreign {
            return true
        }
    }
    return false
}

// `message` must outlive the findings.
report :: proc(w: ^File_Walk, rule: Rule, pos: tokenizer.Pos, message: string) {
    _, _ = append(w.findings, walk_finding(w, rule, pos, message))
}

walk_finding :: proc(w: ^File_Walk, rule: Rule, pos: tokenizer.Pos, message: string) -> Finding {
    line, col := source_position(w.source, pos)
    return {
        path = w.path,
        line = line,
        col = col,
        rule = rule,
        message = message,
        decl = enclosing_decl_path(w),
    }
}

@(private = "file")
enclosing_decl_path :: proc(w: ^File_Walk) -> string {
    b := strings.builder_make(w.findings.allocator)
    inside_proc := false
    for ancestor in w.ancestors {
        #partial switch n in ancestor.node.derived {
        case ^ast.Proc_Lit:
            inside_proc = true
        case ^ast.Value_Decl:
            if inside_proc {
                continue
            }
            if strings.builder_len(b) > 0 {
                _, _ = strings.write_byte(&b, '.')
            }
            for name, i in n.names {
                if i > 0 {
                    _, _ = strings.write_byte(&b, ',')
                }
                if ident, is_ident := name.derived.(^ast.Ident); is_ident {
                    _, _ = strings.write_string(&b, ident.name)
                }
            }
        }
    }
    return strings.to_string(b)
}

@(require_results)
finding_at :: proc(path, source: string, offset: u32, rule: Rule, message: string) -> Finding {
    assert(offset < u32(len(source)))
    pos := tokenizer.Pos {
        offset = int(offset),
        line   = 1 + strings.count(source[:offset], "\n"),
    }
    line, col := source_position(source, pos)
    return Finding{path = path, line = line, col = col, rule = rule, message = message}
}

// The tokenizer's column counts bytes, and a finding's counts code points.
source_position :: proc(source: string, pos: tokenizer.Pos) -> (line, col: u32) {
    before := source[:pos.offset]
    line_start := strings.last_index_byte(before, '\n') + 1
    line = u32(pos.line)
    col = u32(1 + utf8.rune_count_in_string(strings.trim_prefix(before[line_start:], BOM)))
    return
}
