package app

import clk "core:time"

@(test)
sleeps_under_an_alias :: proc() {
    clk.sleep(clk.Second)
}
