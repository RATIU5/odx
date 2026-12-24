package lib

import "core:testing"

@(test)
leaks :: proc(t: ^testing.T) {
    numbers := make([]int, 4)
    numbers[0] = add(1, 2)
}
