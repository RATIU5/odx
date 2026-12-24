package main

import "base:runtime"
import "core:fmt"

from_init: []int
freed_twice: []int

@(init)
setup :: proc "contextless" () {
	context = runtime.default_context()
	from_init = make([]int, 4)
	freed_twice = make([]int, 4)
}

main :: proc() {
	free(&from_init[1])
	delete(freed_twice)
	delete(freed_twice)
	delete(from_init)
	fmt.println("done")
}
