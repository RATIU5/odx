package main

import "core:fmt"

main :: proc() {
    fmt.println("leaky")
    numbers := make([]int, 4)
    numbers[0] = 1
}
