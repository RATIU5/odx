#+test
package app

import "core:testing"

@(test)
counts_nothing :: proc(t: ^testing.T) {
    n: int
    testing.expect_value(t, n, 0)
}
