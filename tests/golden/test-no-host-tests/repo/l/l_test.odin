package l

import "core:testing"

when ODIN_OS == .Windows {
    @(test)
    expects :: proc(t: ^testing.T) {
        testing.expect_value(t, sub(2, 1), 1)
    }
}
