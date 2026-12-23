package app

Error :: enum {
    None,
}

f :: proc() -> Error {
    return nil
}

drops :: proc() {
    f()
}
