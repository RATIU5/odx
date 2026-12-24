package a

import "core:testing"

@(test)
expects :: proc(t: ^testing.T) {
    testing.expect_value(t, add(1, 2), 4)
}
