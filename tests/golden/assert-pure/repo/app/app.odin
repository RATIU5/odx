package app

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"

Stack :: struct {
    n: int,
}

pop_item :: proc(s: ^Stack) -> int {
    return s.n
}

is_ok :: proc(x: int) -> bool {
    return x > 0
}

in_range :: proc(x: int, a: runtime.Allocator) -> bool {
    return x > 0
}

bump :: proc(x: ^int) -> bool {
    x^ += 1
    return true
}

#assert(size_of(int) == 8)

pure :: proc(xs: []int, text: string, x: int) {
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

impure :: proc(s: ^Stack, x: ^int) {
    ensure(pop_item(s) > 0)
    assert(pop_item(s) > 0)
    assert(bump(x), "message")
    assert(in_range(x^, context.allocator))
}
