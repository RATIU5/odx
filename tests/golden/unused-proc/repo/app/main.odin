package main

import "../lib"

GATED :: false

main :: proc() {
    lib.used()
    when GATED {
        lib.gated()
    }
    when GATED do lib.gated_inline()
}
