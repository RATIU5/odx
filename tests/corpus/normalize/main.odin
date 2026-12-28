package normalize

import "core:fmt"
import "core:os"

main :: proc() {
    os.exit(int(run()))
}

@(private = "file", require_results)
run :: proc() -> i32 {
    mode := Mode.Full
    if len(os.args) == 3 && os.args[2] == "--counts" {
        mode = .Counts
    } else if len(os.args) != 2 {
        fmt.eprintln("usage: normalize <odx --json file> [--counts]")
        return 2
    }
    data, err := os.read_entire_file(os.args[1], context.allocator)
    if err != nil {
        fmt.eprintfln("normalize: %s: %v", os.args[1], err)
        return 2
    }
    defer delete(data, context.allocator)
    text, ok := normalize(string(data), mode, context.allocator)
    defer delete(text, context.allocator)
    if !ok {
        fmt.eprintfln("normalize: %s: not an odx --json document with relative paths", os.args[1])
        return 2
    }
    fmt.print(text)
    return 0
}
