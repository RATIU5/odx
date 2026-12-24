package wide

open :: proc() {}

close :: proc() {}

read :: proc() {}

write :: proc() {}

flush :: proc() {}

seek :: proc() {}

size :: proc() {}

sync :: proc() {}

helper :: proc(n: i64) {}

forward :: proc(n: i64) {
    helper(n)
}
