package main

import "core:c/libc"
import "core:fmt"

main :: proc() {
    fmt.println("about to abort")
    libc.abort()
}
