package app

import "core:fmt"
import "core:testing"

reordered :: proc(a: i64, b: i64) -> i64 {
    return add(b, a)
}

literal :: proc(a: i64) -> i64 {
    return add(a, 1)
}

extra :: proc(a: i64) -> i64 {
    return add(a, a)
}

two_statements :: proc(a: i64, b: i64) -> i64 {
    c := add(a, b)
    return add(c, b)
}

does_more :: proc(a: i64, b: i64) -> i64 {
    return add(a, b) + 1
}

no_parameters :: proc() -> i64 {
    return add(1, 2)
}

show_int :: proc(a: i64) {
    fmt.println("int", a)
}

show_string :: proc(a: string) {
    fmt.println("string", a)
}

member :: proc(a: i64) {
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
exported :: proc(a: i64, b: i64) -> i64 {
    return add(a, b)
}

inlined :: #force_inline proc(a: i64, b: i64) -> i64 {
    return add(a, b)
}

raw_add :: proc "c" (a: i64, b: i64) -> i64 {
    return a + b
}

c_forward :: proc "c" (a: i64, b: i64) -> i64 {
    return raw_add(a, b)
}

poly_add :: proc(a: $T, b: T) -> T {
    return a
}

poly_forward :: proc(a: $T, b: T) -> T {
    return poly_add(a, b)
}

ints :: proc(values: []i64) {
    fmt.println("ints", values)
}

variadic :: proc(values: ..i64) {
    ints(values)
}

defaulted :: proc(a: i64, b: i64 = 2) -> i64 {
    return add(a, b)
}

to_u32 :: proc(a: i64) -> u32 {
    return u32(a)
}

to_f64 :: proc(a: i64) -> f64 {
    return f64(a)
}
