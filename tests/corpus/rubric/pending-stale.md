rule:       pending-stale
ignorable:  no
why:        Pending is debt to fix, so an entry with nothing left to fix leaves the list.
fix:        Remove the entry from pending in odx.json, or correct it to name a package odx checks.
