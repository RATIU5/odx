package app

Mode :: enum u8 {
    Idle,
    Busy,
}

Count :: distinct u32

PLAIN :: Mode.Busy

CONVERTED :: Mode(1)

COUNTED :: Count(1)

main :: proc() {
    run(.Idle, 0)
}

run :: proc(mode: Mode, count: Count) {
    if mode == PLAIN || mode == CONVERTED {
        return
    }
    if count > COUNTED {
        return
    }
}
