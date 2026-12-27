package odx

import "core:fmt"
import "core:odin/ast"
import "core:odin/tokenizer"
import "core:strings"

@(private = "file")
DIGITS :: "0123456789"

@(private = "file", rodata)
UNITS := [?]string {
    "ns",
    "us",
    "ms",
    "s",
    "sec",
    "secs",
    "seconds",
    "minutes",
    "hours",
    "bytes",
    "kib",
    "mib",
    "gib",
}

@(private = "file", rodata)
ABBREVIATIONS := [?]string {
    "arr",
    "asts",
    "cb",
    "cfg",
    "cnt",
    "cur",
    "curr",
    "dest",
    "edtr",
    "fn",
    "func",
    "msg",
    "num",
    "obj",
    "prj",
    "ret",
    "tmp",
    "val",
}

// The message is allocated with the findings' allocator.
check_name :: proc(w: ^File_Walk, name: string, pos: tokenizer.Pos, kind: Name_Kind) {
    check_name_case(w, name, pos, kind)
    if name == "_" || in_foreign_block(w) {
        return
    }
    check_name_qualifier_order(w, name, pos, kind)
    check_name_abbreviation(w, name, pos, kind)
}

@(private = "file")
check_name_case :: proc(w: ^File_Walk, name: string, pos: tokenizer.Pos, kind: Name_Kind) {
    if w.generated {
        return
    }
    want := NAME_CASES[kind]
    cased := name[1:] if len(name) > 1 && name[0] == '_' else name
    if name == "_" || has_case(cased, want) {
        return
    }
    message := fmt.aprintf(
        "%s '%s' isn't %s",
        NAME_KIND_LABELS[kind],
        name,
        CASE_NAMES[want],
        allocator = w.findings.allocator,
    )
    report(w, .Name_Case, pos, message)
}

@(private = "file")
check_name_qualifier_order :: proc(
    w: ^File_Walk,
    name: string,
    pos: tokenizer.Pos,
    kind: Name_Kind,
) {
    first, previous, last: string
    count: u32
    rest := name
    for part in strings.split_iterator(&rest, "_") {
        previous, last = last, strings.trim_right(part, DIGITS)
        if count == 0 {
            first = last
        }
        count += 1
    }
    if count < 2 {
        return
    }
    qualifier: string
    switch {
    case is_listed(first, {"max", "min", "total"}):
        qualifier = first
    case is_listed(last, UNITS[:]) && is_listed(previous, {"max", "min"}):
        qualifier = previous
    case:
        return
    }
    message := fmt.aprintf(
        "%s '%s' should end in '%s'",
        NAME_KIND_LABELS[kind],
        name,
        qualifier,
        allocator = w.findings.allocator,
    )
    report(w, .Name_Qualifier_Order, pos, message)
}

@(private = "file")
check_name_abbreviation :: proc(w: ^File_Walk, name: string, pos: tokenizer.Pos, kind: Name_Kind) {
    rest := name
    for part in strings.split_iterator(&rest, "_") {
        word := strings.trim_right(part, DIGITS)
        singular := strings.trim_suffix(strings.trim_suffix(word, "s"), "S")
        if !is_listed(word, ABBREVIATIONS[:]) && !is_listed(singular, ABBREVIATIONS[:]) {
            continue
        }
        message := fmt.aprintf(
            "%s '%s' abbreviates with '%s'",
            NAME_KIND_LABELS[kind],
            name,
            word,
            allocator = w.findings.allocator,
        )
        report(w, .Name_Abbreviation, pos, message)
        return
    }
}

@(private = "file", require_results)
is_listed :: proc(word: string, list: []string) -> bool {
    for listed in list {
        if strings.equal_fold(word, listed) {
            return true
        }
    }
    return false
}

// Checks a name the parser holds as an expression: an identifier, or `&v` in a by-reference range.
// odx:ignore no-recursion expression trees nest only as deep as the source
check_name_expr :: proc(w: ^File_Walk, expr: ^ast.Expr, kind: Name_Kind) {
    if expr == nil {
        return
    }
    #partial switch e in expr.derived {
    case ^ast.Ident:
        check_name(w, e.name, e.pos, kind)
    case ^ast.Unary_Expr:
        check_name_expr(w, e.expr, kind)
    }
}

check_value_decl_names :: proc(w: ^File_Walk, decl: ^ast.Value_Decl) {
    for name, i in decl.names {
        ident, is_ident := name.derived.(^ast.Ident)
        if !is_ident {
            continue
        }
        value: ^ast.Expr
        if len(decl.values) > 0 {
            value = ast.unparen_expr(decl.values[min(i, len(decl.values) - 1)])
        }
        kind := Name_Kind.Variable
        if !decl.is_mutable {
            kind = constant_kind(value, decl.type != nil) or_continue
        } else if is_composite_literal(value) && len(w.procs) == 0 {
            kind = .Package_Literal
        }
        if kind == .Proc && has_test_attribute(decl) {
            check_name_case(w, ident.name, ident.pos, kind)
        } else {
            check_name(w, ident.name, ident.pos, kind)
        }
    }
}

@(private = "file")
is_composite_literal :: proc(value: ^ast.Expr) -> bool {
    if value == nil {
        return false
    }
    _, is_literal := value.derived.(^ast.Comp_Lit)
    return is_literal
}

// `known` is false for an alias or a call, which gets no case: the declaration alone doesn't say
// what its right side names.
// odx:ignore no-recursion expression trees nest only as deep as the source
@(private = "file", require_results)
constant_kind :: proc(expr: ^ast.Expr, has_type: bool) -> (kind: Name_Kind, known: bool) {
    value := unwrap_expr(expr)
    if value == nil {
        return
    }
    #partial switch v in value.derived {
    case ^ast.Proc_Lit:
        return .Proc, true
    case ^ast.Proc_Group:
        return .Proc_Group, true
    case ^ast.Ident, ^ast.Selector_Expr:
        return .Value_Constant, has_type
    case ^ast.Call_Expr:
        #partial switch _ in ast.unparen_expr(v.expr).derived {
        case ^ast.Ident, ^ast.Selector_Expr:
            return .Value_Constant, has_type
        }
    case ^ast.Ternary_When_Expr:
        // `int when C else i32` is as much an alias as `int` is, so the branches decide.
        then_kind, then_known := constant_kind(v.x, has_type)
        else_kind, else_known := constant_kind(v.y, has_type)
        return then_kind, then_known && else_known && then_kind == else_kind
    }
    return .Type if is_type_expr(value) && !has_type else .Value_Constant, true
}

// Parentheses and tags don't change what an expression is. The parser wraps a directive it has no
// node for, such as `#row_major`, around its operand.
unwrap_expr :: proc(expr: ^ast.Expr) -> ^ast.Expr {
    value := ast.unparen_expr(expr)
    for value != nil {
        tag := value.derived.(^ast.Tag_Expr) or_break
        value = ast.unparen_expr(tag.expr)
    }
    return value
}

is_type_expr :: proc(expr: ^ast.Expr) -> bool {
    #partial switch _ in expr.derived {
    case ^ast.Struct_Type,
         ^ast.Union_Type,
         ^ast.Enum_Type,
         ^ast.Bit_Set_Type,
         ^ast.Bit_Field_Type,
         ^ast.Distinct_Type,
         ^ast.Proc_Type,
         ^ast.Pointer_Type,
         ^ast.Multi_Pointer_Type,
         ^ast.Array_Type,
         ^ast.Dynamic_Array_Type,
         ^ast.Fixed_Capacity_Dynamic_Array_Type,
         ^ast.Map_Type,
         ^ast.Matrix_Type,
         ^ast.Typeid_Type,
         ^ast.Helper_Type,
         ^ast.Relative_Type,
         ^ast.Poly_Type:
        return true
    }
    return false
}

// Without a kind, the list is a struct's or union's parameters, which are parametric with or
// without the `$`.
check_field_names :: proc(w: ^File_Walk, list: ^ast.Field_List, kind: Maybe(Name_Kind) = nil) {
    if list == nil {
        return
    }
    for field in list.list {
        field_kind := kind.? or_else param_kind(field)
        for name in field.names {
            if ident, is_ident := name.derived.(^ast.Ident); is_ident {
                check_name(w, ident.name, ident.pos, field_kind)
            }
        }
    }
}

@(private = "file")
param_kind :: proc(field: ^ast.Field) -> Name_Kind {
    if field.type != nil {
        if _, is_typeid := ast.unparen_expr(field.type).derived.(^ast.Typeid_Type); is_typeid {
            return .Poly_Type
        }
    }
    return .Poly_Value
}

check_poly_name :: proc(w: ^File_Walk, poly: ^ast.Poly_Type, parent: ^ast.Node) {
    check_name_case(w, poly.type.name, poly.type.pos, poly_name_kind(poly, parent))
}

// `.Poly_Type` or `.Poly_Value`, by where the `$` name sits under `parent`.
poly_name_kind :: proc(poly: ^ast.Poly_Type, parent: ^ast.Node) -> Name_Kind {
    kind := Name_Kind.Poly_Type
    is_poly :: proc(expr: ^ast.Expr, poly: ^ast.Poly_Type) -> bool {
        return rawptr(expr) == rawptr(poly)
    }
    if parent != nil {
        #partial switch p in parent.derived {
        case ^ast.Field:
            if !is_poly(p.type, poly) {
                kind = param_kind(p)
            }
        case ^ast.Array_Type:
            if is_poly(p.len, poly) {
                kind = .Poly_Value
            }
        case ^ast.Fixed_Capacity_Dynamic_Array_Type:
            if is_poly(p.capacity, poly) {
                kind = .Poly_Value
            }
        case ^ast.Matrix_Type:
            if is_poly(p.row_count, poly) || is_poly(p.column_count, poly) {
                kind = .Poly_Value
            }
        }
    }
    return kind
}

check_enum_member_names :: proc(w: ^File_Walk, fields: []^ast.Expr) {
    for field in fields {
        member := field
        if with_value, has_value := field.derived.(^ast.Field_Value); has_value {
            member = with_value.field
        }
        check_name_expr(w, member, .Enum_Member)
    }
}

check_range_names :: proc(w: ^File_Walk, values: []^ast.Expr) {
    for value in values {
        check_name_expr(w, value, .Loop_Variable)
    }
}

check_type_switch_names :: proc(w: ^File_Walk, tag: ^ast.Stmt) {
    if tag == nil {
        return
    }
    if binding, is_binding := tag.derived.(^ast.Assign_Stmt); is_binding {
        for name in binding.lhs {
            check_name_expr(w, name, .Type_Switch_Variable)
        }
    }
}

// The finding borrows `path`, and its message is allocated with the findings' allocator.
check_file_name :: proc(findings: ^[dynamic]Finding, path: string) {
    base := path[strings.last_index_byte(path, '/') + 1:]
    if has_case(strings.trim_suffix(base, ".odin"), .Snake) {
        return
    }
    message := fmt.aprintf("file name '%s' isn't snake_case", base, allocator = findings.allocator)
    _, _ = append(
        findings,
        Finding{path = path, line = 1, col = 1, rule = .File_Name, message = message},
    )
}

// The message is allocated with the findings' allocator.
check_package_name :: proc(file: ^Source_File, dir: string) {
    if file.name == "" {
        return
    }
    allocator := file.findings.allocator
    directory := dir[strings.last_index_byte(dir, '/') + 1:]
    message: string
    switch {
    case dir == ".":
        if has_case(file.name, .Snake) {
            return
        }
        message = fmt.aprintf("package '%s' isn't snake_case", file.name, allocator = allocator)
    case !has_case(directory, .Snake):
        message = fmt.aprintf(
            "package '%s' is in directory '%s', which isn't snake_case",
            file.name,
            directory,
            allocator = allocator,
        )
    case file.name != directory &&
         file.name != "main" &&
         !name_joins_directory_path(file.name, dir):
        message = fmt.aprintf(
            "package '%s' differs from its directory '%s'",
            file.name,
            directory,
            allocator = allocator,
        )
    case:
        return
    }
    finding := Finding {
        path    = file.path,
        line    = file.package_line,
        col     = file.package_col,
        rule    = .Package_Name,
        message = message,
    }
    add_file_finding(file, finding)
}

@(require_results)
name_joins_directory_path :: proc(name, dir: string) -> bool {
    if name == "" {
        return false
    }
    for start in 0 ..< len(dir) {
        if start > 0 && dir[start - 1] != '/' {
            continue
        }
        tail := dir[start:]
        if len(tail) != len(name) {
            continue
        }
        joined := true
        for i in 0 ..< len(tail) {
            want := tail[i]
            if want == '/' {
                want = '_'
            }
            if name[i] != want {
                joined = false
                break
            }
        }
        if joined {
            return true
        }
    }
    return false
}

has_generated_header :: proc(source: string) -> bool {
    rest := source
    in_block, saw_generated := false, false
    for line in strings.split_lines_iterator(&rest) {
        text := strings.trim_space(line)
        if !in_block && (len(text) == 0 || strings.has_prefix(text, "#+")) {
            continue
        }
        if !in_block && !strings.has_prefix(text, "//") && !strings.has_prefix(text, "/*") {
            break
        }
        in_block = comment_continues_block(text, in_block)
        body := comment_body(text)
        saw_generated ||= contains_fold(body, "generated")
        if saw_generated &&
           strings.has_suffix(strings.to_lower(body, context.temp_allocator), "do not edit") {
            return true
        }
    }
    return false
}

@(private = "file")
comment_continues_block :: proc(text: string, in_block: bool) -> bool {
    opens := in_block || strings.has_prefix(text, "/*")
    return opens && !strings.contains(text, "*/")
}

@(private = "file")
comment_body :: proc(text: string) -> string {
    body := strings.trim_left(text, "/*# ")
    body = strings.trim_right(body, "*/ ")
    return strings.trim_right(body, ".")
}

@(private = "file")
ends_with_fold :: proc(text, word: string) -> bool {
    return len(text) >= len(word) && strings.equal_fold(text[len(text) - len(word):], word)
}

@(private = "file")
contains_fold :: proc(text, word: string) -> bool {
    for start in 0 ..= len(text) - len(word) {
        if strings.equal_fold(text[start:start + len(word)], word) {
            return true
        }
    }
    return false
}
