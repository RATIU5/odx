package main

import "core:fmt"
import "core:sys/posix"
import "core:time"

main :: proc() {
    program := posix.getpid()
    if posix.fork() == 0 {
        time.sleep(500 * time.Millisecond)
        posix.kill(program, .SIGCONT)
        posix._exit(0)
    }
    posix.kill(program, .SIGSTOP)
    fmt.println("resumed")
}
