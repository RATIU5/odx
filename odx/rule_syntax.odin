package odx

import "base:runtime"
import "core:fmt"
import "core:odin/ast"
import "core:odin/tokenizer"
import "core:slice"
import "core:strconv"
import "core:strings"

AUTO_CAST_MESSAGE :: "'auto_cast' isn't allowed"
TRANSMUTE_MESSAGE :: "'transmute' isn't allowed"
FALLTHROUGH_MESSAGE :: "'fallthrough' isn't allowed"
BLOCK_COMMENT_MESSAGE :: "block comments aren't allowed"
ONE_LINE_BLOCK_MESSAGE :: "this block opens and closes on one line"
BOUNDS_CHECK_MESSAGE :: "'#bounds_check' isn't allowed"
NO_BOUNDS_CHECK_MESSAGE :: "'#no_bounds_check' isn't allowed"
NO_TYPE_ASSERT_MESSAGE :: "'#no_type_assert' isn't allowed"
USING_MESSAGE :: "'using' isn't allowed"
ASSERT_SPLIT_MESSAGE :: "this assert joins conditions with &&"
ASSERT_ALIAS_MESSAGE :: "`%s` is bound to another name"
LOOP_BOUND_MESSAGE :: "this loop has no bound"
ASSERT_DENSITY_OPS :: 6
#assert(ASSERT_DENSITY_OPS > 0)
ASSERT_DENSITY_MESSAGE ::
    "%s has %d index, arithmetic and dereference operations " + "and no `assert` or `ensure`"
CONDITION_OPERAND_LIMIT :: 4
#assert(CONDITION_OPERAND_LIMIT >= 2)
CONDITION_COMPLEXITY_MESSAGE :: "this condition joins %d operands with && and ||, more than %d"

// The `#+feature` items that turn off an error of the pinned compiler, per
// `get_feature_flag_from_name` in build_settings.cpp and the places the checker reads each flag.
// Reread them on a compiler bump.
@(private = "file", rodata)
RELAXING_FEATURES := [?]string{"using-stmt", "dynamic-literals", "global-context"}

@(private = "file", rodata)
UNTRAPPED_DIVISION_FEATURES := [?]string {
    "integer-division-by-zero:zero",
    "integer-division-by-zero:self",
    "integer-division-by-zero:all-bits",
}

@(private = "file")
Tag_Report :: struct {
    tag:      string,
    rule:     Rule,
    format:   string,
    features: []string,
}

@(private = "file")
TAG_REPORTS := [?]Tag_Report {
    {"vet", .Vet_Disabled, "this tag turns off vet checks: %s", nil},
    {"analysis", .Vet_Disabled, "this tag turns off compiler analyses: %s", nil},
    {"feature", .Feature_Relaxed, "this tag relaxes compiler checks: %s", RELAXING_FEATURES[:]},
    {
        "feature",
        .Vet_Disabled,
        "this tag turns off runtime checks: %s",
        UNTRAPPED_DIVISION_FEATURES[:],
    },
}

check_assert_split :: proc(w: ^File_Walk, call: ^ast.Call_Expr) {
    if assert_callee_kind(w.asserts, call.expr) == .None || len(call.args) == 0 {
        return
    }
    condition, is_binary := ast.unparen_expr(call.args[0]).derived.(^ast.Binary_Expr)
    if is_binary && condition.op.kind == .Cmp_And {
        report(w, .Assert_Split, call.pos, ASSERT_SPLIT_MESSAGE)
    }
}

check_assert_alias :: proc(w: ^File_Walk, node, parent: ^ast.Node) {
    record_non_values(w, node, parent)
    expr: ^ast.Expr
    #partial switch n in node.derived {
    case ^ast.Ident:
        expr = n
    case ^ast.Selector_Expr:
        expr = n
    }
    if node in w.non_values || assert_callee_kind(w.asserts, expr) == .None {
        return
    }
    message := fmt.aprintf(
        ASSERT_ALIAS_MESSAGE,
        w.source[expr.pos.offset:expr.end.offset],
        allocator = w.findings.allocator,
    )
    report(w, .Assert_Alias, expr.pos, message)
}

@(private = "file")
record_non_values :: proc(w: ^File_Walk, node, parent: ^ast.Node) {
    #partial switch n in node.derived {
    case ^ast.Call_Expr:
        record_non_value(w, ast.unparen_expr(n.expr))
    case ^ast.Selector_Expr:
        record_non_value(w, n.expr)
        record_non_value(w, n.field)
    case ^ast.Implicit_Selector_Expr:
        record_non_value(w, n.field)
    case ^ast.Value_Decl:
        record_non_value_list(w, n.names)
    case ^ast.Field:
        record_non_value_list(w, n.names)
    case ^ast.Bit_Field_Field:
        record_non_value(w, n.name)
    case ^ast.Poly_Type:
        record_non_value(w, n.type)
    case ^ast.Enum_Type:
        record_non_value_list(w, n.fields)
    case ^ast.Attribute:
        record_non_value_list(w, n.elems)
    case ^ast.Field_Value:
        if !is_map_literal(parent) {
            record_non_value(w, n.field)
        }
    case ^ast.For_Stmt:
        record_non_value(w, n.label)
    case ^ast.Range_Stmt:
        record_non_value(w, n.label)
    case ^ast.Unroll_Range_Stmt:
        record_non_value(w, n.label)
    case ^ast.If_Stmt:
        record_non_value(w, n.label)
    case ^ast.Switch_Stmt:
        record_non_value(w, n.label)
    case ^ast.Type_Switch_Stmt:
        record_non_value(w, n.label)
    case ^ast.Block_Stmt:
        record_non_value(w, n.label)
    case ^ast.Branch_Stmt:
        record_non_value(w, n.label)
    }
}

@(private = "file")
record_non_value_list :: proc(w: ^File_Walk, exprs: []^ast.Expr) {
    for expr in exprs {
        record_non_value(w, expr)
    }
}

@(private = "file")
record_non_value :: proc(w: ^File_Walk, expr: ^ast.Expr) {
    if assert_callee_kind(w.asserts, expr) != .None {
        w.non_values[expr] = {}
    }
}

@(private = "file", require_results)
is_map_literal :: proc(node: ^ast.Node) -> bool {
    if node == nil {
        return false
    }
    literal, is_literal := node.derived.(^ast.Comp_Lit)
    if !is_literal || literal.type == nil {
        return false
    }
    _, is_map := literal.type.derived.(^ast.Map_Type)
    return is_map
}

@(private = "file", rodata)
CONSTANT_BUILTINS := [?]string{"size_of", "align_of", "offset_of"}

@(private = "file", rodata)
TIME_CLOCK_PROCS := [?]string {
    "now",
    "sleep",
    "accurate_sleep",
    "since",
    "tick_now",
    "tick_since",
    "tick_lap_time",
    "stopwatch_start",
    "stopwatch_stop",
    "SCOPED_TICK_DURATION",
}

@(private = "file", rodata)
SYNC_TIMED_WAIT_PROCS := [?]string {
    "wait_with_timeout",
    "cond_wait_with_timeout",
    "sema_wait_with_timeout",
    "futex_wait_with_timeout",
    "atomic_cond_wait_with_timeout",
    "atomic_sema_wait_with_timeout",
    "wait_group_wait_with_timeout",
    "park_with_timeout",
    "wait_queue_wait_with_timeout",
}

@(private = "file")
TIME_IN_TEST_LISTED :: 7

@(private = "file")
Clock_Calls :: struct {
    time_alias: string,
    sync_alias: string,
    callees:    [dynamic]string,
}

// The name `path` is imported under in this file, or "" when it isn't imported.
import_local_name :: proc(decls: []^ast.Stmt, path: string) -> string {
    for decl in decls {
        import_decl, is_import := decl.derived.(^ast.Import_Decl)
        if is_import && strings.trim(import_decl.relpath.text, "\"`") == path {
            if import_decl.name.kind == .Ident {
                return import_decl.name.text
            }
            return unaliased_import_name(path)
        }
    }
    return ""
}

// One finding per test, anchored on the test's name so an ignore above its attributes covers it.
// The message is allocated with the findings' allocator.
check_time_in_test :: proc(w: ^File_Walk, decl: ^ast.Value_Decl) {
    if (w.time_alias == "" && w.sync_alias == "") || !has_test_attribute(decl) {
        return
    }
    for value, i in decl.values {
        lit, is_proc := ast.unparen_expr(value).derived.(^ast.Proc_Lit)
        if !is_proc || lit.body == nil || i >= len(decl.names) {
            continue
        }
        calls := Clock_Calls {
            time_alias = w.time_alias,
            sync_alias = w.sync_alias,
            callees    = make([dynamic]string, context.allocator),
        }
        defer delete(calls.callees)
        visitor := ast.Visitor {
            visit = collect_clock_call,
            data  = &calls,
        }
        ast.walk(&visitor, lit.body)
        if len(calls.callees) == 0 {
            continue
        }
        listed := min(len(calls.callees), TIME_IN_TEST_LISTED)
        assert(decl.names[i].end.offset <= len(w.source))
        message := fmt.aprintf(
            "`%s` uses the real clock: %s",
            w.source[decl.names[i].pos.offset:decl.names[i].end.offset],
            strings.join(calls.callees[:listed], ", ", context.allocator),
            allocator = w.findings.allocator,
        )
        if len(calls.callees) > listed {
            message = fmt.aprintf(
                "%s, and %d more",
                message,
                len(calls.callees) - listed,
                allocator = w.findings.allocator,
            )
        }
        report(w, .Time_In_Test, decl.names[i].pos, message)
    }
}

@(require_results)
has_test_attribute :: proc(decl: ^ast.Value_Decl) -> bool {
    for attribute in decl.attributes {
        for elem in attribute.elems {
            if name, is_ident := elem.derived.(^ast.Ident); is_ident && name.name == "test" {
                return true
            }
        }
    }
    return false
}

@(private = "file")
collect_clock_call :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    call, is_call := node.derived.(^ast.Call_Expr)
    if !is_call {
        return v
    }
    selector, is_selector := call.expr.derived.(^ast.Selector_Expr)
    if !is_selector {
        return v
    }
    package_ident, is_ident := selector.expr.derived.(^ast.Ident)
    name_ident, has_name := selector.field.derived.(^ast.Ident)
    if !is_ident || !has_name {
        return v
    }
    calls := (^Clock_Calls)(v.data)
    is_clock :=
        (package_ident.name == calls.time_alias &&
            slice.contains(TIME_CLOCK_PROCS[:], name_ident.name)) ||
        (package_ident.name == calls.sync_alias &&
                slice.contains(SYNC_TIMED_WAIT_PROCS[:], name_ident.name))
    if !is_clock || is_zero_sleep(call, name_ident.name) {
        return v
    }
    callee := fmt.aprintf(
        "%s.%s",
        package_ident.name,
        name_ident.name,
        allocator = context.allocator,
    )
    if !slice.contains(calls.callees[:], callee) {
        _, _ = append(&calls.callees, callee)
    }
    return v
}

@(private = "file", require_results)
is_zero_sleep :: proc(call: ^ast.Call_Expr, name: string) -> bool {
    if (name != "sleep" && name != "accurate_sleep") || len(call.args) == 0 {
        return false
    }
    last, is_literal := ast.unparen_expr(call.args[len(call.args) - 1]).derived.(^ast.Basic_Lit)
    return is_literal && last.tok.text == "0"
}

@(private = "file", require_results)
is_and_or :: proc(binary: ^ast.Binary_Expr) -> bool {
    return binary.op.kind == .Cmp_And || binary.op.kind == .Cmp_Or
}

@(private = "file", require_results)
unparen_and_or :: proc(expr: ^ast.Expr) -> (binary: ^ast.Binary_Expr, ok: bool) {
    binary, ok = ast.unparen_expr(expr).derived.(^ast.Binary_Expr)
    return binary, ok && is_and_or(binary)
}

// odx:ignore no-recursion expression trees nest only as deep as the source
@(require_results)
count_condition_operands :: proc(expr: ^ast.Expr) -> u32 {
    binary, ok := unparen_and_or(expr)
    if !ok {
        return 1
    }
    return count_condition_operands(binary.left) + count_condition_operands(binary.right)
}

check_condition_complexity :: proc(w: ^File_Walk, binary: ^ast.Binary_Expr) {
    if !is_and_or(binary) {
        return
    }
    #reverse for ancestor in w.ancestors {
        if _, is_paren := ancestor.node.derived.(^ast.Paren_Expr); is_paren {
            continue
        }
        if parent, joined := ancestor.node.derived.(^ast.Binary_Expr);
           joined && is_and_or(parent) {
            return
        }
        break
    }
    operands := count_condition_operands(binary)
    if operands > CONDITION_OPERAND_LIMIT {
        message := fmt.aprintf(
            CONDITION_COMPLEXITY_MESSAGE,
            operands,
            CONDITION_OPERAND_LIMIT,
            allocator = w.findings.allocator,
        )
        report(w, .Condition_Complexity, binary.pos, message)
    }
}

check_loop_bound :: proc(w: ^File_Walk, loop: ^ast.For_Stmt) {
    if loop.init != nil || loop.post != nil {
        return
    }
    unbounded := loop.cond == nil
    if loop.cond != nil {
        cond, is_ident := loop.cond.derived.(^ast.Ident)
        unbounded = is_ident && cond.name == "true"
    }
    if unbounded && !has_counter_limit(loop.body) {
        report(w, .Loop_Bound, loop.for_pos, LOOP_BOUND_MESSAGE)
    }
}

@(private = "file", require_results)
has_counter_limit :: proc(body: ^ast.Stmt) -> bool {
    block, is_block := body.derived.(^ast.Block_Stmt)
    if !is_block {
        return false
    }
    for stmt, at in block.stmts {
        step, is_step := stmt.derived.(^ast.Assign_Stmt)
        if !is_step || len(step.lhs) != 1 || len(step.rhs) != 1 {
            continue
        }
        counter, is_ident := step.lhs[0].derived.(^ast.Ident)
        if !is_ident || !is_nonzero_integer(step.rhs[0]) {
            continue
        }
        counts_up := step.op.kind == .Add_Eq
        if !counts_up && step.op.kind != .Sub_Eq {
            continue
        }
        before := block.stmts[:at]
        if skips_the_step(before) || declares_name(before, counter.name) {
            continue
        }
        if exits_at_limit(block, counter.name, counts_up, is_unit_integer(step.rhs[0])) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
skips_the_step :: proc(before: []^ast.Stmt) -> bool {
    skipped := false
    visitor := ast.Visitor {
        visit = find_continue,
        data  = &skipped,
    }
    for stmt in before {
        ast.walk(&visitor, stmt)
    }
    return skipped
}

@(private = "file")
find_continue :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    skipped := (^bool)(v.data)
    if node == nil || skipped^ {
        return nil
    }
    #partial switch n in node.derived {
    case ^ast.Proc_Lit, ^ast.For_Stmt, ^ast.Range_Stmt:
        return nil
    case ^ast.Branch_Stmt:
        skipped^ = n.tok.kind == .Continue
    }
    return v
}

@(private = "file", require_results)
declares_name :: proc(before: []^ast.Stmt, name: string) -> bool {
    for stmt in before {
        decl, is_decl := stmt.derived.(^ast.Value_Decl)
        if !is_decl {
            continue
        }
        for declared in decl.names {
            ident, is_ident := declared.derived.(^ast.Ident)
            if is_ident && ident.name == name {
                return true
            }
        }
    }
    return false
}

@(require_results)
is_integer_literal :: proc(expr: ^ast.Expr) -> bool {
    lit, is_lit := expr.derived.(^ast.Basic_Lit)
    return is_lit && lit.tok.kind == .Integer
}

@(private = "file", require_results)
integer_value :: proc(expr: ^ast.Expr) -> (value: i64, ok: bool) {
    lit, is_lit := expr.derived.(^ast.Basic_Lit)
    if !is_lit || lit.tok.kind != .Integer {
        return 0, false
    }
    return strconv.parse_i64_maybe_prefixed(lit.tok.text)
}

@(private = "file", require_results)
is_nonzero_integer :: proc(expr: ^ast.Expr) -> bool {
    value, parsed := integer_value(expr)
    return parsed && value != 0
}

@(private = "file", require_results)
is_unit_integer :: proc(expr: ^ast.Expr) -> bool {
    value, parsed := integer_value(expr)
    return parsed && value == 1
}

@(private = "file", require_results)
exits_at_limit :: proc(block: ^ast.Block_Stmt, name: string, counts_up, unit_step: bool) -> bool {
    for stmt in block.stmts {
        test, is_if := stmt.derived.(^ast.If_Stmt)
        if !is_if || test.cond == nil || !tests_limit(test.cond, name, counts_up, unit_step) {
            continue
        }
        body, is_block := test.body.derived.(^ast.Block_Stmt)
        if !is_block {
            continue
        }
        for inner in body.stmts {
            #partial switch exit in inner.derived {
            case ^ast.Return_Stmt:
                return true
            case ^ast.Branch_Stmt:
                if exit.tok.kind == .Break {
                    return true
                }
            }
        }
    }
    return false
}

@(private = "file", require_results)
tests_limit :: proc(cond: ^ast.Expr, name: string, counts_up, unit_step: bool) -> bool {
    binary, is_binary := ast.unparen_expr(cond).derived.(^ast.Binary_Expr)
    if !is_binary {
        return false
    }
    left, left_is_name := binary.left.derived.(^ast.Ident)
    right, right_is_name := binary.right.derived.(^ast.Ident)
    counter_on_left := left_is_name && left.name == name
    if !counter_on_left && !(right_is_name && right.name == name) {
        return false
    }
    other := binary.right if counter_on_left else binary.left
    _, other_is_name := other.derived.(^ast.Ident)
    if !other_is_name && !is_integer_literal(other) {
        return false
    }
    if binary.op.kind == .Cmp_Eq {
        return unit_step
    }
    reaches_past := binary.op.kind == .Gt || binary.op.kind == .Gt_Eq
    reaches_under := binary.op.kind == .Lt || binary.op.kind == .Lt_Eq
    if counter_on_left {
        return reaches_past if counts_up else reaches_under
    }
    return reaches_under if counts_up else reaches_past
}

@(private = "file")
Density_Count :: struct {
    asserts:   Assert_Scope,
    ops:       u32,
    satisfied: bool,
}

@(private = "file")
count_density :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    count := (^Density_Count)(v.data)
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        return nil
    case ^ast.Index_Expr, ^ast.Deref_Expr:
        count.ops += 1
    case ^ast.Slice_Expr:
        if n.low != nil || n.high != nil {
            count.ops += 1
        }
    case ^ast.Assign_Stmt:
        #partial switch n.op.kind {
        case .Add_Eq,
             .Sub_Eq,
             .Mul_Eq,
             .Quo_Eq,
             .Mod_Eq,
             .Mod_Mod_Eq,
             .Shl_Eq,
             .Shr_Eq,
             .And_Eq,
             .Or_Eq,
             .Xor_Eq,
             .And_Not_Eq:
            count.ops += 1
        }
    case ^ast.Binary_Expr:
        if is_constant(n) {
            return nil
        }
        #partial switch n.op.kind {
        case .Add, .Sub, .Mul, .Quo, .Mod, .Mod_Mod, .Shl, .Shr, .And, .Or, .Xor, .And_Not:
            count.ops += 1
        }
    case ^ast.Call_Expr:
        count.satisfied ||= assert_callee_kind(count.asserts, n.expr) != .None
    }
    return v
}

@(private = "file", require_results)
is_constant :: proc(expr: ^ast.Expr) -> bool {
    stack := make([dynamic]^ast.Expr, context.temp_allocator)
    _, _ = append(&stack, expr)
    for len(stack) > 0 {
        e := pop(&stack)
        if e == nil {
            return false
        }
        name := ""
        #partial switch v in e.derived {
        case ^ast.Basic_Lit:
            continue
        case ^ast.Paren_Expr:
            _, _ = append(&stack, v.expr)
            continue
        case ^ast.Unary_Expr:
            if v.op.kind == .And {
                return false
            }
            _, _ = append(&stack, v.expr)
            continue
        case ^ast.Binary_Expr:
            _, _ = append(&stack, v.left, v.right)
            continue
        case ^ast.Call_Expr:
            callee, is_ident := v.expr.derived.(^ast.Ident)
            if is_ident && slice.contains(CONSTANT_BUILTINS[:], callee.name) {
                continue
            }
        case ^ast.Ident:
            name = v.name
        case ^ast.Selector_Expr:
            name = v.field.name if v.field != nil else ""
        }
        if len(name) < 2 || !has_case(name, .Screaming) {
            return false
        }
    }
    return true
}

// Counts the operations in the body of `lit` outside its nested literals, which are checked on
// their own. The message is allocated with the findings' allocator.
check_assert_density :: proc(w: ^File_Walk, lit: ^ast.Proc_Lit, parent: ^ast.Node) {
    if strings.has_suffix(w.path, "_test.odin") {
        return
    }
    if parent != nil {
        if decl, is_decl := parent.derived.(^ast.Value_Decl); is_decl && has_test_attribute(decl) {
            return
        }
    }
    count := Density_Count {
        asserts = w.asserts,
    }
    visitor := ast.Visitor {
        visit = count_density,
        data  = &count,
    }
    ast.walk(&visitor, lit.body)
    if count.satisfied || count.ops < ASSERT_DENSITY_OPS {
        return
    }
    pos := lit.type.tok.pos
    subject := "this proc literal"
    if name := bound_name(lit, parent); name != nil {
        pos = name.pos
        subject = fmt.aprintf(
            "`%s`",
            w.source[name.pos.offset:name.end.offset],
            allocator = w.findings.allocator,
        )
    }
    message := fmt.aprintf(
        ASSERT_DENSITY_MESSAGE,
        subject,
        count.ops,
        allocator = w.findings.allocator,
    )
    report(w, .Assert_Density, pos, message)
}

check_block_comments :: proc(w: ^File_Walk, groups: []^ast.Comment_Group) {
    for group in groups {
        for comment in group.list {
            if strings.has_prefix(comment.text, "/*") {
                report(w, .Block_Comment, comment.pos, BLOCK_COMMENT_MESSAGE)
            }
        }
    }
}

// The parser wraps a `do` body in a block, which is no finding.
check_block :: proc(w: ^File_Walk, block: ^ast.Block_Stmt, is_proc_or_foreign_block_body: bool) {
    if block.uses_do ||
       len(block.stmts) == 0 ||
       block.pos.line != block.end.line ||
       is_proc_or_foreign_block_body {
        return
    }
    report(w, .One_Line_Block, block.pos, ONE_LINE_BLOCK_MESSAGE)
}

// The parser sets the directive's flag on the statement or expression after it. A procedure
// literal's directive sits on its type too, as a tag, so the walk reports the type's tags and not
// the literal's.
check_bounds_check :: proc(w: ^File_Walk, pos: tokenizer.Pos, on, off: bool) {
    if on {
        report(w, .Bounds_Check_Directive, pos, BOUNDS_CHECK_MESSAGE)
    }
    if off {
        report(w, .Bounds_Check_Directive, pos, NO_BOUNDS_CHECK_MESSAGE)
    }
}

has_no_type_assert_tag :: proc(source: string) -> bool {
    t: tokenizer.Tokenizer
    tokenizer.init(&t, source, "", nil)
    after_hash := false
    for token := tokenizer.scan(&t); token.kind != .EOF; token = tokenizer.scan(&t) {
        if after_hash && token.text == "no_type_assert" {
            return true
        }
        after_hash = token.kind == .Hash
    }
    return false
}

// Reports `vet-disabled` and `feature-relaxed` from the header's tags, so both also run on a file
// the parser can't read. Each message is allocated with `findings`' allocator, and the findings
// borrow `path`. `scratch` holds the working lists.
check_file_tags :: proc(
    findings: ^[dynamic]Finding,
    path, source: string,
    tags: []File_Tag,
    scratch: runtime.Allocator,
) {
    for tag in tags {
        text := trim_tag_space(tag.body)
        for report in TAG_REPORTS {
            if !is_spaced_tag(text, report.tag) {
                continue
            }
            items := reported_tag_items(text, report, scratch)
            if len(items) == 0 {
                continue
            }
            line, col := source_position(source, tag.pos)
            message := fmt.aprintf(
                report.format,
                strings.join(items, ", ", scratch),
                allocator = findings.allocator,
            )
            _, _ = append(
                findings,
                Finding {
                    path = path,
                    line = line,
                    col = col,
                    rule = report.rule,
                    message = message,
                },
            )
        }
    }
}

@(private = "file")
is_spaced_tag :: proc(text, name: string) -> bool {
    return strings.has_prefix(text, name) && !build_require_space_after(text, name)
}

// TODO-UPDATE-COMMENT: `#+analysis` items are read here too
// ---
// The items of a `#+vet` or `#+feature` tag that its rule reports, each once, read as
// `parse_vet_tag` and `parse_feature_tag` in parser.cpp read them. The names borrow from `text`,
// and the caller owns the slice, allocated with `allocator`.
@(private = "file")
reported_tag_items :: proc(
    text: string,
    report: Tag_Report,
    allocator: runtime.Allocator,
) -> []string {
    is_feature := report.tag == "feature"
    names := make([dynamic]string, allocator)
    rest := text[len(report.tag):]
    for len(rest) > 0 {
        item: string
        item, rest = tag_get_token(rest, is_feature ? "-:" : "-")
        name: string
        if is_feature {
            if slice.contains(report.features, item) {
                name = item
            }
        } else if strings.has_prefix(item, "!") {
            name = item[1:]
        }
        if name != "" && !slice.contains(names[:], name) {
            _, _ = append(&names, name)
        }
    }
    return names[:]
}

check_using :: proc(w: ^File_Walk, list: ^ast.Field_List) {
    if list == nil {
        return
    }
    for field in list.list {
        if .Using in field.flags && len(field.names) > 0 {
            report(w, .No_Using, field.names[0].pos, USING_MESSAGE)
        }
    }
}

check_transmute :: proc(w: ^File_Walk, n: ^ast.Type_Cast) {
    finding := walk_finding(w, .Transmute, n.tok.pos, TRANSMUTE_MESSAGE)
    kind, offset, deref := Operand_Kind.Other, NO_OFFSET, false
    if w.casts != nil && is_byte_slice_type(n.type) {
        kind, offset, deref = string_operand(n.expr)
    }
    switch kind {
    case .Other:
        _, _ = append(w.findings, finding)
    case .String_Value:
    case .Named:
        cast_site := Boundary_Cast {
            finding       = finding,
            target_offset = offset,
            arg           = 1 if deref else 0,
            into          = .Bytes_View,
        }
        _, _ = append(w.casts, cast_site)
    }
}

@(private = "file")
Operand_Kind :: enum u8 {
    Other,
    String_Value,
    Named,
}

@(private = "file", require_results)
is_byte_slice_type :: proc(type: ^ast.Expr) -> bool {
    slice_type, is_slice := type.derived.(^ast.Array_Type)
    if !is_slice || slice_type.len != nil {
        return false
    }
    elem, is_ident := slice_type.elem.derived.(^ast.Ident)
    return is_ident && (elem.name == "u8" || elem.name == "byte")
}

@(private = "file", require_results)
string_operand :: proc(expr: ^ast.Expr) -> (kind: Operand_Kind, offset: u32, deref: bool) {
    for e := expr; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Slice_Expr:
            e = v.expr
        case ^ast.Deref_Expr:
            if deref {
                return .Other, NO_OFFSET, false
            }
            deref, e = true, v.expr
        case ^ast.Ident:
            return .Named, u32(v.pos.offset), deref
        case ^ast.Selector_Expr:
            if v.field == nil {
                return .Other, NO_OFFSET, false
            }
            return .Named, u32(v.field.pos.offset), deref
        case ^ast.Call_Expr:
            callee, is_ident := v.expr.derived.(^ast.Ident)
            if is_ident && callee.name == "string" && len(v.args) > 0 && !deref {
                return .String_Value, NO_OFFSET, false
            }
            return .Other, NO_OFFSET, false
        case:
            return .Other, NO_OFFSET, false
        }
    }
    return .Other, NO_OFFSET, false
}
