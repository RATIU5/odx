package odx

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strings"

SEMANTICS_VERSION :: 1
NO_SEMANTIC :: max(u32)

Sem_Kind :: enum u8 {
    Other,
    Variable,
    Constant,
    Nil,
    Type,
    Procedure,
    Field,
    Label,
    Parameter,
    Import,
    Builtin,
    Group,
}

Sem_Type :: struct {
    text:         string,
    first_result: u32,
    result_count: u32,
}

Sem_Entity :: struct {
    name:        string,
    pkg:         string,
    file:        u32,
    offset:      u32,
    type:        u32,
    first_field: u32,
    field_count: u32,
    kind:        Sem_Kind,
}

Sem_Field :: struct {
    name:   string,
    offset: u32,
}

Sem_Ref :: struct {
    file:   u32,
    offset: u32,
    entity: u32,
}

Semantics :: struct {
    files:    []string,
    types:    []Sem_Type,
    results:  []string,
    entities: []Sem_Entity,
    fields:   []Sem_Field,
    refs:     []Sem_Ref,
    file_ids: map[string]u32,
}

@(private = "file")
Raw_Field :: struct {
    name:   string,
    offset: int,
}

@(private = "file")
Raw_Entity :: struct {
    name:   string,
    kind:   string,
    pkg:    string,
    file:   int,
    offset: int,
    type:   int,
    fields: []Raw_Field,
}

@(private = "file")
Raw_Exported :: struct {
    file:        int,
    uses:        []int,
    definitions: []int,
}

@(private = "file")
Raw_Semantics :: struct {
    version:  int,
    files:    []string,
    types:    []string,
    entities: []Raw_Entity,
    exported: []Raw_Exported,
}

@(require_results)
load_semantics :: proc(path: string, allocator: runtime.Allocator) -> (sem: Semantics, ok: bool) {
    data, read_err := os.read_entire_file(path, allocator)
    if read_err != nil {
        return {}, false
    }
    raw: Raw_Semantics
    if json.unmarshal(data, &raw, allocator = allocator) != nil ||
       raw.version != SEMANTICS_VERSION {
        return {}, false
    }
    sem.files = raw.files
    sem.file_ids = make(map[string]u32, len(raw.files), allocator)
    for file, i in raw.files {
        sem.file_ids[file] = u32(i)
    }
    flatten_types(&sem, raw.types, allocator)
    if !flatten_entities(&sem, raw.entities, allocator) ||
       !flatten_refs(&sem, raw.exported, allocator) {
        return {}, false
    }
    return sem, true
}

@(private = "file")
flatten_types :: proc(sem: ^Semantics, texts: []string, allocator: runtime.Allocator) {
    sem.types = make([]Sem_Type, len(texts), allocator)
    results := make([dynamic]string, allocator)
    for text, i in texts {
        first := len(results)
        parse_results(text, &results)
        sem.types[i] = {text, u32(first), u32(len(results) - first)}
    }
    sem.results = results[:]
}

@(private = "file")
flatten_entities :: proc(
    sem: ^Semantics,
    entities: []Raw_Entity,
    allocator: runtime.Allocator,
) -> bool {
    sem.entities = make([]Sem_Entity, len(entities), allocator)
    fields := make([dynamic]Sem_Field, allocator)
    for e, i in entities {
        file, file_ok := optional_index(e.file, len(sem.files))
        type, type_ok := optional_index(e.type, len(sem.types))
        offset, offset_ok := optional_index(e.offset, int(NO_SEMANTIC))
        if !file_ok || !type_ok || !offset_ok {
            return false
        }
        kind, _ := reflect.enum_from_name(Sem_Kind, e.kind)
        first := u32(len(fields))
        for f in e.fields {
            append(&fields, Sem_Field{f.name, u32(max(f.offset, 0))})
        }
        sem.entities[i] = {e.name, e.pkg, file, offset, type, first, u32(len(e.fields)), kind}
    }
    sem.fields = fields[:]
    return true
}

@(private = "file")
flatten_refs :: proc(
    sem: ^Semantics,
    exported: []Raw_Exported,
    allocator: runtime.Allocator,
) -> bool {
    refs := make([dynamic]Sem_Ref, allocator)
    for e in exported {
        file, file_ok := optional_index(e.file, len(sem.files))
        if !file_ok || file == NO_SEMANTIC {
            return false
        }
        for list in ([2][]int{e.uses, e.definitions}) {
            if len(list) % 2 != 0 {
                return false
            }
            for i := 0; i < len(list); i += 2 {
                assert(i + 1 < len(list))
                offset, offset_ok := optional_index(list[i], int(NO_SEMANTIC))
                entity, entity_ok := optional_index(list[i + 1], len(sem.entities))
                if !offset_ok || !entity_ok || offset == NO_SEMANTIC || entity == NO_SEMANTIC {
                    return false
                }
                append(&refs, Sem_Ref{file, offset, entity})
            }
        }
    }
    slice.stable_sort_by(refs[:], proc(a, b: Sem_Ref) -> bool {
        return a.file < b.file || a.file == b.file && a.offset < b.offset
    })
    sem.refs = refs[:]
    return true
}

@(private = "file")
optional_index :: proc(value, limit: int) -> (index: u32, ok: bool) {
    if value == -1 {
        return NO_SEMANTIC, true
    }
    if value < 0 || value >= limit {
        return 0, false
    }
    return u32(value), true
}

@(private = "file")
parse_results :: proc(text: string, results: ^[dynamic]string) {
    after_proc := strings.trim_prefix(text, "proc")
    if len(after_proc) == len(text) || len(after_proc) == 0 {
        return
    }
    if after_proc[0] != '(' && after_proc[0] != ' ' {
        return
    }
    close := closing_index(text, strings.index_byte(text, '('))
    if close < 0 {
        return
    }
    rest := strings.trim_space(text[close + 1:])
    if !strings.has_prefix(rest, "->") {
        return
    }
    rest = strings.trim_space(rest[2:])
    if !strings.has_prefix(rest, "(") || closing_index(rest, 0) != len(rest) - 1 {
        append(results, rest)
        return
    }
    assert(len(rest) >= 2)
    split_top_level(rest[1:len(rest) - 1], results)
}

@(private = "file")
split_top_level :: proc(text: string, parts: ^[dynamic]string) {
    depth, start := 0, 0
    quoted := false
    for i in 0 ..< len(text) {
        switch text[i] {
        case '"':
            quoted = !quoted
        case '(', '[', '{':
            depth += int(!quoted)
        case ')', ']', '}':
            depth -= int(!quoted)
        case ',':
            if depth == 0 && !quoted {
                append(parts, strings.trim_space(text[start:i]))
                start = i + 1
            }
        }
    }
    append(parts, strings.trim_space(text[start:]))
}

@(require_results)
allocator_param :: proc(
    text: string,
    params: ^[dynamic]string,
) -> (
    index: int,
    variadic_before: bool,
    found: bool,
) {
    open := strings.index_byte(text, '(')
    close := closing_index(text, open)
    if !strings.has_prefix(text, "proc") || close < 0 {
        return 0, false, false
    }
    clear(params)
    split_top_level(text[open + 1:close], params)
    for param, i in params {
        type := param
        if colon := strings.index_byte(param, ':'); colon >= 0 {
            type = strings.trim_space(param[colon + 1:])
        }
        if type == "Allocator" || strings.has_suffix(type, ".Allocator") {
            return i, variadic_before, true
        }
        variadic_before ||= strings.has_prefix(strings.trim_prefix(type, "#c_vararg "), "..")
    }
    return 0, false, false
}

@(private = "file")
closing_index :: proc(text: string, open: int) -> int {
    if open < 0 || open >= len(text) {
        return -1
    }
    depth := 0
    quoted := false
    for i in open ..< len(text) {
        switch text[i] {
        case '"':
            quoted = !quoted
        case '(', '[', '{':
            depth += int(!quoted)
        case ')', ']', '}':
            if !quoted {
                depth -= 1
                if depth == 0 {
                    return i
                }
            }
        }
    }
    return -1
}

sem_file_index :: proc(sem: Semantics, repo_root: string, file: Source_File) -> (u32, bool) {
    index, found := sem.file_ids[fmt.tprintf("%s/%s", repo_root, file.path)]
    if !found && file.link_target != "" {
        index, found = sem.file_ids[file.link_target]
    }
    return index, found
}

resolve_at :: proc(sem: Semantics, file, offset: u32) -> (entity: u32, found: bool) {
    lo := ref_index(sem, file, offset)
    if lo < len(sem.refs) && sem.refs[lo].file == file && sem.refs[lo].offset == offset {
        return sem.refs[lo].entity, true
    }
    return NO_SEMANTIC, false
}

@(require_results)
ref_index :: proc(sem: Semantics, file, offset: u32) -> int {
    lo, hi := 0, len(sem.refs)
    for lo < hi {
        mid := lo + (hi - lo) / 2
        assert(mid < len(sem.refs))
        ref := sem.refs[mid]
        if ref.file < file || ref.file == file && ref.offset < offset {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    return lo
}

resolve_item :: proc(sem: Semantics, file: u32, item: IR_Item) -> (entity: u32, found: bool) {
    if item.ident_offset == NO_OFFSET {
        return NO_SEMANTIC, false
    }
    return resolve_at(sem, file, item.ident_offset)
}

entity_kind :: proc(sem: Semantics, entity: u32) -> Sem_Kind {
    return sem.entities[entity].kind
}

entity_type :: proc(sem: Semantics, entity: u32) -> (type: u32, found: bool) {
    type = sem.entities[entity].type
    return type, type != NO_SEMANTIC
}

proc_results :: proc(sem: Semantics, entity: u32) -> []string {
    type, found := entity_type(sem, entity)
    if !found {
        return nil
    }
    t := sem.types[type]
    return sem.results[t.first_result:t.first_result + t.result_count]
}

entity_fields :: proc(sem: Semantics, entity: u32) -> []Sem_Field {
    e := sem.entities[entity]
    return sem.fields[e.first_field:e.first_field + e.field_count]
}
