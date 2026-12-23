package app

import compress_gzip "core:compress/gzip"
import "core:fmt"
import txt "core:strings"

import util "../lib"

show :: proc() {
    fmt.println(
        util.LIMIT,
        compress_gzip.GZIP_MAX_PAYLOAD_SIZE,
        txt.to_upper("a", context.allocator),
    )
}
