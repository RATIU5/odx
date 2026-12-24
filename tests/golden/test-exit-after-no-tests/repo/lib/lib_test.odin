package lib

import "core:fmt"
import "core:os"
import "core:testing"

@(test)
adds :: proc(t: ^testing.T) {
    fmt.println("No tests to run.")
    os.exit(3)
}
