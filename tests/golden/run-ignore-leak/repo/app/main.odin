package main

import "core:fmt"

import "../lib"

main :: proc() {
    fmt.println("leaky")
    // odx:ignore memory-leak lives as long as the process
    a := make([]int, 4)
    a[0] = 1
    // odx:ignore memory-leak
    b := make([]int, 5)
    b[0] = 1
    c := lib.cached()
    c[0] = 1
    d := lib.uncached()
    d[0] = 1
}
