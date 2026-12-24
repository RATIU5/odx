package main

import "core:fmt"

import "../lib"

main :: proc() {
    fmt.println("leaky")
    a := make([]int, 4)
    a[0] = 1
    b := lib.numbers()
    b[0] = 1
}
