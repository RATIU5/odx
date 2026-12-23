package odx

RUN_WRAPPER_NAME_MARK :: "@@NAME@@"

RUN_WRAPPER :: `package odx_run

import "base:runtime"
import "core:c/libc"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import u "odxuser:@@NAME@@"

odx_track: mem.Tracking_Allocator
odx_kind := "exit"
odx_reported: bool

when ODIN_OS == .Darwin {
	ODX_SIGBUS :: 10
} else {
	ODX_SIGBUS :: 7
}

ODX_SIGTRAP :: 5

@(init)
odx_register_atexit :: proc "contextless" () {
	libc.atexit(odx_atexit)
}

odx_atexit :: proc "c" () {
	context = runtime.default_context()
	odx_report()
}

odx_on_signal :: proc "c" (sig: i32) {
	context = runtime.default_context()
	odx_kind = "signal"
	odx_report()
	libc.signal(sig, nil)
	libc.raise(sig)
}

odx_assertion_failure :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
	odx_kind = "panic"
	odx_report()
	runtime.default_assertion_failure_proc(prefix, message, loc)
}

main :: proc() {
	heap := runtime.heap_allocator()
	mem.tracking_allocator_init(&odx_track, heap, heap)
	odx_track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	context.allocator = mem.tracking_allocator(&odx_track)
	context.assertion_failure_proc = odx_assertion_failure
	signals := [?]i32{libc.SIGILL, ODX_SIGTRAP, libc.SIGABRT, libc.SIGFPE, ODX_SIGBUS, libc.SIGSEGV}
	for sig in signals {
		libc.signal(sig, odx_on_signal)
	}
	u.main()
	odx_kind = "normal"
}

odx_report :: proc() {
	if odx_reported {
		return
	}
	odx_reported = true
	heap := runtime.heap_allocator()
	context.allocator = heap
	path, _ := os.lookup_env_alloc("ODX_REPORT", heap)
	if len(path) == 0 {
		return
	}
	b := strings.builder_make(heap)
	fmt.sbprintf(&b, "odx-run-report 1\nexit\t%s\n", odx_kind)
	fmt.sbprintf(&b, "peak\t%d\n", odx_track.peak_memory_allocated)
	fmt.sbprintf(&b, "allocs\t%d\n", odx_track.total_allocation_count)
	for _, e in odx_track.allocation_map {
		l := e.location
		fmt.sbprintf(&b, "leak\t%s\t%d\t%d\t%s\t", l.file_path, l.line, l.column, l.procedure)
		fmt.sbprintf(&b, "%d\n", e.size)
	}
	for e in odx_track.bad_free_array {
		l := e.location
		fmt.sbprintf(&b, "badfree\t%s\t%d\t%d\t%s\n", l.file_path, l.line, l.column, l.procedure)
	}
	strings.write_string(&b, "end\n")
	_ = os.write_entire_file(path, strings.to_string(b))
}
`
