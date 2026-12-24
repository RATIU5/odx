package odx

import "base:runtime"
import "core:fmt"
import "core:strings"

@(private = "file")
Limit_Use :: enum u8 {
    Conditioned,
    Claimed,
}

@(private = "file")
Limit_Const :: struct {
    file:            u32,
    at:              u32,
    uses:            bit_set[Limit_Use],
    is_defined:      bool,
    is_typed_number: bool,
    is_enum:         bool,
}

@(private = "file")
Limit_Mention :: struct {
    file:     u32,
    at:       u32,
    resolved: bool,
}

Static_Limits :: struct {
    constants: [dynamic]Limit_Const,
    declared:  map[Name_At]u32,
    named:     map[string][dynamic]u32,
    mentions:  [dynamic]Limit_Mention,
}

@(require_results)
static_limit_facts :: proc(pkg: Package, allocator: runtime.Allocator) -> (facts: Static_Limits) {
    facts.constants = make([dynamic]Limit_Const, allocator)
    facts.declared = make(map[Name_At]u32, 0, allocator)
    facts.named = make(map[string][dynamic]u32, 0, allocator)
    facts.mentions = make([dynamic]Limit_Mention, allocator)
    for file, fi in pkg.files {
        for c, i in file.ir.constants {
            node := u32(len(facts.constants))
            facts.declared[{u32(fi), c.name_offset}] = node
            if c.name not_in facts.named {
                facts.named[c.name] = make([dynamic]u32, allocator)
            }
            _, _ = append(&facts.named[c.name], node)
            _, _ = append(&facts.constants, Limit_Const{file = u32(fi), at = u32(i)})
        }
        for i in 0 ..< len(file.ir.mentions) {
            _, _ = append(&facts.mentions, Limit_Mention{u32(fi), u32(i), false})
        }
    }
    return
}

add_static_limit_refs :: proc(
    facts: ^Static_Limits,
    pkg: Package,
    sem: Semantics,
    root: string,
    allocator: runtime.Allocator,
) {
    assert(len(facts.constants) == len(facts.declared))
    ids := make([]u32, len(pkg.files), allocator)
    files := make(map[u32]u32, len(pkg.files), allocator)
    for file, i in pkg.files {
        id, mapped := sem_file_index(sem, root, file)
        ids[i] = id if mapped else NO_SEMANTIC
        if mapped {
            files[id] = u32(i)
        }
    }
    for &c in facts.constants {
        id := ids[c.file]
        if id == NO_SEMANTIC {
            continue
        }
        declared := pkg.files[c.file].ir.constants[c.at]
        for ref in refs_at(sem, id, declared.name_offset) {
            c.is_defined = true
            type, typed := entity_type(sem, ref.entity)
            if !typed {
                continue
            }
            text := sem.types[type].text
            if is_number_type(text) {
                c.is_typed_number = true
            } else if declared.is_number {
                c.is_enum ||= every_type_named(sem, text, is_enum_type)
            }
        }
    }
    for &mention in facts.mentions {
        id := ids[mention.file]
        if id == NO_SEMANTIC {
            continue
        }
        m := pkg.files[mention.file].ir.mentions[mention.at]
        for ref in refs_at(sem, id, m.offset) {
            mention.resolved = true
            e := sem.entities[ref.entity]
            if e.kind != .Constant || e.file == NO_SEMANTIC {
                continue
            }
            target_file, in_package := files[e.file]
            if !in_package {
                continue
            }
            if node, known := facts.declared[{target_file, e.offset}]; known {
                facts.constants[node].uses += {.Claimed if m.is_claimed else .Conditioned}
            }
        }
    }
}

add_static_limit_findings :: proc(found: ^[dynamic]Finding, pkg: Package, facts: ^Static_Limits) {
    for mention in facts.mentions {
        add_uses_by_name(facts, pkg, mention)
    }
    for c, i in facts.constants {
        file := pkg.files[c.file]
        if !file.parsed || file.ir.degraded || c.uses != {.Conditioned} {
            continue
        }
        if !is_number(pkg, facts^, u32(i)) {
            continue
        }
        declared := file.ir.constants[c.at]
        message := fmt.aprintf(
            "constant `%s` is used in a condition, and no `assert` or `#assert` names it",
            declared.name,
            allocator = context.allocator,
        )
        finding := Finding {
            path    = file.path,
            line    = declared.line,
            col     = declared.col,
            rule    = .Static_Limits,
            message = message,
        }
        _, _ = append(found, finding)
    }
}

@(private = "file")
add_uses_by_name :: proc(facts: ^Static_Limits, pkg: Package, mention: Limit_Mention) {
    assert(mention.file < u32(len(pkg.files)))
    ir := pkg.files[mention.file].ir
    m := ir.mentions[mention.at]
    is_markable := false
    for node in facts.named[m.name] {
        is_markable ||= !mention.resolved || !facts.constants[node].is_defined
    }
    if !is_markable {
        return
    }
    seen, found := find_constant(pkg, facts^, m.name, mention.file)
    local := IR_Item {
        name   = m.name,
        owner  = m.owner,
        offset = m.offset,
    }
    if !found || is_shadowed(ir.items[:], local, NO_OFFSET) {
        return
    }
    same_file := facts.constants[seen].file == mention.file
    for node in facts.named[m.name] {
        c := &facts.constants[node]
        if mention.resolved && c.is_defined {
            continue
        }
        private := pkg.files[c.file].ir.constants[c.at].is_file_private
        if c.file == mention.file || !same_file && !private {
            c.uses += {.Claimed if m.is_claimed else .Conditioned}
        }
    }
}

@(private = "file", require_results)
find_constant :: proc(
    pkg: Package,
    facts: Static_Limits,
    name: string,
    from: u32,
) -> (
    node: u32,
    found: bool,
) {
    for candidate in facts.named[name] {
        c := facts.constants[candidate]
        if c.file == from {
            return candidate, true
        }
        if !found && !pkg.files[c.file].ir.constants[c.at].is_file_private {
            node, found = candidate, true
        }
    }
    return
}

@(private = "file", require_results)
is_number :: proc(pkg: Package, facts: Static_Limits, node: u32) -> bool {
    at := node
    for _ in 0 ..< len(facts.constants) {
        c := facts.constants[at]
        declared := pkg.files[c.file].ir.constants[c.at]
        if c.is_enum {
            return false
        }
        if declared.is_number || c.is_typed_number {
            return true
        }
        next, found := find_constant(pkg, facts, declared.ref, c.file)
        if !found {
            return false
        }
        at = next
    }
    return false
}

@(require_results)
is_number_type :: proc(text: string) -> bool {
    switch strings.trim_suffix(strings.trim_suffix(text, "le"), "be") {
    case "untyped integer", "untyped float", "untyped complex", "untyped quaternion":
        return true
    case "int", "uint", "uintptr", "f16", "f32", "f64":
        return true
    case "i8", "i16", "i32", "i64", "i128", "u8", "u16", "u32", "u64", "u128":
        return true
    case "complex32", "complex64", "complex128":
        return true
    case "quaternion64", "quaternion128", "quaternion256":
        return true
    }
    return false
}
