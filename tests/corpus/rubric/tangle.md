rule:       tangle
ignorable:  yes
why:        Declarations that know each other in a circle can't be read, tested or changed one at a time.
fix:        Remove one reference so the circle breaks, such as by giving a proc another first parameter; an ignore with a reason is the exception.
