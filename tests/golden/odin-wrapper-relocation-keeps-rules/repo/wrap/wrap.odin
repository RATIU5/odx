package wrap

import "core:slice"

smallest :: proc(s: []$T) -> T {
    return slice.min(s)
}

smallest_int :: proc(s: []i64) -> i64 {
    return slice.min(s[:])
}
