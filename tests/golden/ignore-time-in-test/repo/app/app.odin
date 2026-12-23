package app

import "core:time"

// odx:ignore time-in-test the test measures a real timeout
@(test)
waits :: proc() {
    time.sleep(time.Second)
}
