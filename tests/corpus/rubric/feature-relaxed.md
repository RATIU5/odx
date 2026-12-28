rule:       feature-relaxed
ignorable:  yes
why:        A #+feature tag turns off a compiler error that protects the file, such as using-stmt.
fix:        Remove the tag and fix what it hid.
