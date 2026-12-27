package app

Token :: struct {
    text:  string,
    words: []u32,
}

view :: proc(s: string) -> []u8 {
    return transmute([]u8)s
}

view_field :: proc(t: Token) -> []byte {
    return transmute([]byte)t.text
}

view_words :: proc(t: Token) -> []u8 {
    return transmute([]u8)t.words
}

bits :: proc(f: f32) -> u32 {
    return transmute(u32)f
}
