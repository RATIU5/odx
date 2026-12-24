package lib

import "../dep"

Error :: enum {
    None,
}

fails :: proc() -> Error {
    return .None
}

run :: proc() {
    dep.touch()
    fails()
}
