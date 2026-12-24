package main

import "base:runtime"
import "core:fmt"
import "core:thread"

from_init: []int
freed_by_fini: ^int
items_freed_by_fini: []int
from_thread: ^int
freed_by_thread: ^int
wide_freed_by_thread: []u8

@(init)
setup :: proc "contextless" () {
	context = runtime.default_context()
	from_init = make([]int, 4)
}

@(fini)
teardown :: proc "contextless" () {
	context = runtime.default_context()
	free(freed_by_fini)
	delete(items_freed_by_fini)
}

allocate :: proc(t: ^thread.Thread) {
	from_thread = new(int)
}

release :: proc(t: ^thread.Thread) {
	free(freed_by_thread)
	delete(wide_freed_by_thread)
}

run_thread :: proc(body: thread.Thread_Proc) {
	t := thread.create(body)
	thread.start(t)
	thread.join(t)
	thread.destroy(t)
}

main :: proc() {
	freed_by_fini = new(int)
	items_freed_by_fini = make([]int, 4)
	freed_by_thread = new(int)
	wide_freed_by_thread, _ = make_aligned([]u8, 100, 64)
	run_thread(release)
	run_thread(allocate)
	free(from_thread)
	delete(from_init)
	_ = new(int)
	fmt.println("done")
}
