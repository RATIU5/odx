package app

import "../lim"

@(private = "file")
SLOT_CAP :: 8

IMPORTED_CAP :: lim.BASE_CAP

TYPED_IMPORT :: lim.TYPED_CAP

SUMMED_IMPORT :: lim.BASE_CAP + lim.TYPED_CAP

IMPORTED_NAME :: lim.NAME

IMPORTED_KIND :: lim.KIND

GENERIC_CAP :: 3

is_over :: proc(count: u32, text: string, kind: lim.Kind) -> bool {
    if count > SLOT_CAP || count > IMPORTED_CAP {
        return true
    }
    if count > TYPED_IMPORT || count > SUMMED_IMPORT || count > PINNED_IMPORT {
        return true
    }
    return text == IMPORTED_NAME || kind == IMPORTED_KIND
}

never_called :: proc(value: $T) -> bool {
    return true if u32(value) > GENERIC_CAP else false
}
