package p

import "core:fmt"
import "core:testing"
import "../h"

@(test)
leaks :: proc(t: ^testing.T) {
	_ = h.make_thing()
	_ = h.make_other()
	_ = fmt.aprintf("%d", 1)
	testing.expect(t, false)
}
