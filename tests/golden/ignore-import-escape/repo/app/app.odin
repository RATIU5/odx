package app

// odx:ignore import-escape the library is built beside the repo
foreign import x "../../lib.a"

// odx:ignore import-escape
foreign import y "../../other.a"

foreign x {
    x_init :: proc() ---
}

foreign y {
    y_init :: proc() ---
}
