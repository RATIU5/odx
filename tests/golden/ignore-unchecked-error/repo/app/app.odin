package app

Error :: enum {
    None,
}

f :: proc() -> Error {
    return nil
}

drops :: proc() {
    // odx:ignore unchecked-error best effort
    f()
}

drops_again :: proc() {
    // odx:ignore unchecked-error
    f()
}
