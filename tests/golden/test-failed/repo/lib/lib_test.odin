package lib

import "core:testing"

@(test)
expects :: proc(t: ^testing.T) {
    testing.expect_value(t, add(1, 2), 4)
}

@(test)
asserts :: proc(t: ^testing.T) {
    n := add(2, 2)
    assert(n == 5, "n must be five")
}
