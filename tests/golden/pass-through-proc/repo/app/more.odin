package app

import "core:fmt"
import "core:testing"

reordered :: proc(a: int, b: int) -> int {
    return add(b, a)
}

literal :: proc(a: int) -> int {
    return add(a, 1)
}

extra :: proc(a: int) -> int {
    return add(a, a)
}

two_statements :: proc(a: int, b: int) -> int {
    c := add(a, b)
    return add(c, b)
}

does_more :: proc(a: int, b: int) -> int {
    return add(a, b) + 1
}

no_parameters :: proc() -> int {
    return add(1, 2)
}

show_int :: proc(a: int) {
    fmt.println("int", a)
}

show_string :: proc(a: string) {
    fmt.println("string", a)
}

member :: proc(a: int) {
    show_int(a)
}

other_member :: proc(a: string) {
    show_string(a)
}

group :: proc {
    member,
    other_member,
}

helper :: proc(t: ^testing.T) {
    testing.expect(t, true)
}

@(test)
a_test :: proc(t: ^testing.T) {
    helper(t)
}

@(export)
exported :: proc(a: int, b: int) -> int {
    return add(a, b)
}

inlined :: #force_inline proc(a: int, b: int) -> int {
    return add(a, b)
}

raw_add :: proc "c" (a: int, b: int) -> int {
    return a + b
}

c_forward :: proc "c" (a: int, b: int) -> int {
    return raw_add(a, b)
}

poly_add :: proc(a: $T, b: T) -> T {
    return a
}

poly_forward :: proc(a: $T, b: T) -> T {
    return poly_add(a, b)
}

ints :: proc(values: []int) {
    fmt.println("ints", values)
}

variadic :: proc(values: ..int) {
    ints(values)
}

defaulted :: proc(a: int, b: int = 2) -> int {
    return add(a, b)
}

to_u32 :: proc(a: int) -> u32 {
    return u32(a)
}

to_f64 :: proc(a: int) -> f64 {
    return f64(a)
}
