package app

import "../third_party/dep"

hello :: proc() -> i64 {
    return dep.greet()
}
