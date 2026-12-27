rule:       temp-escape
ignorable:  yes
why:        Memory from the temp allocator is freed at the next `free_all`, so a long-lived field that keeps it later reads freed memory.
fix:        Clone the value into an allocator that lives as long as the field; an ignore with a reason is the exception.
