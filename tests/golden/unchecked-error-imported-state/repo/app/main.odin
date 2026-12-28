package main

import "../ui"

main :: proc() {
    n: i32
    ui.through_sibling()
    ui.through_group()
    ui.through_chain()
    ui.through_failing()
    ui.accept(&n)
}
