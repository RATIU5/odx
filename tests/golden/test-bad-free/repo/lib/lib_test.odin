package lib

import "core:testing"

@(test)
frees_twice :: proc(t: ^testing.T) {
    number := new(int)
    free(number)
    free(number)
}
