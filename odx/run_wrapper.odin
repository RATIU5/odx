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
odx_freed: map[rawptr]bool
odx_zone: rawptr

ODX_ALIGN_LIMIT :: 4096

when ODIN_OS == .Darwin {
	ODX_SIGBUS :: 10

	foreign import odx_system "system:System"

	foreign odx_system {
		@(link_name = "malloc_size")
		odx_block_size :: proc "c" (ptr: rawptr) -> uint ---
		@(link_name = "malloc_create_zone")
		odx_create_zone :: proc "c" (start_size: uint, flags: u32) -> rawptr ---
		@(link_name = "malloc_zone_calloc")
		odx_zone_calloc :: proc "c" (zone: rawptr, count, size: uint) -> rawptr ---
		@(link_name = "malloc_zone_from_ptr")
		odx_zone_of :: proc "c" (ptr: rawptr) -> rawptr ---
	}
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

odx_live_block :: proc(memory: rawptr, alignment: int, zone: rawptr) -> bool {
	when ODIN_OS == .Darwin {
		for back := 8; back <= max(alignment, 8) + 8; back += 8 {
			base := rawptr(uintptr(memory) - uintptr(back))
			if odx_block_size(base) <= uint(back) {
				continue
			}
			if zone != nil && odx_zone_of(base) != zone {
				continue
			}
			if (([^]rawptr)(memory))[-1] == base {
				return true
			}
		}
	}
	return false
}

odx_zone_alloc :: proc(size, alignment: int) -> ([]byte, mem.Allocator_Error) {
	when ODIN_OS == .Darwin {
		a := max(alignment, align_of(rawptr))
		if size > max(int) - (a - 1 + size_of(rawptr)) {
			return nil, .Out_Of_Memory
		}
		base := odx_zone_calloc(odx_zone, 1, uint(a - 1 + size_of(rawptr) + size))
		if base == nil {
			return nil, .Out_Of_Memory
		}
		address := (uintptr(base) + size_of(rawptr) + uintptr(a) - 1) &~ (uintptr(a) - 1)
		(([^]rawptr)(address))[-1] = base
		return mem.byte_slice(rawptr(address), size), nil
	} else {
		return nil, .Mode_Not_Implemented
	}
}

odx_backing :: proc(
	data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	loc := #caller_location,
) -> (
	result: []byte,
	err: mem.Allocator_Error,
) {
	heap := runtime.heap_allocator_proc
	allocates := mode == .Alloc || mode == .Alloc_Non_Zeroed
	resizes := mode == .Resize || mode == .Resize_Non_Zeroed
	if odx_zone != nil && (allocates || resizes) {
		result = odx_zone_alloc(size, alignment) or_return
		if resizes && old_memory != nil {
			mem.copy_non_overlapping(raw_data(result), old_memory, min(old_size, size))
			_, _ = heap(data, .Free, 0, 0, old_memory, 0)
		}
	} else {
		result, err = heap(
			data, mode, size, alignment,
			old_memory, old_size, loc,
		)
	}
	if (mode == .Free || resizes) && old_memory != nil && err == nil {
		odx_freed[old_memory] = true
	}
	if raw_data(result) != nil {
		delete_key(&odx_freed, raw_data(result))
	}
	return
}

odx_bad_free :: proc(
	t: ^mem.Tracking_Allocator,
	memory: rawptr,
	location: runtime.Source_Code_Location,
) {
	if memory not_in odx_freed && uintptr(memory) % 8 == 0 {
		if odx_live_block(memory, ODX_ALIGN_LIMIT, nil) {
			_, _ = odx_backing(nil, .Free, 0, 0, memory, 0)
			return
		}
	}
	mem.tracking_allocator_bad_free_callback_add_to_array(t, memory, location)
}

odx_assertion_failure :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
	odx_kind = "panic"
	odx_report()
	runtime.default_assertion_failure_proc(prefix, message, loc)
}

main :: proc() {
	heap := runtime.heap_allocator()
	odx_freed = make(map[rawptr]bool, heap)
	when ODIN_OS == .Darwin && .Address not_in ODIN_SANITIZER_FLAGS {
		odx_zone = odx_create_zone(0, 0)
	}
	mem.tracking_allocator_init(&odx_track, {procedure = odx_backing}, heap)
	odx_track.bad_free_callback = odx_bad_free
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
	when ODIN_OS == .Darwin {
		for memory, &entry in odx_track.allocation_map {
			if memory != nil && !odx_live_block(memory, entry.alignment, odx_zone) {
				entry.size = -1
			}
		}
	}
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
		if e.size < 0 {
			continue
		}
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
