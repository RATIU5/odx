package app

// odx:ignore import-alias the alias reads better at this site
import strings "core:strings"
// odx:ignore import-alias
import slice "core:slice"

has :: proc(s: []string) -> bool {
    return slice.contains(s, strings.trim_space(" a "))
}
