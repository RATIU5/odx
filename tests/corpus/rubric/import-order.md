rule:       import-order
ignorable:  yes
why:        Imports keep one order, so a reader finds each one where the order puts it.
fix:        Order imports base and core, vendor, collections, relative, a blank line between groups; an ignore with a reason is the exception.
