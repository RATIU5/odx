package app

import rt "base:runtime"
import "core:fmt"
import "core:log"

check :: assert
check_ensure :: ensure
check_contextless :: assert_contextless
ensure_alias :: ensure_contextless
check_runtime :: rt.assert
check_fmt :: fmt.assertf
check_log :: log.ensure

run :: proc(ok: bool) {
    local :: assert
    bound := ensure
    assigned: proc(_: bool, _: string, _: rt.Source_Code_Location)
    assigned = rt.ensure
    local(ok)
    bound(ok)
    assigned(ok, "", #location())
    assert(ok)
    fmt.assertf(ok, "value")
    log.assert(ok)
}
