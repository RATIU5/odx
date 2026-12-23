package app

import "../lib"

total :: proc() -> i64 {
    return lib.count()
}
