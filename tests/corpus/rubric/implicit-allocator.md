rule:       implicit-allocator
ignorable:  yes
why:        A call that leaves out its allocator argument quietly uses context.allocator, so the code never says where its memory comes from.
fix:        Pass the allocator explicitly, as allocator = a or in its position; an ignore with a reason is the exception.
