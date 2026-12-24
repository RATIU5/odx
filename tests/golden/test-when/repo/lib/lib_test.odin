package lib

import "core:testing"

when ODIN_DEBUG {
    @(test)
    expects :: proc(t: ^testing.T) {
        testing.expect_value(t, add(1, 2), 4)
    }
} else {
    @(test)
    expects :: proc(t: ^testing.T) {
        testing.expect_value(t, add(1, 2), 4)
    }
}
