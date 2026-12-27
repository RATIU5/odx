rule:       ignore-unused
ignorable:  no
why:        An ignore that suppresses nothing is a stale exception that could hide a later finding.
fix:        Delete the ignore, or move it directly above the code that has the finding.
