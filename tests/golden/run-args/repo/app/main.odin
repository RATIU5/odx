package main

import "core:fmt"
import "core:os"

main :: proc() {
    for arg in os.args[1:] {
        fmt.println("arg", arg)
    }
}
