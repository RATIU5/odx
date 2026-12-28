rule:       parse-unsupported
ignorable:  yes
why:        A file odx can't read or parse gets none of the rules that need its syntax tree.
fix:        Make it a regular .odin file with a package clause that core:odin/parser can parse.
