package wide

open :: proc() {}

close :: proc() {}

read :: proc() {}

write :: proc() {}

flush :: proc() {}

seek :: proc() {}

size :: proc() {}

sync :: proc() {}

helper :: proc(n: int) {}

forward :: proc(n: int) {
    helper(n)
}
