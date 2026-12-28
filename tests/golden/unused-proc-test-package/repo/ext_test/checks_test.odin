package ext_test

import "core:testing"

@(test)
checks :: proc(_: ^testing.T) {
    helper()
    shared()
}
