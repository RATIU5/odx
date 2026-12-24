package lib

import "core:testing"

@(test)
leaks_many :: proc(t: ^testing.T) {
    for _ in 0 ..< 1000 {
        _ = new(u64)
    }
    for i in 1 ..= 500 {
        _ = make([]u8, add(i, 0))
    }
}
