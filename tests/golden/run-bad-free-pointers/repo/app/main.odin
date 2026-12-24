package main

import "core:fmt"

main :: proc() {
	local := 1
	items := make([]int, 4)
	freed := new(int)
	free(freed)
	free(freed)
	free(&local)
	free(&items[1])
	delete(items)
	fmt.println("done")
}
