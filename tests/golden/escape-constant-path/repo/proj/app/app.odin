package app

import "../paths"

foreign import libc `system:c`
foreign import libm {("system:m")}
foreign import named {SYSTEM}

foreign libc {
    getpid :: proc() -> i32 ---
}

foreign libm {
    fabs :: proc(x: f64) -> f64 ---
}

foreign named {
    getppid :: proc() -> i32 ---
}

SYSTEM :: "system:c"
OUTSIDE :: "../../outside.txt"
CHAINED :: OUTSIDE
INSIDE :: "inside.txt"

FROM_CONSTANT :: #load(CHAINED, string)
JOINED :: #load("../../" + "outside.txt", string)
IMPORTED :: #load(paths.UP + "outside.txt", string)
KEPT :: #load(INSIDE, string)
CAST :: #load(string("inside.txt"), string)
HASHED :: #load_hash(INSIDE, "crc32")
listed := #load_directory(paths.HERE)
RAW :: #load(`inside.txt`, string)
WRAPPED :: #load((("inside.txt")), string)
WRAPPED_OUT :: #load(("../../outside.txt"), string)
