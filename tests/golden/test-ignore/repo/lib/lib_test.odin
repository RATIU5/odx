package lib

import "core:testing"

@(test)
leaks :: proc(t: ^testing.T) {
    // odx:ignore memory-leak the process exits right after
    numbers := make([]int, 4)
    numbers[0] = add(1, 2)
}

@(test)
leaks_without_reason :: proc(t: ^testing.T) {
    // odx:ignore memory-leak
    numbers := make([]int, 4)
    numbers[0] = add(1, 2)
}

@(test)
frees_twice :: proc(t: ^testing.T) {
    number := new(int)
    free(number)
    // odx:ignore bad-free exercises the allocator
    free(number)
}

@(test)
expects :: proc(t: ^testing.T) {
    // odx:ignore test-failed known until the parser lands
    testing.expect_value(t, add(1, 2), 4)
}
