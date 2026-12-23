package lib

import "core:testing"

@(test)
misses :: proc(t: ^testing.T) {
    testing.expect_value(t, add(1, 2), missing)
}
