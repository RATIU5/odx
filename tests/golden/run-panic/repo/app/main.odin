package main

import "core:fmt"

main :: proc() {
    fmt.println("about to panic")
    numbers := make([]int, 4)
    numbers[0] = 1
    panic("boom")
}
