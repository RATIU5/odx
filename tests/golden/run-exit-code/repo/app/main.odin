package main

import "core:fmt"
import "core:os"

main :: proc() {
    fmt.println("exiting")
    os.exit(3)
}
