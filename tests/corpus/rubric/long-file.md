rule:       long-file
ignorable:  yes
why:        A file of over 2000 lines is too long to hold in mind and mixes concerns that belong in separate files.
fix:        Split the file by concern; an ignore with a reason is the exception.
