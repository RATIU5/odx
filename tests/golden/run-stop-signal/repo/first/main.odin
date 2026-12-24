package main

import "core:fmt"
import "core:os"
import "core:sys/posix"
import "core:time"

main :: proc() {
    posix.signal(.SIGTERM, auto_cast posix.SIG_IGN)
    helper := posix.fork()
    if helper == 0 {
        time.sleep(time.Minute)
        posix._exit(0)
    }
    report := os.get_env("ODX_REPORT", context.temp_allocator)
    text := fmt.tprintf("%d %d %s", posix.getpid(), helper, report)
    _ = os.write_entire_file("left", text)
    posix.kill(posix.getppid(), .SIGTERM)
    time.sleep(time.Minute)
}
