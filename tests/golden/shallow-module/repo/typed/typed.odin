package typed

File :: struct {}

Stack :: struct {}

open :: proc(f: ^File) {}

close :: proc(f: ^File) {}

read :: proc(f: ^File) {}

write :: proc(f: ^File) {}

push :: proc(s: ^Stack) {}

pop :: proc(s: ^Stack) {}

peek :: proc(s: ^Stack) {}

clear :: proc(s: ^Stack) {}
