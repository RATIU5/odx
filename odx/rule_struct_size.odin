package odx

import "core:fmt"

check_struct_size_asserts :: proc(packages: []Package) {
    for &pkg in packages {
        for &file in pkg.files {
            if !file.parsed || file.ir.degraded {
                continue
            }
            for d in file.ir.decls {
                if !is_unpinned_packed_struct(pkg, d) {
                    continue
                }
                message := fmt.aprintf(
                    "packed struct `%s` has no assert on `size_of(%s)`",
                    d.name,
                    d.name,
                    allocator = file.findings.allocator,
                )
                finding := Finding {
                    path    = file.path,
                    line    = d.first_line,
                    col     = d.col,
                    rule    = .Struct_Size_Assert,
                    message = message,
                }
                add_file_finding(&file, finding)
            }
        }
    }
}

@(private = "file", require_results)
is_unpinned_packed_struct :: proc(pkg: Package, d: IR_Decl) -> bool {
    packed := d.kind == .Struct && d.is_packed && !d.is_generic && d.parent == NO_DECL
    if !packed {
        return false
    }
    for file in pkg.files {
        for item in file.ir.items {
            if item.kind != .Assert {
                continue
            }
            if mentions_size_of(item.text, d.name) || names_its_size(pkg, item.text, d.name) {
                return false
            }
        }
    }
    return true
}

@(private = "file", require_results)
names_its_size :: proc(pkg: Package, text, name: string) -> bool {
    for file in pkg.files {
        for d in file.ir.decls {
            if d.kind != .Const || d.parent != NO_DECL || !mentions_word(text, d.name) {
                continue
            }
            assert(d.start <= d.end)
            if mentions_size_of(file.ir.source[d.start:d.end], name) {
                return true
            }
        }
    }
    return false
}

@(private = "file", require_results)
mentions_word :: proc(text, word: string) -> bool {
    for i in 0 ..< u32(len(text)) {
        if !has_prefix_at(text, i, word) || (i > 0 && is_name_byte(text[i - 1])) {
            continue
        }
        end := u64(i) + u64(len(word))
        if end >= u64(len(text)) || !is_name_byte(text[end]) {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
mentions_size_of :: proc(text, name: string) -> bool {
    for i in 0 ..< u32(len(text)) {
        if !has_prefix_at(text, i, "size_of") || (i > 0 && is_name_byte(text[i - 1])) {
            continue
        }
        assert(i + len("size_of") <= u32(len(text)))
        at := skip_spaces(text, i + len("size_of"))
        if at >= u32(len(text)) || text[at] != '(' {
            continue
        }
        at = skip_spaces(text, at + 1)
        if !has_prefix_at(text, at, name) {
            continue
        }
        at = skip_spaces(text, at + u32(len(name)))
        if at < u32(len(text)) && text[at] == ')' {
            return true
        }
    }
    return false
}

@(private = "file", require_results)
has_prefix_at :: proc(text: string, at: u32, prefix: string) -> bool {
    return u64(at) + u64(len(prefix)) <= u64(len(text)) && text[at:][:len(prefix)] == prefix
}

@(private = "file", require_results)
skip_spaces :: proc(text: string, from: u32) -> u32 {
    at := from
    for at < u32(len(text)) && (text[at] == ' ' || text[at] == '\t') {
        at += 1
    }
    return at
}

@(private = "file", require_results)
is_name_byte :: proc(b: u8) -> bool {
    switch b {
    case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '_', 0x80 ..= 0xff:
        return true
    }
    return false
}
