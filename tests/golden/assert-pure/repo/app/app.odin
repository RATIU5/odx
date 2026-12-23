package app

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"

Stack :: struct {
    n: i64,
}

pop_item :: proc(s: ^Stack) -> i64 {
    return s.n
}

is_ok :: proc(x: i64) -> bool {
    return x > 0
}

in_range :: proc(x: i64, a: runtime.Allocator) -> bool {
    return x > 0
}

bump :: proc(x: ^i64) -> bool {
    x^ += 1
    return true
}

#assert(size_of(i64) == 8)

pure :: proc(xs: []i64, text: string, x: i64) {
    assert(len(xs) > 0)
    assert(is_ok(x))
    assert(x < 5)
    assert(f64(x) > 1)
    assert(min(x, 3) < max(x, 4), "bounds")
    assert(slice.contains(xs, 1))
    assert(strings.has_prefix(text, "a"))
    assert(strings.contains(text, "b"))
    assert(math.is_nan(f64(x)))
}

impure :: proc(s: ^Stack, x: ^i64) {
    ensure(pop_item(s) > 0)
    assert(pop_item(s) > 0)
    assert(bump(x), "message")
    assert(in_range(x^, context.allocator))
}
