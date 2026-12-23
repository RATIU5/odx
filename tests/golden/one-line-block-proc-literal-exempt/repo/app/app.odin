package app

import "core:slice"

sort :: proc(s: []i64) {
    slice.sort_by(s, proc(a, b: i64) -> bool {return a < b})
}

f :: proc() {return}
