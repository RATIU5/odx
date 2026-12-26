package app

import "core:c"

data: []u8

Offset :: type_of(len(data))
Copy :: Offset
Plain :: int
Wide :: type_of(i64(0))

size_t :: type_of(len(data))

use :: proc(a: Offset, b: Copy, w: Wide, d: size_t, e: c.int) -> Plain {
    _, _, _, _, _ = a, b, w, d, e
    return 0
}

main :: proc() {
    _ = use(0, 0, 0, 0, 0)
}
