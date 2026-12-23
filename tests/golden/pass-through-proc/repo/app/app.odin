package app

import "core:fmt"

add :: proc(a: int, b: int) -> int {
    return a + b
}

plain_forward :: proc(a: int, b: int) {
    add(a, b)
}

return_forward :: proc(a: int, b: int) -> int {
    return add(a, b)
}

qualified_forward :: proc(a: int) {
    fmt.println(a)
}

@(private)
private_forward :: proc(a: int, b: int) {
    add(a, b)
}
