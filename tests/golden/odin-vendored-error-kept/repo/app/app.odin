package app

import "../third_party/dep"

total :: proc() -> i64 {
    return dep.count()
}
