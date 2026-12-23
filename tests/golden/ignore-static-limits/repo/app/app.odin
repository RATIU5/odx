package app

// odx:ignore static-limits the wire format fixes this value
IGNORED_LIMIT :: 4

// odx:ignore static-limits
BARE_LIMIT :: 8

is_over :: proc(count: u32) -> bool {
    if count > IGNORED_LIMIT {
        return true
    }
    if count > BARE_LIMIT {
        return true
    }
    return false
}
