package app

import "core:testing"

sum :: proc(xs: []i64) -> i64 {
    return xs[0] + xs[1] + xs[2] + xs[3]
}

five :: proc(xs: []i64) -> i64 {
    return xs[0] + xs[1] + xs[2]
}

with_assert :: proc(xs: []i64) -> i64 {
    assert(len(xs) > 3)
    return xs[0] + xs[1] + xs[2] + xs[3]
}

with_ensure :: proc(xs: []i64) -> i64 {
    ensure(len(xs) > 3)
    return xs[0] + xs[1] + xs[2] + xs[3]
}

with_static_assert :: proc(xs: []i64) -> i64 {
    #assert(size_of(i64) == 8)
    return xs[0] + xs[1] + xs[2] + xs[3]
}

outer :: proc(xs: []i64, apply: proc(_: proc(_: i64) -> i64)) {
    assert(len(xs) > 3)
    apply(proc(n: i64) -> i64 {
        xs := [4]i64{1, 2, 3, 4}
        return xs[0] + xs[1] + xs[2] + xs[3] + n
    })
}

@(test)
in_a_test :: proc(t: ^testing.T) {
    xs := []i64{1, 2, 3, 4}
    testing.expect_value(t, xs[0] + xs[1] + xs[2] + xs[3], 10)
}

accumulate :: proc(xs: []i64, x: i64) -> (total: i64) {
    total += x
    total -= x
    total *= x
    total |= x
    tail := xs[1:]
    head := xs[:1]
    _, _ = tail, head
    return
}

whole :: proc(xs: []i64) -> ([]i64, []i64, []i64) {
    ok := true
    ok &&= false
    ok ||= true
    return xs[:], xs[:], xs[:]
}
