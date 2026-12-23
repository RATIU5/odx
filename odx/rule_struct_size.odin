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
                    "packed struct `%s` needs `#assert(size_of(%s) == N)` to pin its size",
                    d.name,
                    d.name,
                    allocator = file.findings.allocator,
                )
                finding := Finding {
                    path    = file.path,
                    line    = int(d.first_line),
                    col     = int(d.col),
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
            if item.kind == .Assert && mentions_size_of(item.text, d.name) {
                return false
            }
        }
    }
    return true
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
