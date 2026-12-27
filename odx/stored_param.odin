package odx

import "base:runtime"
import "core:mem/virtual"
import "core:odin/ast"
import "core:os"
import "core:slice"
import "core:strings"

@(private = "file")
CALLEES_MAX :: 8
#assert(CALLEES_MAX > 1)

@(private = "file", rodata)
APPENDERS := [?]string{"append", "append_elem", "inject_at", "assign_at", "map_insert"}

Source_Cache :: struct {
    texts:     map[string]string,
    trees:     map[string]^ast.File,
    decls:     map[string]map[u32]^ast.Expr,
    dirs:      map[string][]string,
    allocator: runtime.Allocator,
}

SOURCE_CACHE_BUDGET :: 256 * 1024 * 1024

#assert(SOURCE_CACHE_BUDGET > 0)

@(require_results)
new_source_cache :: proc(allocator: runtime.Allocator) -> Source_Cache {
    return Source_Cache {
        texts = make(map[string]string, allocator),
        trees = make(map[string]^ast.File, allocator),
        decls = make(map[string]map[u32]^ast.Expr, allocator),
        dirs = make(map[string][]string, allocator),
        allocator = allocator,
    }
}

reset_source_cache_over :: proc(sources: ^Source_Cache, arena: ^virtual.Arena, budget: u64) {
    if u64(virtual.arena_total_used(arena)) <= budget {
        return
    }
    virtual.arena_free_all(arena)
    sources^ = new_source_cache(sources.allocator)
}

Callee :: struct {
    file: u32,
    tree: ^ast.File,
    lit:  ^ast.Proc_Lit,
}

@(private = "file")
Kept_Param :: struct {
    callee: Callee,
    name:   string,
}

@(private = "file")
Store_Search :: struct {
    sem:       Semantics,
    sources:   ^Source_Cache,
    callee:    Callee,
    names:     [dynamic]string,
    work:      ^[dynamic]Kept_Param,
    stored:    bool,
    releasing: bool,
}

@(private = "file")
Decl_Index :: struct {
    values: ^map[u32]^ast.Expr,
}

@(require_results)
source_text :: proc(sem: Semantics, sources: ^Source_Cache, file: u32) -> string {
    if file >= u32(len(sem.files)) {
        return ""
    }
    return source_text_at(sem.files[file], sources)
}

@(require_results)
source_text_at :: proc(path: string, sources: ^Source_Cache) -> string {
    if text, cached := sources.texts[path]; cached {
        return text
    }
    text := ""
    data, err := os.read_entire_file(path, sources.allocator)
    if err == nil {
        text = string(data)
    }
    sources.texts[strings.clone(path, sources.allocator)] = text
    return text
}

@(require_results)
sibling_files :: proc(dir: string, sources: ^Source_Cache) -> []string {
    if files, cached := sources.dirs[dir]; cached {
        return files
    }
    found := make([dynamic]string, sources.allocator)
    entries, err := os.read_all_directory_by_path(dir, sources.allocator)
    if err == nil {
        for entry in entries {
            is_source :=
                entry.type == .Regular &&
                strings.has_suffix(entry.name, ".odin") &&
                !strings.has_suffix(entry.name, "_test.odin")
            if is_source {
                _, _ = append(&found, entry.fullpath)
            }
        }
    }
    sources.dirs[strings.clone(dir, sources.allocator)] = found[:]
    return found[:]
}

@(require_results)
param_is_stored :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    entity: u32,
    index: u32,
    label: string,
) -> bool {
    first, found := find_callee(sem, sources, entity)
    if !found {
        return false
    }
    name := param_name(first, index, label)
    return name != "" && follow_param(sem, sources, {first, name}, false)
}

@(private = "file")
Delete_Search :: struct {
    name:    string,
    deleted: bool,
}

@(require_results)
param_is_deleted :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    entity: u32,
    index: u32,
    label: string,
) -> bool {
    first, found := find_callee(sem, sources, entity)
    if !found || first.lit.body == nil {
        return false
    }
    name := param_name(first, index, label)
    if name == "" {
        return false
    }
    search := Delete_Search {
        name = name,
    }
    visitor := ast.Visitor {
        visit = find_delete,
        data  = &search,
    }
    ast.walk(&visitor, first.lit.body)
    return search.deleted
}

@(private = "file")
find_delete :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    search := (^Delete_Search)(v.data)
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        return nil
    case ^ast.Call_Expr:
        name := callee_name(n.expr)
        if (name == "delete" || name == "free") && len(n.args) > 0 {
            target := n.args[0]
            if pair, named := target.derived.(^ast.Field_Value); named {
                target = pair.value
            }
            search.deleted ||= roots_in(target, {search.name})
        }
    }
    return v
}

@(require_results)
param_may_be_released :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    entity: u32,
    index: u32,
    label: string,
) -> bool {
    first, found := find_callee(sem, sources, entity)
    if !found || first.lit.body == nil {
        return true
    }
    name := param_name(first, index, label)
    return name == "" || follow_param(sem, sources, {first, name}, true)
}

@(private = "file", require_results)
follow_param :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    first: Kept_Param,
    releasing: bool,
) -> bool {
    work := make([dynamic]Kept_Param, context.temp_allocator)
    _, _ = append(&work, first)
    for i := 0; i < len(work) && i < CALLEES_MAX; i += 1 {
        if body_stores(sem, sources, work[i], &work, releasing) {
            return true
        }
    }
    return releasing && len(work) > CALLEES_MAX
}

@(require_results)
declared_param :: proc(callee: Callee, at: u32) -> (name: string, fallback: string) {
    if callee.lit.type.params == nil {
        return "", ""
    }
    index := u32(0)
    for field in callee.lit.type.params.list {
        count := u32(max(len(field.names), 1))
        if at < index + count {
            if len(field.names) > 0 {
                name = node_text(callee.tree, field.names[at - index])
            }
            return name, node_text(callee.tree, field.default_value)
        }
        index += count
    }
    return "", ""
}

@(require_results)
node_text :: proc(tree: ^ast.File, node: ^ast.Node) -> string {
    if node == nil || node.pos.offset < 0 || node.end.offset > len(tree.src) {
        return ""
    }
    return tree.src[node.pos.offset:node.end.offset]
}

@(require_results)
find_callee :: proc(sem: Semantics, sources: ^Source_Cache, entity: u32) -> (Callee, bool) {
    e := sem.entities[entity]
    if e.file == NO_SEMANTIC || e.offset == NO_SEMANTIC {
        return {}, false
    }
    tree := source_tree(sem, sources, e.file)
    if tree == nil {
        return {}, false
    }
    value := decl_value(tree, sources, sem.files[e.file], e.offset)
    if value == nil {
        return {}, false
    }
    lit, is_proc := value.derived.(^ast.Proc_Lit)
    return {e.file, tree, lit}, is_proc && lit.type != nil
}

@(require_results)
decl_value :: proc(
    tree: ^ast.File,
    sources: ^Source_Cache,
    path: string,
    offset: u32,
) -> ^ast.Expr {
    index, indexed := &sources.decls[path]
    if !indexed {
        key := strings.clone(path, sources.allocator)
        sources.decls[key] = make(map[u32]^ast.Expr, sources.allocator)
        index = &sources.decls[key]
        search := Decl_Index {
            values = index,
        }
        visitor := ast.Visitor {
            visit = index_decl,
            data  = &search,
        }
        for stmt in tree.decls {
            ast.walk(&visitor, stmt)
        }
    }
    return index[offset]
}

@(require_results)
source_tree :: proc(sem: Semantics, sources: ^Source_Cache, file: u32) -> ^ast.File {
    if file >= u32(len(sem.files)) {
        return nil
    }
    return source_tree_at(sem.files[file], sources)
}

@(require_results)
source_tree_at :: proc(path: string, sources: ^Source_Cache) -> ^ast.File {
    tree, cached := sources.trees[path]
    if !cached {
        context.allocator = sources.allocator
        parsed, parse_error := parse_source(source_text_at(path, sources), sources.allocator)
        tree = parsed if parse_error == nil else nil
        sources.trees[strings.clone(path, sources.allocator)] = tree
    }
    return tree
}

@(private = "file")
index_decl :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    search := (^Decl_Index)(v.data)
    decl, is_decl := node.derived.(^ast.Value_Decl)
    if !is_decl {
        return v
    }
    for name, i in decl.names {
        if i < len(decl.values) {
            search.values[u32(name.pos.offset)] = decl.values[i]
        }
    }
    return v
}

@(private = "file", require_results)
callee_named :: proc(from: Callee, name: string) -> (Callee, bool) {
    for stmt in from.tree.decls {
        decl, is_decl := stmt.derived.(^ast.Value_Decl)
        if !is_decl {
            continue
        }
        for target, i in decl.names {
            if node_text(from.tree, target) != name || i >= len(decl.values) {
                continue
            }
            lit, is_proc := decl.values[i].derived.(^ast.Proc_Lit)
            if is_proc && lit.type != nil {
                return {from.file, from.tree, lit}, true
            }
        }
    }
    return {}, false
}

@(require_results)
param_index :: proc(callee: Callee, label: string) -> (index: u32, found: bool) {
    if callee.lit.type.params == nil {
        return 0, false
    }
    for field in callee.lit.type.params.list {
        for name in field.names {
            if node_text(callee.tree, name) == label {
                return index, true
            }
            index += 1
        }
    }
    return 0, false
}

@(private = "file", require_results)
param_name :: proc(callee: Callee, index: u32, label: string) -> string {
    if callee.lit.type.params == nil {
        return ""
    }
    at: u32
    for field in callee.lit.type.params.list {
        variadic := false
        if field.type != nil {
            _, variadic = field.type.derived.(^ast.Ellipsis)
        }
        for name in field.names {
            text := node_text(callee.tree, name)
            positional := at == index || variadic && at < index
            if label == text || label == "" && positional {
                return text
            }
            at += 1
        }
    }
    return ""
}

@(private = "file", require_results)
body_stores :: proc(
    sem: Semantics,
    sources: ^Source_Cache,
    kept: Kept_Param,
    work: ^[dynamic]Kept_Param,
    releasing: bool,
) -> bool {
    search := Store_Search {
        sem       = sem,
        sources   = sources,
        callee    = kept.callee,
        names     = make([dynamic]string, context.temp_allocator),
        work      = work,
        releasing = releasing,
    }
    _, _ = append(&search.names, kept.name)
    visitor := ast.Visitor {
        visit = find_store,
        data  = &search,
    }
    ast.walk(&visitor, kept.callee.lit.body)
    return search.stored
}

@(private = "file")
find_store :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }
    search := (^Store_Search)(v.data)
    #partial switch n in node.derived {
    case ^ast.Proc_Lit:
        return nil
    case ^ast.Value_Decl:
        for value in n.values {
            if !holds(value, search.names[:]) &&
               !(search.releasing && roots_in(value, search.names[:])) {
                continue
            }
            for name in n.names {
                _, _ = append(&search.names, node_text(search.callee.tree, name))
            }
            break
        }
    case ^ast.Assign_Stmt:
        if n.op.kind == .Eq {
            find_assigned(search, n)
        }
    case ^ast.Call_Expr:
        find_passed(search, n)
    }
    return v
}

@(private = "file")
find_assigned :: proc(search: ^Store_Search, n: ^ast.Assign_Stmt) {
    for target, i in n.lhs {
        value := n.rhs[min(i, len(n.rhs) - 1)]
        if index, is_index := target.derived.(^ast.Index_Expr); is_index {
            search.stored ||= holds(index.index, search.names[:])
        }
        if !holds(value, search.names[:]) {
            continue
        }
        if ident, is_ident := target.derived.(^ast.Ident);
           !is_ident || is_package_scope(search.sem, search.callee.file, ident) {
            search.stored = true
        } else if ident.name != "_" {
            _, _ = append(&search.names, ident.name)
        }
    }
}

@(require_results)
is_package_scope :: proc(sem: Semantics, file: u32, ident: ^ast.Ident) -> bool {
    entity, found := resolve_at(sem, file, u32(ident.pos.offset))
    return found && sem.entities[entity].pkg != ""
}

@(private = "file")
find_passed :: proc(search: ^Store_Search, call: ^ast.Call_Expr) {
    ident, plain := call.expr.derived.(^ast.Ident)
    if plain && slice.contains(APPENDERS[:], ident.name) {
        spread := call.ellipsis.kind != .Invalid ? 1 : 0
        if len(call.args) < 2 || is_byte_buffer(search.callee, call.args[0]) {
            return
        }
        for arg in call.args[1:len(call.args) - spread] {
            search.stored ||= holds(arg, search.names[:])
        }
        return
    }
    if source := copied_value(call); source != nil {
        search.stored ||= holds(source, search.names[:])
    }
    if search.releasing && measures(call) {
        return
    }
    entity, resolved := resolve_at(search.sem, search.callee.file, named_ident_offset(call))
    for arg, i in call.args {
        value, label := arg, ""
        if pair, named := arg.derived.(^ast.Field_Value); named {
            value, label = pair.value, node_text(search.callee.tree, pair.field)
        }
        if !holds(value, search.names[:]) &&
           !(search.releasing && roots_in(value, search.names[:])) {
            continue
        }
        if resolved && stores_argument(search.sem.entities[entity], u32(i)) {
            search.stored = true
            continue
        }
        if search.releasing && releases_here(search, call, u32(i)) {
            continue
        }
        next, found := resolve_callee(search, call)
        if !found || next.lit.body == nil {
            search.stored ||= search.releasing
            continue
        }
        if name := param_name(next, u32(i), label); name == "" {
            search.stored ||= search.releasing
        } else if !slice.contains(search.work[:], Kept_Param{next, name}) {
            _, _ = append(search.work, Kept_Param{next, name})
        }
    }
}

@(require_results)
stores_argument :: proc(e: Sem_Entity, at: u32) -> bool {
    switch e.pkg {
    case "sync", "":
        if strings.has_prefix(e.name, "atomic_compare_exchange") {
            return at == 2
        }
        writes :=
            strings.has_prefix(e.name, "atomic_store") ||
            strings.has_prefix(e.name, "atomic_exchange")
        return writes && at == 1
    case "sync_chan":
        return (e.name == "send" || e.name == "try_send") && at == 1
    }
    return false
}

@(private = "file", require_results)
releases_here :: proc(search: ^Store_Search, call: ^ast.Call_Expr, at: u32) -> bool {
    offset := named_ident_offset(call)
    entity, found := resolve_at(search.sem, search.callee.file, offset)
    if !found {
        return false
    }
    if entity_kind(search.sem, entity) == .Builtin || prints(search.sem.entities[entity]) {
        return true
    }
    if !frees(search.sem.entities[entity]) {
        return false
    }
    search.stored ||= at == 0
    return true
}

@(private = "file", require_results)
roots_in :: proc(expr: ^ast.Expr, names: []string) -> bool {
    for e := expr; e != nil; {
        #partial switch v in e.derived {
        case ^ast.Ident:
            return slice.contains(names, v.name)
        case ^ast.Paren_Expr:
            e = v.expr
        case ^ast.Selector_Expr:
            e = v.expr
        case ^ast.Slice_Expr:
            e = v.expr
        case ^ast.Deref_Expr:
            e = v.expr
        case ^ast.Type_Cast:
            e = v.expr
        case ^ast.Auto_Cast:
            e = v.expr
        case ^ast.Type_Assertion:
            e = v.expr
        case ^ast.Unary_Expr:
            index, is_index := v.expr.derived.(^ast.Index_Expr)
            e = index.expr if is_index else v.expr
        case ^ast.Call_Expr:
            if len(v.args) != 1 || measures(v) {
                return false
            }
            e = v.args[0]
        case:
            return false
        }
    }
    return false
}

@(private = "file", require_results)
resolve_callee :: proc(search: ^Store_Search, call: ^ast.Call_Expr) -> (Callee, bool) {
    offset := named_ident_offset(call)
    if offset == NO_OFFSET {
        return {}, false
    }
    if entity, found := resolve_at(search.sem, search.callee.file, offset); found {
        if entity_kind(search.sem, entity) != .Procedure {
            return {}, false
        }
        return find_callee(search.sem, search.sources, entity)
    }
    ident, plain := call.expr.derived.(^ast.Ident)
    if !plain {
        return {}, false
    }
    return callee_named(search.callee, ident.name)
}

@(private = "file", require_results)
holds :: proc(expr: ^ast.Expr, names: []string) -> bool {
    stack := make([dynamic]^ast.Expr, context.temp_allocator)
    _, _ = append(&stack, expr)
    for len(stack) > 0 {
        e := pop(&stack)
        if e == nil {
            continue
        }
        if ident := push_parts(&stack, e); ident != nil {
            if slice.contains(names, ident.name) {
                return true
            }
            continue
        }
        call, is_call := e.derived.(^ast.Call_Expr)
        if !is_call {
            continue
        }
        callee, plain := call.expr.derived.(^ast.Ident)
        if plain && slice.contains(CONVERSIONS[:], callee.name) {
            _, _ = append(&stack, ..call.args)
        }
    }
    return false
}

@(private = "file", require_results)
is_byte_buffer :: proc(callee: Callee, target: ^ast.Expr) -> bool {
    expr := target
    if unary, is_unary := expr.derived.(^ast.Unary_Expr); is_unary {
        expr = unary.expr
    }
    selector, is_selector := expr.derived.(^ast.Selector_Expr)
    base := selector.expr if is_selector else expr
    ident, is_ident := base.derived.(^ast.Ident)
    if !is_ident || callee.lit.type.params == nil {
        return false
    }
    type := ""
    for field in callee.lit.type.params.list {
        for name in field.names {
            if node_text(callee.tree, name) == ident.name {
                type = strings.trim_prefix(node_text(callee.tree, field.type), "^")
            }
        }
    }
    if is_selector && selector.field != nil {
        type = field_type(callee.tree, type, selector.field.name)
    }
    return type == "[dynamic]byte" || type == "[dynamic]u8"
}

@(private = "file", require_results)
field_type :: proc(tree: ^ast.File, struct_name, field_name: string) -> string {
    for stmt in tree.decls {
        decl, is_decl := stmt.derived.(^ast.Value_Decl)
        if !is_decl {
            continue
        }
        for target, i in decl.names {
            if node_text(tree, target) != struct_name || i >= len(decl.values) {
                continue
            }
            type, is_struct := decl.values[i].derived.(^ast.Struct_Type)
            if !is_struct || type.fields == nil {
                continue
            }
            for field in type.fields.list {
                for name in field.names {
                    if node_text(tree, name) == field_name {
                        return node_text(tree, field.type)
                    }
                }
            }
        }
    }
    return ""
}
