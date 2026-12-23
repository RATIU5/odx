package app

HttpClient :: struct {}

handler_proc :: proc(x: i64)

byte_ref :: ^u8

four_ints :: [4]i64

user_id :: distinct i64

color :: enum {
    Red,
}

colors :: bit_set[color]

shape :: union {
    i64,
}

lookup_table :: map[string]i64

row_mat :: #row_major matrix[2, 2]f32
