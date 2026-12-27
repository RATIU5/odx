package odx

import "base:runtime"
import "core:odin/ast"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"

NO_DECL :: max(u32)
NO_OFFSET :: max(u32)

IR_Decl_Kind :: enum u8 {
    Proc,
    Struct,
    Union,
    Enum,
    Bit_Field,
    Const,
    Var,
    Type_Alias,
    Foreign_Block,
    Proc_Group,
    Other,
}

IR_Privacy :: enum u8 {
    Public,
    Package,
    File,
}

@(private = "file", rodata)
MUTATING_BUILTINS := [?]string {
    "append",
    "clear",
    "resize",
    "reserve",
    "pop",
    "inject_at",
    "assign_at",
    "ordered_remove",
    "unordered_remove",
    "delete_key",
}

@(private = "file", rodata)
COPYING_PREFIXES := [?]string{"clone", "aprint", "tprint", "concatenate", "join"}

IR_Item_Kind :: enum u8 {
    Param,
    Result,
    Call,
    Selector,
    Body_Call,
    Arg,
    Assert,
    Ident,
    Local,
    Defer_Ident,
    Return_Ident,
    Handoff_Ident,
    Context_Allocator,
    Passed_Ident,
    Alias,
    Declared,
    Sent_Ident,
    Named_Arg,
    Branch_Call,
}

IR_Item_Flag :: enum u8 {
    Default,
    Variadic,
    Flagged,
    Statement,
    Deferred,
    In_Condition,
    Overwrites,
}

IR_Decl :: struct {
    name:                string,
    name_offset:         u32,
    start:               u32,
    end:                 u32,
    first_line:          u32,
    last_line:           u32,
    attr_first_line:     u32,
    parent:              u32,
    col:                 u32,
    first_item:          u32,
    item_count:          u32,
    param_count:         u32,
    result_count:        u32,
    body_stmt_count:     u32,
    kind:                IR_Decl_Kind,
    privacy:             IR_Privacy,
    is_test:             bool,
    has_require_results: bool,
    has_other_attribute: bool,
    has_body:            bool,
    is_generic:          bool,
    has_convention:      bool,
    has_directive:       bool,
    is_packed:           bool,
    is_distinct:         bool,
}

IR_Member :: struct {
    name:       string,
    owner:      u32,
    offset:     u32,
    line:       u32,
    type_start: u32,
    type_end:   u32,
    is_using:   bool,
}

IR_Item :: struct {
    name:         string,
    text:         string,
    owner:        u32,
    offset:       u32,
    ident_offset: u32,
    line:         u32,
    proc_depth:   u32,
    arg_count:    u32,
    in_assert:    u32,
    scope_end:    u32,
    block_start:  u32,
    kind:         IR_Item_Kind,
    flags:        bit_set[IR_Item_Flag],
}

IR_Import :: struct {
    name:       string,
    path:       string,
    offset:     u32,
    line:       u32,
    is_foreign: bool,
    aliased:    bool,
}

IR_Comment :: struct {
    line:   u32,
    col:    u32,
    offset: u32,
    end:    u32,
}

IR_Write :: struct {
    field:  u32,
    base:   u32,
    callee: u32,
    direct: bool,
}

IR_Made :: struct {
    name: u32,
    from: u32,
}

IR_Name :: struct {
    offset: u32,
    owner:  u32,
}

IR_Const :: struct {
    name:            string,
    ref:             string,
    name_offset:     u32,
    line:            u32,
    col:             u32,
    is_number:       bool,
    is_file_private: bool,
}

IR_Mention :: struct {
    name:       string,
    owner:      u32,
    offset:     u32,
    is_claimed: bool,
}

IR_Type_Role :: enum u8 {
    Held,
    First_Param,
    Slice_Param,
    Returned,
    Cast,
}

IR_Type_Use :: struct {
    name:      string,
    offset:    u32,
    owner:     u32,
    role:      IR_Type_Role,
    qualified: bool,
    from:      u32,
    to:        u32,
}

IR_Proc :: struct {
    name:            string,
    name_offset:     u32,
    start:           u32,
    end:             u32,
    decl_end:        u32,
    scope_end:       u32,
    decl:            u32,
    line:            u32,
    col:             u32,
    is_file_private: bool,
}

IR_File :: struct {
    source:    string,
    procs:     [dynamic]IR_Proc,
    decls:     [dynamic]IR_Decl,
    members:   [dynamic]IR_Member,
    items:     [dynamic]IR_Item,
    imports:   [dynamic]IR_Import,
    comments:  [dynamic]IR_Comment,
    writes:    [dynamic]IR_Write,
    made:      [dynamic]IR_Made,
    copies:    [dynamic]u32,
    type_uses: [dynamic]IR_Type_Use,
    names:     [dynamic]IR_Name,
    constants: [dynamic]IR_Const,
    mentions:  [dynamic]IR_Mention,
    degraded:  bool,
}

lower_file :: proc(
    file: ^ast.File,
    allocator: runtime.Allocator,
    package_asserts: []string = nil,
) -> (
    ir: IR_File,
) {
    assert(u64(len(file.src)) < u64(NO_OFFSET))
    ir.source = file.src
    ir.degraded = file.syntax_error_count > 0
    ir.decls = make([dynamic]IR_Decl, allocator)
    ir.members = make([dynamic]IR_Member, allocator)
    ir.items = make([dynamic]IR_Item, allocator)
    ir.imports = make([dynamic]IR_Import, allocator)
    ir.comments = make([dynamic]IR_Comment, allocator)
    ir.writes = make([dynamic]IR_Write, allocator)
    ir.made = make([dynamic]IR_Made, allocator)
    ir.copies = make([dynamic]u32, allocator)
    ir.type_uses = make([dynamic]IR_Type_Use, allocator)
    ir.names = make([dynamic]IR_Name, allocator)
    ir.constants = make([dynamic]IR_Const, allocator)
    ir.mentions = make([dynamic]IR_Mention, allocator)
    ir.procs = make([dynamic]IR_Proc, allocator)
    low := Lowering {
        ir           = &ir,
        open         = make([dynamic]^ast.Node, allocator),
        scopes       = make([dynamic]u32, allocator),
        stack        = make([dynamic]^ast.Expr, allocator),
        file_private = is_private_file(file),
        asserts      = assert_scope(file, package_asserts, allocator),
    }
    defer delete(low.asserts.shadowed)
    defer delete(low.open)
    defer delete(low.scopes)
    defer delete(low.stack)
    for stmt in file.decls {
        if stmt != nil {
            lower_stmt(&low, stmt, NO_DECL)
        }
    }
    lower_comments(&ir, file)
    return ir
}

@(require_results)
is_private_file :: proc(file: ^ast.File) -> bool {
    for tag in file.tags {
        rest := strings.trim_space(strings.trim_prefix(tag.text, "#+private"))
        if strings.has_prefix(rest, "file") {
            return true
        }
    }
    return false
}

Lowering :: struct {
    ir:           ^IR_File,
    owner:        u32,
    depth:        u32,
    defers:       u32,
    returns:      u32,
    stmt:         ^ast.Expr,
    asserts:      Assert_Scope,
    assert_call:  ^ast.Node,
    condition:    ^ast.Expr,
    open:         [dynamic]^ast.Node,
    scopes:       [dynamic]u32,
    stack:        [dynamic]^ast.Expr,
    file_private: bool,
}

@(private = "file")
Attribute_Facts :: struct {
    first_line:          u32,
    privacy:             IR_Privacy,
    is_test:             bool,
    has_require_results: bool,
    has_other:           bool,
}

@(private = "file")
FIELD_MODIFIERS :: ast.Field_Flags {
    .Using,
    .No_Alias,
    .C_Vararg,
    .Const,
    .Any_Int,
    .Subtype,
    .Soa_Split,
    .By_Ptr,
    .No_Broadcast,
    .No_Capture,
}

// odx:ignore no-recursion AST lowering follows the source nesting, which the parser bounds
@(private = "file")
lower_stmt :: proc(low: ^Lowering, stmt: ^ast.Stmt, parent: u32) {
    #partial switch n in stmt.derived {
    case ^ast.Package_Decl:
    case ^ast.Value_Decl:
        lower_value_decl(low, n, parent)
    case ^ast.Import_Decl:
        lower_import(low, n)
    case ^ast.Foreign_Import_Decl:
        lower_foreign_import(low, n)
    case ^ast.Foreign_Block_Decl:
        lower_foreign_block(low, n)
    case ^ast.When_Stmt:
        lower_when_condition(low, n, parent)
        for branch in ([]^ast.Stmt{n.body, n.else_stmt}) {
            if branch != nil {
                lower_stmt(low, branch, parent)
            }
        }
    case ^ast.Block_Stmt:
        for inner in n.stmts {
            if inner != nil {
                lower_stmt(low, inner, parent)
            }
        }
    case:
        lower_other(low, stmt, parent)
    }
}

@(private = "file")
lower_when_condition :: proc(low: ^Lowering, n: ^ast.When_Stmt, parent: u32) {
    d := new_decl(n, "", {}, parent)
    d.kind = .Other
    low.owner = add_decl(low.ir, d)
    low.depth = 0
    _, _ = append(&low.open, &n.node)
    walk_node(low, n.cond)
    _ = pop(&low.open)
}

@(private = "file")
lower_other :: proc(low: ^Lowering, stmt: ^ast.Stmt, parent: u32) {
    d := new_decl(stmt, "", {}, parent)
    d.kind = .Other
    low.owner = add_decl(low.ir, d)
    low.depth = 0
    walk_node(low, stmt)
    add_assert(low, stmt)
}

@(private = "file")
add_assert :: proc(low: ^Lowering, stmt: ^ast.Stmt) {
    expr_stmt, is_expr_stmt := stmt.derived.(^ast.Expr_Stmt)
    if !is_expr_stmt || expr_stmt.expr == nil {
        return
    }
    call, is_call := expr_stmt.expr.derived.(^ast.Call_Expr)
    if !is_call || call.expr == nil || len(call.args) == 0 {
        return
    }
    if assert_callee_kind(low.asserts, call.expr) == .Static {
        add_item(low, .Assert, call.args[0], "", text_of(low.ir.source, call.args[0]))
    }
}

// odx:ignore no-recursion AST lowering follows the source nesting, which the parser bounds
@(private = "file")
lower_foreign_block :: proc(low: ^Lowering, n: ^ast.Foreign_Block_Decl) {
    source := low.ir.source
    d := new_decl(n, text_of(source, n.foreign_library), read_attributes(n.attributes[:]), NO_DECL)
    d.kind = .Foreign_Block
    index := add_decl(low.ir, d)
    block := as_block(n.body)
    if block == nil {
        return
    }
    for stmt in block.stmts {
        if stmt != nil {
            lower_stmt(low, stmt, index)
        }
    }
}

@(private = "file")
lower_value_decl :: proc(low: ^Lowering, n: ^ast.Value_Decl, parent: u32) {
    source := low.ir.source
    attrs := read_attributes(n.attributes[:])
    paired := len(n.values) == len(n.names)
    add_constants(low, n)
    for name, i in n.names {
        value: ^ast.Expr
        if paired {
            value = n.values[i]
        }
        inner := unwrap_distinct(value)
        d := new_decl(n, text_of(source, name), attrs, parent)
        d.name_offset = u32(name.pos.offset)
        d.kind = classify_value(value, inner, n.is_mutable)
        d.is_distinct = inner != value
        if d.kind == .Struct {
            struct_type := inner.derived.(^ast.Struct_Type)
            d.is_packed = struct_type.is_packed
            d.is_generic = struct_type.poly_params != nil
        }
        _, col := source_position(source, name.pos)
        d.col = u32(col)
        d.first_item = u32(len(low.ir.items))
        low.owner = add_decl(low.ir, d)
        low.depth = 0
        if lit := as_proc_lit(value); lit != nil {
            add_proc(low, n, u32(i))
            lower_proc_decl(low, lit)
        } else {
            walk_node(low, n.type)
            lower_members(low, inner)
            if d.kind != .Var && d.kind != .Proc_Group {
                add_held_types(low, inner)
            }
            if paired {
                walk_node(low, value)
            } else if i == 0 {
                for v in n.values {
                    walk_node(low, v)
                }
            }
        }
        low.ir.decls[low.owner].item_count = u32(len(low.ir.items)) - d.first_item
    }
}

@(private = "file")
add_proc :: proc(low: ^Lowering, n: ^ast.Value_Decl, i: u32) {
    if n.is_mutable || len(n.values) != len(n.names) {
        return
    }
    lit := as_proc_lit(n.values[i])
    if lit == nil || lit.body == nil {
        return
    }
    name := n.names[i]
    line, col := source_position(low.ir.source, name.pos)
    local := in_body(low) && len(low.scopes) > 0
    _, _ = append(
        &low.ir.procs,
        IR_Proc {
            name = text_of(low.ir.source, name),
            name_offset = u32(name.pos.offset),
            start = u32(lit.pos.offset),
            end = u32(lit.end.offset),
            decl_end = u32(n.end.offset),
            scope_end = low.scopes[len(low.scopes) - 1] if local else NO_OFFSET,
            decl = low.owner,
            line = u32(line),
            col = u32(col),
            is_file_private = low.file_private ||
            read_attributes(n.attributes[:]).privacy == .File,
        },
    )
}

@(private = "file")
lower_proc_decl :: proc(low: ^Lowering, lit: ^ast.Proc_Lit) {
    d := &low.ir.decls[low.owner]
    d.has_body = lit.body != nil
    if signature := lit.type; signature != nil {
        d.is_generic = signature.generic
        d.has_convention = signature.calling_convention != nil
        d.has_directive = signature.tags != {}
    }
    d.has_directive |= lit.inlining != .None || lit.tailing != .None || lit.tags != {}
    block := as_block(lit.body)
    if block != nil {
        d.body_stmt_count = u32(len(block.stmts))
    }
    d.param_count, d.result_count = add_signature(low, lit.type)
    add_signature_types(low, lit.type)
    add_made_results(low, lit.type)
    walk_node(low, lit.type)
    walk_node(low, lit.body)
    if block != nil && len(block.stmts) > 0 && block.stmts[0] != nil {
        add_body_call(low, block.stmts[0])
    }
    for clause in lit.where_clauses {
        walk_node(low, clause)
    }
}

@(private = "file")
add_body_call :: proc(low: ^Lowering, stmt: ^ast.Stmt) {
    expr: ^ast.Expr
    #partial switch s in stmt.derived {
    case ^ast.Expr_Stmt:
        expr = s.expr
    case ^ast.Return_Stmt:
        if len(s.results) == 1 {
            expr = s.results[0]
        }
    }
    if expr == nil {
        return
    }
    call, is_call := expr.derived.(^ast.Call_Expr)
    if !is_call || call.ellipsis.kind != .Invalid || call.inlining != .None {
        return
    }
    source := low.ir.source
    add_item(low, .Body_Call, call, text_of(source, call.expr), "", u32(len(call.args)))
    for arg in call.args {
        add_item(low, .Arg, arg, text_of(source, arg), "")
    }
}

@(private = "file")
unwrap_distinct :: proc(value: ^ast.Expr) -> ^ast.Expr {
    if value == nil {
        return nil
    }
    if wrapper, is_distinct := value.derived.(^ast.Distinct_Type);
       is_distinct && wrapper.type != nil {
        return wrapper.type
    }
    return value
}

@(private = "file")
classify_value :: proc(value, inner: ^ast.Expr, is_mutable: bool) -> IR_Decl_Kind {
    if is_mutable {
        return .Var
    }
    if value == nil {
        return .Const
    }
    #partial switch _ in inner.derived {
    case ^ast.Proc_Lit:
        return .Proc
    case ^ast.Struct_Type:
        return .Struct
    case ^ast.Union_Type:
        return .Union
    case ^ast.Enum_Type:
        return .Enum
    case ^ast.Bit_Field_Type:
        return .Bit_Field
    case ^ast.Proc_Group:
        return .Proc_Group
    case ^ast.Array_Type,
         ^ast.Dynamic_Array_Type,
         ^ast.Pointer_Type,
         ^ast.Multi_Pointer_Type,
         ^ast.Map_Type,
         ^ast.Bit_Set_Type,
         ^ast.Matrix_Type,
         ^ast.Proc_Type,
         ^ast.Helper_Type,
         ^ast.Typeid_Type,
         ^ast.Relative_Type:
        return .Type_Alias
    }
    return .Type_Alias if inner != value else .Const
}

@(private = "file")
read_attributes :: proc(attributes: []^ast.Attribute) -> (facts: Attribute_Facts) {
    facts.first_line = max(u32)
    for attribute in attributes {
        if attribute == nil {
            continue
        }
        facts.first_line = min(facts.first_line, u32(attribute.pos.line))
        for elem in attribute.elems {
            read_attribute_elem(&facts, elem)
        }
    }
    if facts.first_line == max(u32) {
        facts.first_line = 0
    }
    return facts
}

@(private = "file")
read_attribute_elem :: proc(facts: ^Attribute_Facts, elem: ^ast.Expr) {
    if elem == nil {
        return
    }
    name, value: string
    #partial switch e in elem.derived {
    case ^ast.Ident:
        name = e.name
    case ^ast.Field_Value:
        if ident := as_ident(e.field); ident != nil {
            name = ident.name
        }
        if literal := as_basic_lit(e.value); literal != nil {
            value = literal.tok.text
        }
    }
    switch name {
    case "private":
        facts.privacy = .File if value == `"file"` else .Package
    case "test":
        facts.is_test = true
    case "require_results":
        facts.has_require_results = true
    case:
        facts.has_other = true
    }
}

@(private = "file")
new_decl :: proc(node: ^ast.Node, name: string, attrs: Attribute_Facts, parent: u32) -> IR_Decl {
    first_line := u32(node.pos.line)
    return IR_Decl {
        name = name,
        start = u32(node.pos.offset),
        end = u32(node.end.offset),
        first_line = first_line,
        last_line = u32(node.end.line),
        attr_first_line = attrs.first_line if attrs.first_line != 0 else first_line,
        parent = parent,
        privacy = attrs.privacy,
        is_test = attrs.is_test,
        has_require_results = attrs.has_require_results,
        has_other_attribute = attrs.has_other,
    }
}

@(private = "file")
add_decl :: proc(ir: ^IR_File, d: IR_Decl) -> u32 {
    assert(u64(len(ir.decls)) < u64(NO_DECL))
    _, _ = append(&ir.decls, d)
    return u32(len(ir.decls) - 1)
}

@(private = "file")
lower_members :: proc(low: ^Lowering, expr: ^ast.Expr) {
    if expr == nil {
        return
    }
    #partial switch t in expr.derived {
    case ^ast.Struct_Type:
        if t.fields != nil {
            for field in t.fields.list {
                add_field_members(low, field)
            }
        }
    case ^ast.Union_Type:
        for variant in t.variants {
            add_member(low, variant, "", variant, false)
        }
    case ^ast.Enum_Type:
        for value in t.fields {
            add_enum_member(low, value)
        }
    case ^ast.Proc_Group:
        for member in t.args {
            add_member(low, member, text_of(low.ir.source, member), nil, false)
        }
    case ^ast.Bit_Field_Type:
        for field in t.fields {
            if field != nil {
                add_member(low, field, text_of(low.ir.source, field.name), field.type, false)
            }
        }
    }
}

@(private = "file")
add_field_members :: proc(low: ^Lowering, field: ^ast.Field) {
    if field == nil {
        return
    }
    is_using := .Using in field.flags
    if len(field.names) == 0 {
        add_member(low, field, "", field.type, is_using)
    }
    for name in field.names {
        add_member(low, name, text_of(low.ir.source, name), field.type, is_using)
    }
}

@(private = "file")
add_enum_member :: proc(low: ^Lowering, value: ^ast.Expr) {
    if value == nil {
        return
    }
    target := value
    if pair, is_pair := value.derived.(^ast.Field_Value); is_pair && pair.field != nil {
        target = pair.field
    }
    add_member(low, value, text_of(low.ir.source, target), nil, false)
}

@(private = "file")
add_member :: proc(low: ^Lowering, at: ^ast.Node, name: string, type: ^ast.Expr, is_using: bool) {
    if at == nil {
        return
    }
    start, end := i64(at.pos.offset), i64(at.pos.offset)
    if type != nil {
        start, end = clamp_range(low.ir.source, i64(type.pos.offset), i64(type.end.offset))
    }
    _, _ = append(
        &low.ir.members,
        IR_Member {
            name = name,
            owner = low.owner,
            offset = u32(at.pos.offset),
            line = u32(at.pos.line),
            type_start = u32(start),
            type_end = u32(end),
            is_using = is_using,
        },
    )
}

@(private = "file")
walk_node :: proc(low: ^Lowering, node: ^ast.Node) {
    visitor := ast.Visitor {
        visit = visit_item,
        data  = low,
    }
    ast.walk(&visitor, node)
}

@(private = "file")
close_item :: proc(low: ^Lowering) {
    closed := pop(&low.open)
    #partial switch _ in closed.derived {
    case ^ast.Proc_Lit:
        low.depth -= 1
    case ^ast.Defer_Stmt:
        low.defers -= 1
    case ^ast.Return_Stmt:
        low.returns -= 1
    case ^ast.Block_Stmt:
        if !is_when_body(low.open[:]) {
            pop(&low.scopes)
        }
    case ^ast.Case_Clause:
        pop(&low.scopes)
    }
    if closed == low.assert_call {
        low.assert_call = nil
    }
}

@(private = "file")
visit_call :: proc(low: ^Lowering, node: ^ast.Node, n: ^ast.Call_Expr) {
    source := low.ir.source
    flags: bit_set[IR_Item_Flag]
    if node == low.stmt {
        flags += {.Statement}
    }
    if low.defers > 0 {
        flags += {.Deferred}
    }
    text := text_of(source, node) if low.assert_call != nil else ""
    add_item(low, .Call, node, text_of(source, n.expr), text, u32(len(n.args)), flags)
    is_first := low.assert_call == nil && len(n.args) > 0
    if is_first && assert_callee_kind(low.asserts, n.expr) == .Assert {
        low.assert_call = node
        low.condition = n.args[0]
        add_branch_tests(low, n.args[0])
    }
    add_named_args(low, n.args)
    add_call_handoffs(low, n)
    add_builtin_write(low, n)
    add_cast_type(low, n.expr)
}

@(private = "file")
open_block :: proc(low: ^Lowering, n: ^ast.Block_Stmt) {
    if !is_when_body(low.open[:len(low.open) - 1]) {
        _, _ = append(&low.scopes, u32(n.end.offset))
    }
}

@(private = "file")
visit_item :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    low := (^Lowering)(v.data)
    if node == nil {
        close_item(low)
        return nil
    }
    _, _ = append(&low.open, node)
    source := low.ir.source
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        low.depth += 1
        add_signature(low, n.type)
        add_made_results(low, n.type)
        add_first_param_type(low, n.type, u32(n.pos.offset), u32(n.end.offset))
    case ^ast.Defer_Stmt:
        low.defers += 1
    case ^ast.Return_Stmt:
        low.returns += 1
    case ^ast.Block_Stmt:
        open_block(low, n)
    case ^ast.Case_Clause:
        _, _ = append(&low.scopes, u32(n.end.offset))
    case ^ast.Value_Decl:
        if in_body(low) {
            add_declared(low, n)
        } else {
            add_constants(low, n)
        }
        for i in 0 ..< u32(len(n.names)) {
            add_proc(low, n, i)
        }
    case ^ast.Range_Stmt:
        add_range_declared(low, n)
        add_made_range(low, n)
    case ^ast.Type_Cast:
        add_cast_type(low, n.type)
    case ^ast.Assign_Stmt:
        for target in n.lhs {
            add_write(low, target, NO_OFFSET)
        }
        if n.op.kind == .Eq && !assigns_to_blank(n) {
            add_handoffs(low, n.rhs)
            add_key_handoffs(low, n)
        }
        if n.op.kind == .Eq {
            add_assigned(low, n)
        }
        if n.op.kind == .Eq && sets_context_allocator(n) {
            add_item(low, .Context_Allocator, node, "", text_of(source, n.rhs[0]))
        }
    case ^ast.Expr_Stmt:
        low.stmt = n.expr
    case ^ast.Call_Expr:
        visit_call(low, node, n)
    case ^ast.Ident:
        add_name(low, n)
        add_mention(low, n)
        if low.assert_call != nil {
            add_item(low, .Ident, node, n.name, "")
        }
        if low.defers > 0 && !is_selected_field(low, n) {
            add_deferred(low, n)
        } else if low.returns > 0 && !is_selected_field(low, n) {
            add_returned(low, n)
        }
    case ^ast.Selector_Expr:
        name := n.field.name if n.field != nil else ""
        add_item(low, .Selector, node, name, text_of(source, n.expr))
    }
    return v
}

@(private = "file")
add_constants :: proc(low: ^Lowering, n: ^ast.Value_Decl) {
    if n.is_mutable {
        return
    }
    for target, i in n.names {
        ident := as_ident(target)
        if ident == nil || ident.name == "_" || i >= len(n.values) {
            continue
        }
        c := IR_Const {
            name            = ident.name,
            name_offset     = u32(ident.pos.offset),
            is_file_private = low.file_private || read_attributes(n.attributes[:]).privacy == .File,
        }
        c.line, c.col = source_position(low.ir.source, ident.pos)
        c.is_number, c.ref = classify_number(n.values[i])
        _, _ = append(&low.ir.constants, c)
    }
}

@(private = "file", require_results)
classify_number :: proc(value: ^ast.Expr) -> (is_number: bool, ref: string) {
    for e := value; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Basic_Lit:
            #partial switch v.tok.kind {
            case .Integer:
                return true, ""
            }
            return false, ""
        case ^ast.Ident:
            return false, v.name
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Type_Cast:
            e = v.expr
        case ^ast.Auto_Cast:
            e = v.expr
        case ^ast.Ternary_If_Expr:
            e = v.x
        case ^ast.Ternary_When_Expr:
            e = v.x
        case ^ast.Unary_Expr:
            #partial switch v.op.kind {
            case .Add, .Sub, .Xor:
                e = v.expr
            case:
                return false, ""
            }
        case ^ast.Binary_Expr:
            #partial switch v.op.kind {
            case .Cmp_Eq, .Not_Eq, .Lt, .Gt, .Lt_Eq, .Gt_Eq, .Cmp_And, .Cmp_Or, .In, .Not_In:
                return false, ""
            }
            e = v.left
            if _, literal := v.right.derived.(^ast.Basic_Lit); literal {
                e = v.right
            } else if _, imported := v.left.derived.(^ast.Selector_Expr); imported {
                e = v.right
            }
        case ^ast.Call_Expr:
            switch callee_name(v.expr) {
            case "len":
                if len(v.args) == 1 && is_string_literal(v.args[0]) {
                    return false, ""
                }
                return true, ""
            case "cap", "size_of", "align_of", "offset_of", "min", "max", "abs", "clamp":
                return true, ""
            }
            directive, is_directive := v.expr.derived.(^ast.Basic_Directive)
            if is_directive && directive.name == "config" && len(v.args) == 2 {
                e = v.args[1]
            } else if len(v.args) == 1 {
                e = v.args[0]
            } else {
                return false, ""
            }
        case:
            return false, ""
        }
    }
    return false, ""
}

@(private = "file")
add_mention :: proc(low: ^Lowering, ident: ^ast.Ident) {
    if is_selected_field(low, ident) || is_member_name(low, ident) {
        return
    }
    assert(len(low.open) > 0)
    conditioned, claimed := false, false
    limit_operand := is_limit_operand(low)
    #reverse for node, i in low.open[:len(low.open) - 1] {
        child := low.open[i + 1]
        #partial switch p in node.derived {
        case ^ast.If_Stmt:
            conditioned |= child == p.cond
        case ^ast.When_Stmt:
            conditioned |= child == p.cond
        case ^ast.For_Stmt:
            conditioned |= child == p.cond
        case ^ast.Ternary_If_Expr:
            conditioned |= child == p.cond
        case ^ast.Ternary_When_Expr:
            conditioned |= child == p.cond
        case ^ast.Range_Stmt:
            conditioned |= child == p.expr && is_range(p.expr)
        case ^ast.Unroll_Range_Stmt:
            conditioned |= child == p.expr && is_range(p.expr)
        case ^ast.Call_Expr:
            claimed |= child != p.expr && assert_callee_kind(low.asserts, p.expr) != .None
        }
    }
    conditioned &&= limit_operand
    if conditioned || claimed {
        _, _ = append(
            &low.ir.mentions,
            IR_Mention{ident.name, low.owner, u32(ident.pos.offset), claimed},
        )
    }
}

@(private = "file", require_results)
is_string_literal :: proc(expr: ^ast.Expr) -> bool {
    lit, is_lit := expr.derived.(^ast.Basic_Lit)
    return is_lit && lit.tok.kind == .String
}

@(private = "file", require_results)
is_limit_operand :: proc(low: ^Lowering) -> bool {
    assert(len(low.open) > 0)
    #reverse for node in low.open[:len(low.open) - 1] {
        #partial switch p in node.derived {
        case ^ast.Paren_Expr, ^ast.Type_Cast:
        case ^ast.Call_Expr:
            if !wraps_a_limit(p) {
                return false
            }
        case ^ast.Binary_Expr:
            #partial switch p.op.kind {
            case .Lt, .Gt, .Lt_Eq, .Gt_Eq, .Range_Half, .Range_Full:
                return true
            }
            return false
        case:
            return false
        }
    }
    return false
}

@(private = "file", require_results)
wraps_a_limit :: proc(call: ^ast.Call_Expr) -> bool {
    switch callee_name(call.expr) {
    case "min", "max", "clamp", "abs":
        return true
    }
    return is_number_type(callee_name(call.expr))
}

@(private = "file", require_results)
is_member_name :: proc(low: ^Lowering, ident: ^ast.Ident) -> bool {
    if len(low.open) < 2 {
        return false
    }
    #partial switch p in low.open[len(low.open) - 2].derived {
    case ^ast.Implicit_Selector_Expr:
        return true
    case ^ast.Field_Value:
        return p.field == ident
    }
    return false
}

@(private = "file", require_results)
is_range :: proc(expr: ^ast.Expr) -> bool {
    if expr == nil {
        return false
    }
    binary, is_binary := expr.derived.(^ast.Binary_Expr)
    return is_binary && (binary.op.kind == .Range_Half || binary.op.kind == .Range_Full)
}

@(private = "file", require_results)
in_body :: proc(low: ^Lowering) -> bool {
    return low.depth > 0 || low.ir.decls[low.owner].has_body
}

@(private = "file", require_results)
is_selected_field :: proc(low: ^Lowering, ident: ^ast.Ident) -> bool {
    if len(low.open) < 2 {
        return false
    }
    selector, is_selector := low.open[len(low.open) - 2].derived.(^ast.Selector_Expr)
    return is_selector && selector.field == ident
}

@(private = "file", require_results)
sets_context_allocator :: proc(n: ^ast.Assign_Stmt) -> bool {
    if len(n.lhs) != 1 || len(n.rhs) != 1 {
        return false
    }
    selector, is_selector := n.lhs[0].derived.(^ast.Selector_Expr)
    if !is_selector || selector.field == nil {
        return false
    }
    base, is_implicit := selector.expr.derived.(^ast.Implicit)
    return is_implicit && base.tok.kind == .Context && selector.field.name == "allocator"
}

@(private = "file", require_results)
assigns_to_blank :: proc(n: ^ast.Assign_Stmt) -> bool {
    for target in n.lhs {
        ident := as_ident(target)
        if ident == nil || ident.name != "_" {
            return false
        }
    }
    return true
}

@(private = "file", require_results)
hands_off_args :: proc(call: ^ast.Call_Expr) -> bool {
    callee := as_ident(call.expr)
    if callee == nil || len(call.args) < 2 {
        return false
    }
    return(
        callee.name == "append" ||
        callee.name == "inject_at" ||
        callee.name == "assign_at" ||
        callee.name == "map_insert" \
    )
}

@(require_results)
copied_value :: proc(call: ^ast.Call_Expr) -> ^ast.Expr {
    name := callee_name(call.expr)
    if name != "copy" && name != "copy_non_overlapping" || len(call.args) < 2 {
        return nil
    }
    #partial switch source in call.args[1].derived {
    case ^ast.Comp_Lit:
        return call.args[1]
    case ^ast.Unary_Expr:
        if source.op.kind == .And && as_ident(source.expr) != nil {
            return source.expr
        }
    }
    return nil
}

@(private = "file")
add_sent :: proc(low: ^Lowering, call: ^ast.Call_Expr) {
    flags: bit_set[IR_Item_Flag] = {.Deferred} if low.defers > 0 else {}
    for arg, i in call.args {
        value, label := arg, ""
        if pair, named := arg.derived.(^ast.Field_Value); named {
            value, label = pair.value, text_of(low.ir.source, pair.field)
        }
        if taken, is_taken := value.derived.(^ast.Unary_Expr); is_taken && taken.op.kind == .And {
            if ident := as_ident(taken.expr); ident != nil {
                add_item(low, .Sent_Ident, call, ident.name, label, u32(i), flags)
            }
        }
        clear(&low.stack)
        _, _ = append(&low.stack, value)
        for len(low.stack) > 0 {
            e := pop(&low.stack)
            if e == nil {
                continue
            }
            if ident := push_parts(&low.stack, e); ident != nil {
                add_item(low, .Sent_Ident, call, ident.name, label, u32(i), flags)
            }
        }
    }
}

@(private = "file")
add_key_handoffs :: proc(low: ^Lowering, n: ^ast.Assign_Stmt) {
    for target in n.lhs {
        if target == nil {
            continue
        }
        if index, is_index := target.derived.(^ast.Index_Expr); is_index {
            add_handoffs(low, {index.index})
        }
    }
}

@(private = "file")
add_call_handoffs :: proc(low: ^Lowering, call: ^ast.Call_Expr) {
    add_sent(low, call)
    if value := copied_value(call); value != nil {
        add_handoffs(low, {value})
    }
    if hands_off_args(call) {
        add_handoffs(
            low,
            call.args[1:len(call.args) - (1 if call.ellipsis.kind != .Invalid else 0)],
        )
    }
    callee := as_ident(call.expr)
    if callee != nil && callee.name == "rawptr" {
        add_handoffs(low, call.args)
    }
}

@(require_results)
copies :: proc(call: ^ast.Call_Expr) -> bool {
    name := callee_name(call.expr)
    for prefix in COPYING_PREFIXES {
        if strings.has_prefix(name, prefix) {
            return true
        }
    }
    return false
}

@(require_results)
callee_name :: proc(callee: ^ast.Expr) -> string {
    if selector, is_selector := callee.derived.(^ast.Selector_Expr); is_selector {
        return selector.field.name if selector.field != nil else ""
    }
    ident := as_ident(callee)
    return ident.name if ident != nil else ""
}

@(require_results)
unwrap_call :: proc(expr: ^ast.Expr) -> ^ast.Call_Expr {
    for e := expr; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Or_Return_Expr:
            e = v.expr
        case ^ast.Or_Else_Expr:
            e = v.x
        case ^ast.Call_Expr:
            return v
        case:
            return nil
        }
    }
    return nil
}

@(private = "file")
add_declared :: proc(low: ^Lowering, n: ^ast.Value_Decl) {
    for target in n.names {
        if ident := as_ident(target); ident != nil && ident.name != "_" {
            add_item(low, .Declared, ident, ident.name, "")
            low.ir.items[len(low.ir.items) - 1].offset = u32(n.end.offset)
        }
    }
    if n.is_mutable {
        add_locals(low, n)
        add_made_locals(low, n)
    }
}

@(private = "file")
add_range_declared :: proc(low: ^Lowering, n: ^ast.Range_Stmt) {
    if n.body == nil {
        return
    }
    for value in n.vals {
        ident := as_ident(value)
        if ident != nil && ident.name != "_" {
            add_item(low, .Declared, ident, ident.name, "")
            low.ir.items[len(low.ir.items) - 1].scope_end = u32(n.body.end.offset)
        }
    }
}

@(private = "file")
add_locals :: proc(low: ^Lowering, n: ^ast.Value_Decl) {
    add_handoffs(low, n.values)
    for target, i in n.names {
        ident := as_ident(target)
        if ident == nil || ident.name == "_" || i >= len(n.values) {
            continue
        }
        if len(n.values) != len(n.names) && i > 0 {
            continue
        }
        source := low.ir.source
        call := unwrap_call(n.values[i])
        if call == nil {
            if is_name(n.values[i]) {
                add_item(low, .Alias, n.values[i], ident.name, text_of(source, n.values[i]))
            }
            continue
        }
        add_local(low, ident.name, call)
    }
}

add_local :: proc(
    low: ^Lowering,
    name: string,
    call: ^ast.Call_Expr,
    flags: bit_set[IR_Item_Flag] = {},
) {
    source := low.ir.source
    add_item(low, .Local, call, name, text_of(source, call.expr), u32(len(call.args)), flags)
    for arg in call.args {
        if pair, named := arg.derived.(^ast.Field_Value); named {
            add_item(low, .Arg, arg, text_of(source, pair.field), text_of(source, pair.value))
        } else {
            add_item(low, .Arg, arg, "", text_of(source, arg))
        }
    }
}

@(private = "file", require_results)
is_name :: proc(expr: ^ast.Expr) -> bool {
    _, is_selector := expr.derived.(^ast.Selector_Expr)
    return is_selector || as_ident(expr) != nil
}

@(private = "file")
add_handoffs :: proc(low: ^Lowering, exprs: []^ast.Expr) {
    clear(&low.stack)
    _, _ = append(&low.stack, ..exprs)
    for len(low.stack) > 0 {
        e := pop(&low.stack)
        if e == nil {
            continue
        }
        if call, is_call := e.derived.(^ast.Call_Expr); is_call {
            add_passed(low, call)
        } else if ident := push_parts(&low.stack, e); ident != nil {
            add_item(low, .Handoff_Ident, ident, ident.name, "")
        }
    }
}

@(private = "file")
add_passed :: proc(low: ^Lowering, keeper: ^ast.Call_Expr) {
    base := len(low.stack)
    _, _ = append(&low.stack, keeper)
    for len(low.stack) > base {
        e := pop(&low.stack)
        if e == nil {
            continue
        }
        if call, is_call := e.derived.(^ast.Call_Expr); is_call {
            if !measures(call) && !copies(call) {
                _, _ = append(&low.stack, ..call.args)
            }
        } else if ident := push_parts(&low.stack, e); ident != nil {
            add_item(low, .Passed_Ident, keeper, ident.name, "")
        }
    }
}

@(private = "file")
add_builtin_write :: proc(low: ^Lowering, call: ^ast.Call_Expr) {
    name := callee_name(call.expr)
    deletes := name == "delete"
    if len(call.args) == 0 || !deletes && !slice.contains(MUTATING_BUILTINS[:], name) {
        return
    }
    target := call.args[0]
    if pair, named := target.derived.(^ast.Field_Value); named {
        target = pair.value
    }
    if !deletes {
        address, is_unary := target.derived.(^ast.Unary_Expr)
        if !is_unary || address.op.kind != .And {
            return
        }
        target = address.expr
    }
    add_write(low, target, named_ident_offset(call))
}

@(private = "file")
add_write :: proc(low: ^Lowering, target: ^ast.Expr, callee: u32) {
    for e := target; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Index_Expr:
            e = v.expr
        case ^ast.Matrix_Index_Expr:
            e = v.expr
        case ^ast.Selector_Expr:
            if v.field != nil {
                direct := as_ident(v.expr) != nil
                write := IR_Write{u32(v.field.pos.offset), base_offset(v.expr), callee, direct}
                _, _ = append(&low.ir.writes, write)
            }
            return
        case:
            return
        }
    }
}

@(private = "file", require_results)
base_offset :: proc(expr: ^ast.Expr) -> u32 {
    for e := expr; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Ident:
            return u32(v.pos.offset)
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Selector_Expr:
            e = v.expr
        case ^ast.Index_Expr:
            e = v.expr
        case ^ast.Matrix_Index_Expr:
            e = v.expr
        case ^ast.Slice_Expr:
            e = v.expr
        case ^ast.Deref_Expr:
            e = v.expr
        case:
            return NO_OFFSET
        }
    }
    return NO_OFFSET
}

@(private = "file")
add_made_results :: proc(low: ^Lowering, signature: ^ast.Proc_Type) {
    if signature == nil || signature.results == nil {
        return
    }
    for field in signature.results.list {
        if field == nil || is_pointer_type(field.type) {
            continue
        }
        for name in field.names {
            ident := as_ident(name)
            if ident == nil || field.type == nil || ident.pos.offset == field.type.pos.offset {
                continue
            }
            _, _ = append(&low.ir.made, IR_Made{u32(ident.pos.offset), NO_OFFSET})
        }
    }
}

@(private = "file")
add_made_locals :: proc(low: ^Lowering, n: ^ast.Value_Decl) {
    for target, i in n.names {
        ident := as_ident(target)
        if ident == nil || ident.name == "_" {
            continue
        }
        name := u32(ident.pos.offset)
        if len(n.values) > 0 {
            _, _ = append(&low.ir.copies, name)
        }
        if len(n.values) == 0 {
            if n.type != nil && !is_pointer_type(n.type) {
                _, _ = append(&low.ir.made, IR_Made{name, NO_OFFSET})
            }
        } else if i < len(n.values) && (len(n.values) == len(n.names) || i == 0) {
            add_made_value(low, name, n.values[i])
        }
    }
}

@(private = "file")
add_made_value :: proc(low: ^Lowering, name: u32, value: ^ast.Expr) {
    for e := value; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Or_Return_Expr:
            e = v.expr
        case ^ast.Or_Else_Expr:
            e = v.x
        case ^ast.Comp_Lit:
            _, _ = append(&low.ir.made, IR_Made{name, NO_OFFSET})
            return
        case ^ast.Call_Expr:
            callee := callee_name(v.expr)
            if callee == "new" || callee == "new_clone" || callee == "make" {
                _, _ = append(&low.ir.made, IR_Made{name, NO_OFFSET})
            }
            return
        case ^ast.Unary_Expr:
            if v.op.kind != .And || v.expr == nil {
                return
            }
            if _, literal := v.expr.derived.(^ast.Comp_Lit); literal {
                _, _ = append(&low.ir.made, IR_Made{name, NO_OFFSET})
            } else if from := base_offset(v.expr); from != NO_OFFSET {
                _, _ = append(&low.ir.made, IR_Made{name, from})
            }
            return
        case:
            return
        }
    }
}

@(private = "file")
add_made_range :: proc(low: ^Lowering, n: ^ast.Range_Stmt) {
    from := base_offset(n.expr)
    if from == NO_OFFSET {
        return
    }
    for value in n.vals {
        if value == nil {
            continue
        }
        address, is_unary := value.derived.(^ast.Unary_Expr)
        if !is_unary || address.op.kind != .And {
            continue
        }
        if ident := as_ident(address.expr); ident != nil {
            _, _ = append(&low.ir.made, IR_Made{u32(ident.pos.offset), from})
        }
    }
}

@(private = "file", require_results)
is_pointer_type :: proc(type: ^ast.Expr) -> bool {
    if type == nil {
        return false
    }
    #partial switch _ in type.derived {
    case ^ast.Pointer_Type, ^ast.Multi_Pointer_Type:
        return true
    }
    return false
}

@(private = "file")
add_signature_types :: proc(low: ^Lowering, signature: ^ast.Proc_Type) {
    if signature == nil {
        return
    }
    add_first_param_type(low, signature, 0, 0)
    if results := signature.results; results != nil {
        for field in results.list {
            if field != nil && field.type != nil {
                add_type_use(low, strip_pointer(field.type), .Returned)
            }
        }
    }
}

@(private = "file")
add_first_param_type :: proc(low: ^Lowering, signature: ^ast.Proc_Type, from, to: u32) {
    if signature == nil || signature.params == nil || len(signature.params.list) == 0 {
        return
    }
    first := signature.params.list[0]
    if first == nil || first.type == nil || is_polymorphic_name(first) {
        return
    }
    type := strip_pointer(first.type)
    role := IR_Type_Role.First_Param
    #partial switch t in type.derived {
    case ^ast.Array_Type:
        if t.len == nil {
            type, role = strip_pointer(t.elem), .Slice_Param
        }
    case ^ast.Dynamic_Array_Type:
        type, role = strip_pointer(t.elem), .Slice_Param
    }
    add_type_use(low, type, role, from, to)
}

@(private = "file", require_results)
is_polymorphic_name :: proc(field: ^ast.Field) -> bool {
    if len(field.names) == 0 || field.names[0] == nil {
        return false
    }
    _, polymorphic := field.names[0].derived.(^ast.Poly_Type)
    return polymorphic
}

@(private = "file", require_results)
strip_pointer :: proc(type: ^ast.Expr) -> ^ast.Expr {
    if type != nil {
        if pointer, is_pointer := type.derived.(^ast.Pointer_Type);
           is_pointer && pointer.elem != nil {
            return pointer.elem
        }
    }
    return type
}

@(private = "file")
add_cast_type :: proc(low: ^Lowering, type: ^ast.Expr) {
    e := type
    for e != nil {
        paren, is_paren := e.derived.(^ast.Paren_Expr)
        if !is_paren {
            break
        }
        e = paren.expr
    }
    if e == nil {
        return
    }
    if pointer, is_pointer := e.derived.(^ast.Pointer_Type); is_pointer {
        add_type_use(low, pointer.elem, .Cast)
    }
}

@(private = "file")
add_type_use :: proc(
    low: ^Lowering,
    type: ^ast.Expr,
    role: IR_Type_Role,
    from: u32 = 0,
    to: u32 = 0,
) {
    use := IR_Type_Use {
        owner = low.owner,
        role  = role,
        from  = from,
        to    = to,
    }
    for e := type; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Call_Expr:
            e = v.expr
        case ^ast.Poly_Type:
            e = v.specialization
        case ^ast.Ident:
            use.name, use.offset = v.name, u32(v.pos.offset)
            _, _ = append(&low.ir.type_uses, use)
            return
        case ^ast.Selector_Expr:
            if v.field != nil {
                use.name, use.offset, use.qualified = v.field.name, u32(v.field.pos.offset), true
                _, _ = append(&low.ir.type_uses, use)
            }
            return
        case:
            return
        }
    }
}

@(private = "file")
add_held_types :: proc(low: ^Lowering, type: ^ast.Expr) {
    clear(&low.stack)
    _, _ = append(&low.stack, type)
    for len(low.stack) > 0 {
        e := pop(&low.stack)
        if e == nil {
            continue
        }
        #partial switch v in e.derived {
        case ^ast.Ident, ^ast.Selector_Expr:
            add_type_use(low, e, .Held)
        case:
            push_held_parts(&low.stack, e)
        }
    }
}

@(private = "file")
push_held_parts :: proc(stack: ^[dynamic]^ast.Expr, type: ^ast.Expr) {
    #partial switch v in type.derived {
    case ^ast.Paren_Expr:
        _, _ = append(stack, v.expr)
    case ^ast.Call_Expr:
        _, _ = append(stack, v.expr)
        _, _ = append(stack, ..v.args)
    case ^ast.Poly_Type:
        _, _ = append(stack, v.specialization)
    case ^ast.Pointer_Type:
        _, _ = append(stack, v.elem)
    case ^ast.Multi_Pointer_Type:
        _, _ = append(stack, v.elem)
    case ^ast.Array_Type:
        _, _ = append(stack, v.elem)
    case ^ast.Dynamic_Array_Type:
        _, _ = append(stack, v.elem)
    case ^ast.Map_Type:
        _, _ = append(stack, v.key, v.value)
    case ^ast.Matrix_Type:
        _, _ = append(stack, v.elem)
    case ^ast.Helper_Type:
        _, _ = append(stack, v.type)
    case ^ast.Distinct_Type:
        _, _ = append(stack, v.type)
    case ^ast.Relative_Type:
        _, _ = append(stack, v.type)
    case ^ast.Union_Type:
        _, _ = append(stack, ..v.variants)
    case ^ast.Struct_Type:
        if v.fields != nil {
            for field in v.fields.list {
                if field != nil {
                    _, _ = append(stack, field.type)
                }
            }
        }
    }
}

@(require_results)
push_parts :: proc(stack: ^[dynamic]^ast.Expr, expr: ^ast.Expr) -> ^ast.Ident {
    #partial switch v in expr.derived {
    case ^ast.Ident:
        return v
    case ^ast.Paren_Expr:
        _, _ = append(stack, v.expr)
    case ^ast.Field_Value:
        _, _ = append(stack, v.value)
    case ^ast.Comp_Lit:
        _, _ = append(stack, ..v.elems)
    case ^ast.Slice_Expr:
        _, _ = append(stack, v.expr)
    case ^ast.Or_Return_Expr:
        _, _ = append(stack, v.expr)
    case ^ast.Ternary_If_Expr:
        _, _ = append(stack, v.x, v.y)
    case ^ast.Ternary_When_Expr:
        _, _ = append(stack, v.x, v.y)
    case ^ast.Type_Cast:
        _, _ = append(stack, v.expr)
    case ^ast.Auto_Cast:
        _, _ = append(stack, v.expr)
    case ^ast.Unary_Expr:
        if v.op.kind == .And && v.expr != nil {
            #partial switch operand in v.expr.derived {
            case ^ast.Comp_Lit:
                _, _ = append(stack, v.expr)
            case ^ast.Index_Expr:
                _, _ = append(stack, operand.expr)
            }
        }
    }
    return nil
}

@(private = "file")
add_name :: proc(low: ^Lowering, ident: ^ast.Ident) {
    _, _ = append(&low.ir.names, IR_Name{u32(ident.pos.offset), low.owner})
}

@(private = "file")
add_named_args :: proc(low: ^Lowering, args: []^ast.Expr) {
    for arg in args {
        if pair, named := arg.derived.(^ast.Field_Value); named {
            add_item(low, .Named_Arg, arg, text_of(low.ir.source, pair.field), "")
        }
    }
}

@(private = "file")
add_signature :: proc(low: ^Lowering, signature: ^ast.Proc_Type) -> (params, results: u32) {
    if signature == nil {
        return 0, 0
    }
    params = add_fields(low, .Param, signature.params)
    results = add_fields(low, .Result, signature.results)
    return params, results
}

@(private = "file")
add_fields :: proc(low: ^Lowering, kind: IR_Item_Kind, list: ^ast.Field_List) -> (count: u32) {
    if list == nil {
        return 0
    }
    source := low.ir.source
    for field in list.list {
        if field == nil {
            continue
        }
        type := text_of(source, field.type)
        flags := field_flags(field)
        if len(field.names) == 0 {
            add_item(low, kind, field, "", type, flags = flags)
            count += 1
        }
        for name in field.names {
            label := text_of(source, name)
            if name != nil && field.type != nil && name.pos.offset == field.type.pos.offset {
                label = ""
            }
            add_item(low, kind, name, label, type, flags = flags)
            count += 1
        }
    }
    return count
}

@(private = "file")
field_flags :: proc(field: ^ast.Field) -> (flags: bit_set[IR_Item_Flag]) {
    if field.default_value != nil {
        flags += {.Default}
    }
    if field.type != nil {
        if _, is_variadic := field.type.derived.(^ast.Ellipsis); is_variadic {
            flags += {.Variadic}
        }
    }
    if field.flags & FIELD_MODIFIERS != {} {
        flags += {.Flagged}
    }
    return flags
}

add_item :: proc(
    low: ^Lowering,
    kind: IR_Item_Kind,
    at: ^ast.Node,
    name: string,
    text: string,
    arg_count: u32 = 0,
    flags: bit_set[IR_Item_Flag] = {},
) {
    if at == nil {
        return
    }
    marks := flags
    is_read := kind == .Ident || kind == .Return_Ident
    in_assert := NO_OFFSET
    if low.assert_call != nil {
        in_assert = u32(low.assert_call.pos.offset)
        if at.pos.offset >= low.condition.pos.offset && at.pos.offset < low.condition.end.offset {
            marks += {.In_Condition}
        }
    }
    _, _ = append(
        &low.ir.items,
        IR_Item {
            name = name,
            text = text,
            owner = low.owner,
            offset = u32(at.pos.offset),
            ident_offset = u32(at.pos.offset) if is_read else named_ident_offset(at),
            line = u32(at.pos.line),
            proc_depth = low.depth,
            arg_count = arg_count,
            in_assert = in_assert,
            scope_end = low.scopes[len(low.scopes) - 1] if len(low.scopes) > 0 else NO_OFFSET,
            kind = kind,
            flags = marks,
        },
    )
}

@(private = "file")
lower_import :: proc(low: ^Lowering, n: ^ast.Import_Decl) {
    path := unquote(n.relpath.text)
    name := n.name.text
    aliased := name != ""
    if !aliased {
        name = default_import_name(path)
    }
    _, _ = append(
        &low.ir.imports,
        IR_Import {
            name = name,
            path = path,
            offset = u32(n.pos.offset),
            line = u32(n.pos.line),
            aliased = aliased,
        },
    )
}

@(private = "file")
lower_foreign_import :: proc(low: ^Lowering, n: ^ast.Foreign_Import_Decl) {
    alias := n.name.name if n.name != nil else ""
    for path_expr in n.fullpaths {
        if path_expr == nil {
            continue
        }
        path := unquote(text_of(low.ir.source, path_expr))
        _, _ = append(
            &low.ir.imports,
            IR_Import {
                name = alias if alias != "" else default_import_name(path),
                path = path,
                offset = u32(n.pos.offset),
                line = u32(n.pos.line),
                is_foreign = true,
                aliased = alias != "",
            },
        )
    }
}

@(private = "file")
unquote :: proc(literal: string) -> string {
    if len(literal) >= 2 && (literal[0] == '"' || literal[0] == '`') {
        return literal[1:len(literal) - 1]
    }
    return literal
}

@(private = "file")
default_import_name :: proc(path: string) -> string {
    name := path
    if slash := strings.last_index_byte(name, '/'); slash >= 0 {
        name = name[slash + 1:]
    }
    if colon := strings.last_index_byte(name, ':'); colon >= 0 {
        name = name[colon + 1:]
    }
    return name
}

@(private = "file")
lower_comments :: proc(ir: ^IR_File, file: ^ast.File) {
    for group in file.comments {
        if group == nil {
            continue
        }
        for token in group.list {
            offset := token.pos.offset
            line_start, _ := clamp_range(
                ir.source,
                i64(offset - (token.pos.column - 1)),
                i64(offset),
            )
            before := strings.trim_prefix(ir.source[line_start:min(offset, len(ir.source))], BOM)
            _, _ = append(
                &ir.comments,
                IR_Comment {
                    line = u32(token.pos.line),
                    col = u32(1 + utf8.rune_count_in_string(before)),
                    offset = u32(offset),
                    end = u32(offset + len(token.text)),
                },
            )
        }
    }
}

@(require_results)
named_ident_offset :: proc(node: ^ast.Node) -> u32 {
    expr: ^ast.Expr
    #partial switch n in node.derived {
    case ^ast.Call_Expr:
        expr = n.expr
    case ^ast.Selector_Expr:
        expr = n.field
    }
    for expr != nil {
        #partial switch e in expr.derived {
        case ^ast.Paren_Expr:
            expr = e.expr
            continue
        case ^ast.Ident:
            return u32(e.pos.offset)
        case ^ast.Selector_Expr:
            if e.field != nil {
                return u32(e.field.pos.offset)
            }
        }
        break
    }
    return NO_OFFSET
}

text_of :: proc(source: string, node: ^ast.Node) -> string {
    if node == nil {
        return ""
    }
    start, end := clamp_range(source, i64(node.pos.offset), i64(node.end.offset))
    return source[start:end]
}

@(private = "file")
clamp_range :: proc(source: string, start, end: i64) -> (i64, i64) {
    lo := clamp(start, 0, i64(len(source)))
    return lo, clamp(end, lo, i64(len(source)))
}

@(private = "file")
as_block :: proc(stmt: ^ast.Stmt) -> ^ast.Block_Stmt {
    if stmt == nil {
        return nil
    }
    block, _ := stmt.derived.(^ast.Block_Stmt)
    return block
}

@(private = "file")
as_proc_lit :: proc(expr: ^ast.Expr) -> ^ast.Proc_Lit {
    if expr == nil {
        return nil
    }
    lit, _ := expr.derived.(^ast.Proc_Lit)
    return lit
}

as_ident :: proc(expr: ^ast.Expr) -> ^ast.Ident {
    if expr == nil {
        return nil
    }
    ident, _ := expr.derived.(^ast.Ident)
    return ident
}

@(private = "file")
as_basic_lit :: proc(expr: ^ast.Expr) -> ^ast.Basic_Lit {
    if expr == nil {
        return nil
    }
    literal, _ := expr.derived.(^ast.Basic_Lit)
    return literal
}
