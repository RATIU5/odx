package main

import "core:fmt"
import "core:time"

main :: proc() {
    time.sleep(1500 * time.Millisecond)
    fmt.println("done")
}
