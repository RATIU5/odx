package lib

import "core:testing"

@(test)
checks :: proc(_: ^testing.T) {
    tested()
    private_tested()
}
