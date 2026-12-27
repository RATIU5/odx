rule:       memory-leak
ignorable:  yes
why:        A test that allocates through context.allocator and never frees it leaks, and every caller of that code leaks the same way.
fix:        Free the allocation in the test or in the code it calls, or give the test an arena that it deletes.
