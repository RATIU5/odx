package lib

import "core:testing"

@(test)
derefs :: proc(t: ^testing.T) {
    p: ^int
    x := p^
    testing.expect_value(t, x, 0)
}
