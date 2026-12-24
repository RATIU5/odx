package app

import "../lo"

who :: proc() -> i64 {
    return lo.pid()
}
