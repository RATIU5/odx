package app

// odx:ignore import-order the generated binding must come first
import "core:fmt"

import "vendor:zlib"

show :: proc() {
    fmt.println(zlib.VERSION)
}
