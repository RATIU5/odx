rule:       bad-free
ignorable:  yes
why:        Freeing a pointer twice, or one the allocator never gave out, corrupts the heap.
fix:        Free each allocation once, with the allocator that made it.
