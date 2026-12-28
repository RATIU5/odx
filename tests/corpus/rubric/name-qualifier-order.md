rule:       name-qualifier-order
ignorable:  yes
why:        A qualifier at the end of a name keeps related names together, as latency_ms_max and latency_ms_min.
fix:        Move max, min or total to the end of the name, after the unit.
