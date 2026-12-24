package lib

import "core:testing"

@(test)
adds :: proc(t: ^testing.T) {
    testing.expect_value(t, add(1, 2), 3)
}
