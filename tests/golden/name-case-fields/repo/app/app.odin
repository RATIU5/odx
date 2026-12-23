package app

Base :: struct {
    id: i64,
}

Point :: struct {
    x, Y:       i64,
    userName:   string,
    user_name:  string,
    MAX:        i64,
    using base: Base,
    using _:    struct {
        innerValue: i64,
    },
}

Nibbles :: bit_field u8 {
    LowBits:   u8 | 4,
    high_bits: u8 | 4,
}
