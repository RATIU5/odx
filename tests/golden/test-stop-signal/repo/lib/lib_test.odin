package lib

import "core:fmt"
import "core:os"
import "core:testing"
import "core:time"

@(test)
stops_odx :: proc(t: ^testing.T) {
    command := []string{"/bin/sh", "-c", "kill -TERM $(ps -o ppid= -p $(ps -o pgid= -p $$))"}
    _, _, _, err := os.process_exec({command = command}, context.temp_allocator)
    fmt.println(err)
    time.sleep(time.Minute)
}
