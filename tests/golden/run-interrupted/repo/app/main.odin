package main

import "core:sys/posix"

main :: proc() {
    posix.kill(posix.getpid(), .SIGINT)
}
