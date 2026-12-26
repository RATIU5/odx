package odx

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:unicode"

Proc_Use :: struct {
    path:    string,
    offset:  u32,
    is_test: bool,
}

Unused_Facts :: struct {
    uses:      map[Decl_Key][dynamic]Proc_Use,
    imported:  map[u32]struct{},
    compiled:  map[string]struct{},
    mentioned: map[string]struct{},
    texts:     map[string]string,
}

@(require_results)
unused_facts :: proc(allocator: runtime.Allocator) -> Unused_Facts {
    return {
        uses = make(map[Decl_Key][dynamic]Proc_Use, 0, allocator),
        imported = make(map[u32]struct{}, 0, allocator),
        compiled = make(map[string]struct{}, 0, allocator),
        mentioned = make(map[string]struct{}, 0, allocator),
        texts = make(map[string]string, 0, allocator),
    }
}

add_unused_facts :: proc(
    facts: ^Unused_Facts,
    owners: map[string]File_Owner,
    sem: Semantics,
    allocator: runtime.Allocator,
) {
    for path in sem.files {
        if owner, in_repo := owners[path]; in_repo {
            facts.compiled[owner.path] = {}
        }
    }
    for ref in sem.refs {
        assert(ref.entity < u32(len(sem.entities)))
        e := sem.entities[ref.entity]
        if e.file == NO_SEMANTIC || ref.file == e.file && ref.offset == e.offset {
            continue
        }
        home, home_in_repo := owners[sem.files[e.file]]
        user, user_in_repo := owners[sem.files[ref.file]]
        if !home_in_repo || !user_in_repo {
            continue
        }
        if home.package_index != user.package_index {
            facts.imported[home.package_index] = {}
        }
        if e.kind == .Procedure {
            add_proc_use(
                facts,
                {home.path, e.offset},
                {user.path, ref.offset, user.is_test},
                allocator,
            )
        }
    }
    for range in sem.inactive {
        owner, in_repo := owners[sem.files[range.file]]
        if in_repo {
            text := repo_text(facts, owner.path, sem.files[range.file], allocator)
            add_inactive_names(facts, text, range, allocator)
        }
    }
}

@(private = "file")
add_proc_use :: proc(
    facts: ^Unused_Facts,
    key: Decl_Key,
    use: Proc_Use,
    allocator: runtime.Allocator,
) {
    if key not_in facts.uses {
        facts.uses[key] = make([dynamic]Proc_Use, allocator)
    }
    uses := &facts.uses[key]
    _, _ = append(uses, use)
}

@(private = "file", require_results)
repo_text :: proc(
    facts: ^Unused_Facts,
    key, path: string,
    allocator: runtime.Allocator,
) -> string {
    if text, cached := facts.texts[key]; cached {
        return text
    }
    data, err := os.read_entire_file(path, allocator)
    text := string(data) if err == nil else ""
    facts.texts[key] = text
    return text
}

@(private = "file")
add_inactive_names :: proc(
    facts: ^Unused_Facts,
    text: string,
    range: Sem_Range,
    allocator: runtime.Allocator,
) {
    assert(range.start <= range.end)
    if range.end > u32(len(text)) {
        return
    }
    inside := text[range.start:range.end]
    names := strings.fields_proc(inside, is_not_identifier, context.temp_allocator)
    for name in names {
        mention(facts, name, allocator)
    }
    if len(names) == 1 && names[0] == strings.trim_space(inside) && text[range.end:] != "" {
        after := text[range.end:]
        if after[0] == '.' {
            following := strings.fields_proc(
                after[1:min(len(after), 65)],
                is_not_identifier,
                context.temp_allocator,
            )
            if len(following) > 0 {
                mention(facts, following[0], allocator)
            }
        }
    }
}

@(private = "file")
mention :: proc(facts: ^Unused_Facts, name: string, allocator: runtime.Allocator) {
    if name not_in facts.mentioned {
        facts.mentioned[strings.clone(name, allocator)] = {}
    }
}

@(private = "file", require_results)
is_not_identifier :: proc(r: rune) -> bool {
    return !(r == '_' || unicode.is_letter(r) || unicode.is_digit(r))
}

add_unused_proc_findings :: proc(
    packages: []Package,
    result: ^Result,
    facts: Unused_Facts,
    scratch: runtime.Allocator,
) {
    found := make([dynamic]Finding, scratch)
    for &pkg, i in packages {
        clear(&found)
        imported := u32(i) in facts.imported
        for file in pkg.files {
            if is_source_to_judge(file) && file.path in facts.compiled {
                check_unused_procs(&found, file, facts, imported)
            }
        }
        for finding in found {
            add_rule_finding(result, &pkg, finding)
        }
    }
}

@(private = "file")
check_unused_procs :: proc(
    found: ^[dynamic]Finding,
    file: Source_File,
    facts: Unused_Facts,
    imported: bool,
) {
    for d in file.ir.decls {
        if !is_unused_candidate(d) || d.name in facts.mentioned {
            continue
        }
        outside, tests := count_uses(facts, file.path, d)
        if outside > 0 || tests == 0 && (!imported || d.privacy != .Public) {
            continue
        }
        message := fmt.aprintf("`%s` is never used", d.name, allocator = context.allocator)
        if tests > 0 {
            message = fmt.aprintf(
                "`%s` is used only by tests",
                d.name,
                allocator = context.allocator,
            )
        }
        line := 1 + u32(strings.count(file.ir.source[:d.name_offset], "\n"))
        pos := source_position_at(file.ir.source, d.name_offset, line)
        finding := Finding {
            path    = file.path,
            line    = line,
            col     = pos,
            rule    = .Unused_Proc,
            message = message,
        }
        _, _ = append(found, finding)
    }
}

@(private = "file", require_results)
is_unused_candidate :: proc(d: IR_Decl) -> bool {
    declares_proc := d.kind == .Proc && d.has_body && d.parent == NO_DECL
    plain := !d.is_test && !d.has_other_attribute && !d.is_generic
    return declares_proc && plain && d.name != "main"
}

@(private = "file", require_results)
count_uses :: proc(facts: Unused_Facts, path: string, d: IR_Decl) -> (outside, tests: u32) {
    for use in facts.uses[{path, d.name_offset}] {
        within_itself := use.path == path && use.offset >= d.start && use.offset < d.end
        if use.is_test {
            tests += 1
        } else if !within_itself {
            outside += 1
        }
    }
    return
}

@(private = "file", require_results)
source_position_at :: proc(source: string, offset, line: u32) -> u32 {
    _, col := source_position(source, {offset = int(offset), line = int(line)})
    return col
}
