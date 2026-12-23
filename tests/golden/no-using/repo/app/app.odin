package app

Base :: struct {
    id: u32,
}

Item :: struct {
    using base: Base,
    inner:      struct {
        using other: Base,
    },
}
