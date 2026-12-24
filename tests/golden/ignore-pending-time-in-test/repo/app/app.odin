package app

import "core:time"

@(test)
waits :: proc() {
    time.sleep(time.Second)
}
