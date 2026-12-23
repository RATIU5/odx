package app

import "core:fmt"

add :: proc(a: i64, b: i64) -> i64 {
    return a + b
}

plain_forward :: proc(a: i64, b: i64) {
    add(a, b)
}

return_forward :: proc(a: i64, b: i64) -> i64 {
    return add(a, b)
}

qualified_forward :: proc(a: i64) {
    fmt.println(a)
}

@(private)
private_forward :: proc(a: i64, b: i64) {
    add(a, b)
}
