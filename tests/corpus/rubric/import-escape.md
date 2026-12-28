rule:       import-escape
ignorable:  yes
why:        A result must depend only on the repo and the Odin root, not on code outside them.
fix:        Bring the code into the repo, or import it from the Odin root's base, core or vendor.
