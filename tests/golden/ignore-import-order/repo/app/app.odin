package app

import "vendor:zlib"

// odx:ignore import-order the generated binding must come first
import "core:fmt"

show :: proc() {
    fmt.println(zlib.VERSION)
}
