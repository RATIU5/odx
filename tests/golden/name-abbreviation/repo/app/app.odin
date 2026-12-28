package app

import str "core:strings"

Msg_Kind :: enum {
    Dest_Path,
}

Holder :: struct {
    cfg_name:    string,
    package_dir: string,
}

READ_MSGS2 :: 2

joined :: proc(tmp_str: []string, kind: Msg_Kind) -> (ret: string) {
    tmp := str.join(tmp_str, "", context.temp_allocator)
    tmp = str.trim_space(tmp)
    if kind == .Dest_Path {
        ret = tmp
    }
    return
}

foreign _ {
    strlen :: proc(str: cstring) -> uint ---
}

Wire :: struct {
    // odx:ignore name-abbreviation mirrors the wire format
    msg: string,
}
