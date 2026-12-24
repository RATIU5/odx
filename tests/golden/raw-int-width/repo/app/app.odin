package app

import "core:c"

Id :: distinct int

Kind :: enum uint {
    None,
}

Table :: struct {
    ids:   []Id,
    bytes: uintptr,
    size:  c.int,
}

count :: proc(table: ^Table) -> (total: int) {
    cursor: uint
    total = size_of(int) * i64_of(cursor)
    return total + len(table.ids)
}

i64_of :: proc(n: uint) -> int {
    return int(n)
}

holds_int :: proc(value: any) -> bool {
    _, ok := value.(int)
    return ok
}

tag_of :: proc(value: any) -> u8 {
    switch _ in value {
    case int:
        return 1
    case uint, uintptr:
        return 2
    case ^int:
        return 3
    }
    return 0
}
