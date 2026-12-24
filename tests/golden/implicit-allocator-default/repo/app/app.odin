package app

temporary :: proc(n: i64, allocator := context.temp_allocator) -> []i64 {
    return make([]i64, n, allocator)
}

heaped :: proc(n: i64, allocator := context.allocator) -> []i64 {
    return make([]i64, n, allocator)
}

uses :: proc(n: i64) {
    a := temporary(n)
    b := heaped(n)
    _, _ = len(a), len(b)
}
