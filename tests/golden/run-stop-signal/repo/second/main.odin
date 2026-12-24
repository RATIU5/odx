package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sys/posix"

main :: proc() {
    text, _ := os.read_entire_file("left", context.temp_allocator)
    fields := strings.fields(string(text), context.temp_allocator)
    for field in fields[:2] {
        pid, _ := strconv.parse_int(field, 10)
        fmt.println("alive:", posix.kill(posix.pid_t(pid), .NONE) == .OK)
    }
    fmt.println("directory left:", os.exists(os.dir(fields[2])))
}
