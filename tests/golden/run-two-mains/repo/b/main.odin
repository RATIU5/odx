package main

import "core:fmt"

main :: proc() {
    numbers := make([]int, 4)
    defer delete(numbers)
    numbers[0] = 1
    fmt.println("clean", numbers[0])
}
