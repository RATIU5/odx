package app

import "base:runtime"
import "core:odin/tokenizer"

import mu "vendor:microui"

Span :: struct {
    offset: int,
}

fill :: proc(ctx: ^mu.Context, n: i64) {
    pos := tokenizer.Pos {
        offset = int(n),
    }
    pos = tokenizer.Pos{"app", int(n), 1, 1}
    pos.column = int(n)
    ctx.number_edit_len = int(n)
    bytes := runtime.Raw_Slice {
        len = int(n),
    }
    span := Span {
        offset = int(n),
    }
    span = Span{int(n)}
    span.offset = int(n)
    pos.line += int(n)
    _, _, _ = pos, bytes, span
}
