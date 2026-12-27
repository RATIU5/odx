package odx

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strings"

Decl_Key :: struct {
    path:   string,
    offset: u32,
}

Type_Name :: struct {
    package_index: u32,
    name:          string,
}

Judged_Struct :: struct {
    key:           Decl_Key,
    package_index: u32,
    file:          string,
    ir:            IR_File,
    decl:          IR_Decl,
    index:         u32,
}

Proc_Homes :: struct {
    name:     string,
    owned:    Decl_Key,
    batch:    Decl_Key,
    returned: [dynamic]Decl_Key,
    cast_to:  [dynamic]Decl_Key,
}

Field_Use :: struct {
    field:      Decl_Key,
    user:       Decl_Key,
    literal:    Decl_Key,
    in_package: u32,
    write:      bool,
    global:     bool,
    forced:     bool,
}

Field_Facts :: struct {
    allocator:     runtime.Allocator,
    structs:       [dynamic]Judged_Struct,
    types:         map[Type_Name]Decl_Key,
    type_packages: map[Decl_Key]u32,
    field_structs: map[Decl_Key]Decl_Key,
    holds:         map[Decl_Key][dynamic]Decl_Key,
    procs:         map[Decl_Key]Proc_Homes,
    uses:          [dynamic]Field_Use,
}

@(private = "file")
File_Facts :: struct {
    pkg:    Package,
    index:  u32,
    file:   Source_File,
    sem:    Semantics,
    sem_id: u32,
}

@(private = "file")
Reach :: struct {
    seen: map[Decl_Key]struct{},
    open: [dynamic]Decl_Key,
}

@(require_results)
field_facts :: proc(packages: []Package, allocator: runtime.Allocator) -> (facts: Field_Facts) {
    facts.allocator = allocator
    facts.structs = make([dynamic]Judged_Struct, allocator)
    facts.types = make(map[Type_Name]Decl_Key, 0, allocator)
    facts.type_packages = make(map[Decl_Key]u32, 0, allocator)
    facts.field_structs = make(map[Decl_Key]Decl_Key, 0, allocator)
    facts.holds = make(map[Decl_Key][dynamic]Decl_Key, 0, allocator)
    facts.procs = make(map[Decl_Key]Proc_Homes, 0, allocator)
    facts.uses = make([dynamic]Field_Use, allocator)
    for p, i in packages {
        for file in p.files {
            if is_source_to_judge(file) {
                add_declared_types(&facts, u32(i), file)
            }
        }
    }
    return
}

@(private = "file")
add_declared_types :: proc(facts: ^Field_Facts, index: u32, file: Source_File) {
    for d, i in file.ir.decls {
        if d.parent != NO_DECL || d.kind == .Var || d.kind == .Proc || d.kind == .Other {
            continue
        }
        key := Decl_Key{file.path, d.start}
        facts.types[{index, d.name}] = key
        facts.type_packages[key] = index
        if d.kind == .Struct {
            _, _ = append(&facts.structs, Judged_Struct{key, index, file.path, file.ir, d, u32(i)})
        }
    }
    for member in file.ir.members {
        d := file.ir.decls[member.owner]
        if d.kind == .Struct && d.parent == NO_DECL && member.name != "" && member.name != "_" {
            facts.field_structs[{file.path, member.offset}] = {file.path, d.start}
        }
    }
}

add_field_facts :: proc(
    facts: ^Field_Facts,
    owners: map[string]File_Owner,
    packages: []Package,
    index: u32,
    sem: Semantics,
    root: string,
) {
    assert(index < u32(len(packages)))
    valued := procs_used_as_values(owners, packages[index], sem, root)
    for file in packages[index].files {
        if !is_source_to_judge(file) {
            continue
        }
        sem_id, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        source := File_Facts{packages[index], index, file, sem, sem_id}
        add_type_facts(facts, owners, source)
        add_use_facts(facts, owners, source, valued)
    }
}

@(private = "file", require_results)
procs_used_as_values :: proc(
    owners: map[string]File_Owner,
    pkg: Package,
    sem: Semantics,
    root: string,
) -> map[Decl_Key]struct{} {
    valued := make(map[Decl_Key]struct{}, 0, context.temp_allocator)
    assert(len(pkg.files) >= 0)
    for file in pkg.files {
        sem_id, mapped := sem_file_index(sem, root, file)
        if !mapped || !is_source_to_judge(file) {
            continue
        }
        callees := make(map[u32]struct{}, len(file.ir.items), context.temp_allocator)
        for item in file.ir.items {
            if item.kind == .Call {
                callees[item.ident_offset] = {}
            }
        }
        first := ref_index(sem, sem_id, 0)
        for i := first; i < u32(len(sem.refs)) && sem.refs[i].file == sem_id; i += 1 {
            ref := sem.refs[i]
            e := sem.entities[ref.entity]
            declares := ref.file == e.file && ref.offset == e.offset
            if e.kind != .Procedure || declares || ref.offset in callees {
                continue
            }
            if home, in_repo := declared_at(owners, sem, e); in_repo {
                valued[home] = {}
            }
        }
    }
    return valued
}

@(private = "file")
add_type_facts :: proc(facts: ^Field_Facts, owners: map[string]File_Owner, source: File_Facts) {
    ir := source.file.ir
    for use in ir.type_uses {
        assert(use.owner < u32(len(ir.decls)))
        d := ir.decls[use.owner]
        if d.is_test {
            continue
        }
        type, found := used_type(facts^, owners, source, use)
        if !found {
            continue
        }
        key := Decl_Key{source.file.path, use.from if use.to > use.from else d.start}
        if use.role == .Held {
            held := facts.holds[key] or_else make([dynamic]Decl_Key, facts.allocator)
            _, _ = append(&held, type)
            facts.holds[key] = held
        } else if d.kind == .Proc {
            add_home(facts, key, d.name, use.role, type, source.index)
        }
    }
}

@(private = "file")
add_home :: proc(
    facts: ^Field_Facts,
    key: Decl_Key,
    name: string,
    role: IR_Type_Role,
    type: Decl_Key,
    package_index: u32,
) {
    homes := facts.procs[key] or_else new_homes(name, facts.allocator)
    same_package := facts.type_packages[type] == package_index
    switch role {
    case .Held:
    case .First_Param:
        if same_package {
            homes.owned = type
        }
    case .Slice_Param:
        if same_package {
            homes.batch = type
        }
    case .Returned:
        _, _ = append(&homes.returned, type)
    case .Cast:
        _, _ = append(&homes.cast_to, type)
    }
    facts.procs[key] = homes
}

@(private = "file", require_results)
new_homes :: proc(name: string, allocator: runtime.Allocator) -> Proc_Homes {
    return {
        name = strings.clone(name, allocator),
        returned = make([dynamic]Decl_Key, allocator),
        cast_to = make([dynamic]Decl_Key, allocator),
    }
}

@(private = "file", require_results)
used_type :: proc(
    facts: Field_Facts,
    owners: map[string]File_Owner,
    source: File_Facts,
    use: IR_Type_Use,
) -> (
    type: Decl_Key,
    found: bool,
) {
    refs := refs_at(source.sem, source.sem_id, use.offset)
    if len(refs) == 0 {
        if use.qualified {
            return {}, false
        }
        return facts.types[{source.index, use.name}]
    }
    for ref in refs {
        e := source.sem.entities[ref.entity]
        if e.kind == .Type && e.file != NO_SEMANTIC {
            return declared_at(owners, source.sem, e)
        }
    }
    return {}, false
}

@(private = "file", require_results)
declared_at :: proc(
    owners: map[string]File_Owner,
    sem: Semantics,
    e: Sem_Entity,
) -> (
    key: Decl_Key,
    found: bool,
) {
    if e.file == NO_SEMANTIC {
        return {}, false
    }
    owner := owners[sem.files[e.file]] or_return
    return {owner.path, e.offset}, true
}

@(private = "file")
add_use_facts :: proc(
    facts: ^Field_Facts,
    owners: map[string]File_Owner,
    source: File_Facts,
    valued: map[Decl_Key]struct{},
) {
    ir := source.file.ir
    made, copies := made_locals(source)
    writes := make(map[u32]IR_Write, len(ir.writes), context.temp_allocator)
    for write in ir.writes {
        writes[write.field] = write
    }
    for item in ir.items {
        assert(item.owner < u32(len(ir.decls)))
        if item.kind != .Selector || ir.decls[item.owner].is_test {
            continue
        }
        entity, resolved := resolve_item(source.sem, source.sem_id, item)
        if !resolved || entity_kind(source.sem, entity) != .Field {
            continue
        }
        field, declared := declared_at(owners, source.sem, source.sem.entities[entity])
        if !declared {
            continue
        }
        d := ir.decls[item.owner]
        write, written := writes[item.ident_offset]
        written &&= d.kind == .Proc && calls_a_builtin(source, write)
        written_here := written && write.base != NO_OFFSET
        if written_here && is_made(source, made, write.base) {
            continue
        }
        copied := written_here && write.direct && is_made(source, copies, write.base)
        if copied && holds_the_struct(facts^, source, write.base, field) {
            continue
        }
        user := Decl_Key{source.file.path, d.start}
        literal := enclosing_literal(ir, source.file.path, item.offset)
        use := Field_Use {
            field      = field,
            user       = user,
            literal    = literal,
            in_package = source.index,
            write      = written,
            global     = written_here && is_package_variable(source, write.base),
            forced     = is_forced(source, d, item.offset, valued),
        }
        _, _ = append(&facts.uses, use)
        if d.kind == .Proc && user not_in facts.procs {
            facts.procs[user] = new_homes(d.name, facts.allocator)
        }
    }
}

@(private = "file", require_results)
is_forced :: proc(
    source: File_Facts,
    d: IR_Decl,
    offset: u32,
    valued: map[Decl_Key]struct{},
) -> bool {
    return(
        d.is_init ||
        in_callback(source.file.ir.callbacks[:], offset) ||
        Decl_Key{source.file.path, d.name_offset} in valued \
    )
}

@(private = "file", require_results)
in_callback :: proc(callbacks: []IR_Range, offset: u32) -> bool {
    for range in callbacks {
        if range.from <= offset && offset < range.to {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
is_package_variable :: proc(source: File_Facts, use: u32) -> bool {
    entity := resolve_at(source.sem, source.sem_id, use) or_return
    e := source.sem.entities[entity]
    return e.kind == .Variable && e.pkg != ""
}

@(private = "file", require_results)
enclosing_literal :: proc(ir: IR_File, path: string, offset: u32) -> (literal: Decl_Key) {
    for use in ir.type_uses {
        if use.from <= offset && offset < use.to {
            literal = {path, use.from}
        }
    }
    return
}

@(private = "file", require_results)
made_locals :: proc(source: File_Facts) -> (made, copies: map[u32]struct{}) {
    made = make(map[u32]struct{}, len(source.file.ir.made), context.temp_allocator)
    copies = make(map[u32]struct{}, len(source.file.ir.copies), context.temp_allocator)
    for name in source.file.ir.copies {
        copies[name] = {}
    }
    for local in source.file.ir.made {
        if local.from == NO_OFFSET || is_made(source, made, local.from) {
            made[local.name] = {}
        }
    }
    return
}

@(private = "file", require_results)
is_made :: proc(source: File_Facts, made: map[u32]struct{}, use: u32) -> bool {
    entity, resolved := resolve_at(source.sem, source.sem_id, use)
    if !resolved {
        return false
    }
    e := source.sem.entities[entity]
    return e.file == source.sem_id && e.offset in made
}

@(private = "file", require_results)
holds_the_struct :: proc(
    facts: Field_Facts,
    source: File_Facts,
    use: u32,
    field: Decl_Key,
) -> bool {
    entity := resolve_at(source.sem, source.sem_id, use) or_return
    type := entity_type(source.sem, entity) or_return
    assert(type < u32(len(source.sem.types)))
    text := source.sem.types[type].text
    if open := strings.index_byte(text, '('); open >= 0 {
        text = text[:open]
    }
    owner := facts.field_structs[field] or_return
    declared := facts.types[{facts.type_packages[owner], text}] or_return
    return declared == owner
}

@(private = "file", require_results)
calls_a_builtin :: proc(source: File_Facts, write: IR_Write) -> bool {
    if write.callee == NO_OFFSET {
        return true
    }
    entity, resolved := resolve_at(source.sem, source.sem_id, write.callee)
    if !resolved {
        return false
    }
    e := source.sem.entities[entity]
    return e.kind == .Builtin || e.pkg == "runtime"
}

add_field_leak_findings :: proc(
    packages: []Package,
    result: ^Result,
    facts: Field_Facts,
    tangled: map[Decl_Key]u32,
    scratch: runtime.Allocator,
) {
    writers := make(map[Decl_Key]string, 0, scratch)
    seen_outside := make(map[Decl_Key]struct{}, 0, scratch)
    used_by_own := make(map[Decl_Key]struct{}, 0, scratch)
    reaches := make(map[Decl_Key]Reach, 0, scratch)
    for use in facts.uses {
        type, known := facts.field_structs[use.field]
        if !known {
            continue
        }
        homes := facts.procs[use.user]
        literal := facts.procs[use.literal]
        if is_own_proc(homes, type) || is_own_proc(literal, type) {
            used_by_own[type] = {}
        }

        if is_inside(facts, homes, type, &reaches) ||
           is_inside(facts, literal, type, &reaches) ||
           shares_a_tangle(tangled, homes.owned, type) ||
           shares_a_tangle(tangled, literal.owned, type) {
            continue
        }
        seen_outside[use.field] = {}
        if use.write && use.field not_in writers && !is_exempt_use(facts, use, type) {
            writers[use.field] = homes.name
        }
    }
    for s in facts.structs {
        if s.key not_in used_by_own || !has_unseen_field(s, seen_outside) {
            continue
        }
        assert(s.package_index < u32(len(packages)))
        for finding in struct_leaks(s, writers, scratch) {
            add_rule_finding(result, &packages[s.package_index], finding)
        }
    }
}

@(private = "file", require_results)
is_exempt_use :: proc(facts: Field_Facts, use: Field_Use, type: Decl_Key) -> bool {
    if use.forced {
        return true
    }
    return use.global && use.in_package == facts.type_packages[type]
}

@(private = "file", require_results)
shares_a_tangle :: proc(tangled: map[Decl_Key]u32, owned, type: Decl_Key) -> bool {
    a, owner_is_tangled := tangled[owned]
    b, type_is_tangled := tangled[type]
    return owner_is_tangled && type_is_tangled && a == b
}

@(private = "file", require_results)
is_own_proc :: proc(homes: Proc_Homes, type: Decl_Key) -> bool {
    takes := homes.owned == type || homes.batch == type
    return takes && !slice.contains(homes.returned[:], type)
}

@(private = "file", require_results)
has_unseen_field :: proc(s: Judged_Struct, seen_outside: map[Decl_Key]struct{}) -> bool {
    for member in s.ir.members {
        named := member.name != "" && member.name != "_"
        if member.owner == s.index &&
           named &&
           (Decl_Key{s.file, member.offset}) not_in seen_outside {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
struct_leaks :: proc(
    s: Judged_Struct,
    writers: map[Decl_Key]string,
    scratch: runtime.Allocator,
) -> []Finding {
    findings := make([dynamic]Finding, scratch)
    for member in s.ir.members {
        writer, written := writers[{s.file, member.offset}]
        if member.owner != s.index || !written {
            continue
        }
        finding := Finding {
            path    = s.file,
            line    = s.decl.first_line,
            col     = s.decl.col,
            rule    = .Field_Leak,
            message = fmt.aprintf(
                "field `%s` of `%s` is mutated outside `%s`, by `%s`",
                member.name,
                s.decl.name,
                s.decl.name,
                writer,
                allocator = context.allocator,
            ),
            decl    = s.decl.name,
        }
        _, _ = append(&findings, finding)
    }
    return findings[:]
}

@(private = "file", require_results)
is_inside :: proc(
    facts: Field_Facts,
    homes: Proc_Homes,
    type: Decl_Key,
    reaches: ^map[Decl_Key]Reach,
) -> bool {
    if homes.batch == type ||
       slice.contains(homes.returned[:], type) ||
       slice.contains(homes.cast_to[:], type) {
        return true
    }
    if homes.owned == {} {
        return false
    }
    if homes.owned not_in reaches {
        allocator := reaches.allocator
        reach := Reach {
            seen = make(map[Decl_Key]struct{}, 0, allocator),
            open = make([dynamic]Decl_Key, allocator),
        }
        _, _ = append(&reach.open, homes.owned)
        reaches[homes.owned] = reach
    }
    return holds_type(facts.holds, &reaches[homes.owned], type)
}

@(private = "file", require_results)
holds_type :: proc(holds: map[Decl_Key][dynamic]Decl_Key, reach: ^Reach, type: Decl_Key) -> bool {
    if type in reach.seen {
        return true
    }
    for len(reach.open) > 0 {
        next := pop(&reach.open)
        if next in reach.seen {
            continue
        }
        reach.seen[next] = {}
        for held in holds[next] {
            _, _ = append(&reach.open, held)
        }
        if next == type {
            return true
        }
    }
    return false
}
