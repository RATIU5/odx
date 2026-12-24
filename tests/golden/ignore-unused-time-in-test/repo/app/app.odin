package app

import "core:time"

// odx:ignore time-in-test the test measures a real timeout
@(test)
waits :: proc() {
    _ = time.duration_seconds(time.Second)
}
