package app

Base :: struct {
    id: u32,
}

Item :: struct {
    // odx:ignore no-using the generated layout reads through base
    using base: Base,
}
