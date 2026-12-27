package main

Kind :: enum u8 {
    A,
    B,
    C,
}

Shape :: union {
    i32,
    f32,
}

pick :: proc(k: Kind) -> u8 {
    #partial switch k {
    case .A:
        return 1
    }
    #partial switch k {
    case .A, .B, .C:
        return 2
    }
    #partial switch k {
    case .A:
        return 3
    case:
        return 4
    }
    return 0
}

size :: proc(s: Shape) -> i32 {
    #partial switch v in s {
    case i32:
        return v
    }
    return 0
}

main :: proc() {
    _ = pick(.B)
    _ = size(i32(1))
}
