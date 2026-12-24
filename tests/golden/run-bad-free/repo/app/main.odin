package main

import "core:fmt"

main :: proc() {
    fmt.println("freeing twice")
    value := new(int)
    free(value)
    free(value)
}
