package app

temporary :: proc(n: int, allocator := context.temp_allocator) -> []int {
    return make([]int, n, allocator)
}

heaped :: proc(n: int, allocator := context.allocator) -> []int {
    return make([]int, n, allocator)
}

uses :: proc(n: int) {
    a := temporary(n)
    b := heaped(n)
    _, _ = len(a), len(b)
}
