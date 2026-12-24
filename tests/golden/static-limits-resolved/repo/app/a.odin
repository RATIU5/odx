package app

import "../lim"

@(private = "file")
SLOT_CAP :: 4

PINNED_IMPORT :: lim.BASE_CAP

#assert(PINNED_IMPORT > 0)

fits_slot :: proc(count: u32) {
    assert(count <= SLOT_CAP)
}
