package app

f :: proc(s: []i64) -> i64 #no_bounds_check {
    return s[0]
}
