package app

import "core:testing"

sum :: proc(xs: []int) -> int {
    return xs[0] + xs[1] + xs[2] + xs[3]
}

five :: proc(xs: []int) -> int {
    return xs[0] + xs[1] + xs[2]
}

with_assert :: proc(xs: []int) -> int {
    assert(len(xs) > 3)
    return xs[0] + xs[1] + xs[2] + xs[3]
}

with_ensure :: proc(xs: []int) -> int {
    ensure(len(xs) > 3)
    return xs[0] + xs[1] + xs[2] + xs[3]
}

with_static_assert :: proc(xs: []int) -> int {
    #assert(size_of(int) == 8)
    return xs[0] + xs[1] + xs[2] + xs[3]
}

outer :: proc(xs: []int, apply: proc(_: proc(_: int) -> int)) {
    assert(len(xs) > 3)
    apply(proc(n: int) -> int {
        xs := [4]int{1, 2, 3, 4}
        return xs[0] + xs[1] + xs[2] + xs[3] + n
    })
}

@(test)
in_a_test :: proc(t: ^testing.T) {
    xs := []int{1, 2, 3, 4}
    testing.expect_value(t, xs[0] + xs[1] + xs[2] + xs[3], 10)
}
