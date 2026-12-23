package app

import "vendor:zlib"

// odx:ignore import-order the generated binding must come first
import "core:fmt"

import "../lib"

import "base:runtime"

show :: proc() {
    fmt.println(runtime.args__, zlib.VERSION, lib.LIMIT)
}
