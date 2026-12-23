package app

Parse_Error :: enum {
    None,
    Bad,
}

errors_fit :: proc(errors: ^[dynamic]Parse_Error) {
    assert(len(errors) <= cap(errors))
}

collect :: proc() -> []Parse_Error {
    return nil
}

parse :: proc() -> Parse_Error {
    return .None
}

report :: proc(err: Parse_Error) {
    assert(err != .None)
    collect()
    parse()
}
