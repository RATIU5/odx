package app

MAX_LINKS :: 4

LINKS_MAX :: 4

Limits :: struct {
    timeout_max_ms: i32,
    timeout_ms_max: i32,
}

total_length :: proc(min_length: i32, lengths: []i32) -> (length_total: i32) {
    for length in lengths {
        length_total += max(length, min_length)
    }
    return
}

// odx:ignore name-qualifier-order mirrors the C constant
MIN_WIRE :: 4
