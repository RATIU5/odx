package main

import "core:c/libc"
import "core:fmt"
import "core:os"
import "core:strings"

LOG ::
    "==7==ERROR: AddressSanitizer: heap-use-after-free on address 0x1\n" +
    "SUMMARY: AddressSanitizer: heap-use-after-free main.odin:20 in main::main\n" +
    "==7==ABORTING\n"

main :: proc() {
    fmt.println("sanitized", #config(ODX_FAKE_SANITIZER, false))
    fmt.eprintln("the program's own stderr")
    options := os.get_env("ASAN_OPTIONS", context.temp_allocator)
    _, _, tail := strings.partition(options, "log_path='")
    base, _, _ := strings.partition(tail, "'")
    _ = os.write_entire_file(fmt.tprintf("%s.7", base), LOG)
    libc.abort()
}
