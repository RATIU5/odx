rule:       format
ignorable:  yes
why:        All code has the formatter's layout, so a diff shows only real changes.
fix:        Run odinfmt with the odinfmt.json that odx init writes, and keep its output.
