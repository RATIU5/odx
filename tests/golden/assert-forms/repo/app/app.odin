package app

import rt "base:runtime"
import f "core:fmt"
import "core:fmt"
import "core:log"

LIMIT_A :: 4
LIMIT_B :: 4
LIMIT_C :: 4
LIMIT_D :: 4
LIMIT_E :: 4
LIMIT_F :: 4

claim :: proc(n: u32) {
    assert_contextless(n <= LIMIT_A)
    fmt.assertf(n <= LIMIT_B, "cap")
    f.ensuref(n <= LIMIT_C, "cap")
    log.assert(n <= LIMIT_D)
    rt.ensure_contextless(n <= LIMIT_E)
    #assert(LIMIT_F > 0)
}

used :: proc(n: u32) -> bool {
    if n < LIMIT_A || n < LIMIT_B || n < LIMIT_C {
        return true
    }
    if n < LIMIT_D || n < LIMIT_E || n < LIMIT_F {
        return true
    }
    return false
}

pop_one :: proc(s: ^[dynamic]u32) -> bool {
    return pop(s) > 0
}

pure :: proc(s: ^[dynamic]u32) {
    assert(pop_one(s))
    assert_contextless(pop_one(s))
    fmt.assertf(pop_one(s), "x")
    f.assertf(pop_one(s), "x")
    log.assert(pop_one(s))
    log.assertf(pop_one(s), "x")
    rt.assert(pop_one(s))
    ensure_contextless(pop_one(s))
    ensure(pop_one(s))
    fmt.ensuref(pop_one(s), "x")
}

split :: proc(n: u32) {
    assert(n > 0 && n < 4)
    assert_contextless(n > 0 && n < 4)
    ensure_contextless(n > 0 && n < 4)
    fmt.assertf(n > 0 && n < 4, "x")
    log.ensure(n > 0 && n < 4)
    rt.assert(n > 0 && n < 4)
    #assert(true && true)
}

My_Error :: enum {
    None,
    Bad,
}

fail :: proc() -> My_Error {
    return .None
}

on_error :: proc(os_args: []string) {
    assert(fail() == .None)
    assert_contextless(fail() == .None)
    fmt.assertf(fail() == .None, "x")
    log.assert(fail() == .None)
    log.assertf(fail() == .None, "x")
    rt.assert(fail() == .None)
    fmt.assertf(len(os_args) > 0, "%v", fail())
    ensure(fail() == .None)
}

dense :: proc(xs: []u32) -> u32 {
    rt.assert(len(xs) > 0)
    return xs[0] + xs[1] * xs[2] + xs[3] * xs[4]
}
