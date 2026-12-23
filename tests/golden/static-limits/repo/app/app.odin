package app

UNPINNED_LIMIT :: 4

NOT_FOUND :: max(u32)

PINNED_ELSEWHERE :: 8

PINNED_IN_A_PROC :: 16

PINNED_BY_ENSURE :: UNPINNED_LIMIT * 2

SIZES_A_BUFFER :: 32

SEPARATOR :: ","

clamp_count :: proc(count: u32, found: u32, text: string) -> u32 {
    buffer: [SIZES_A_BUFFER]u8
    total := count
    if count > UNPINNED_LIMIT {
        total = u32(len(buffer))
    }
    if found == NOT_FOUND {
        total = 0
    }
    if count > PINNED_ELSEWHERE || text == SEPARATOR {
        total += 1
    }
    for i in 0 ..< u32(PINNED_IN_A_PROC) {
        assert(i < PINNED_IN_A_PROC)
        total += i
    }
    ensure(total <= PINNED_BY_ENSURE)
    return total if total < PINNED_BY_ENSURE else 0
}
