rule:       package-name
ignorable:  yes
why:        A package is named for its directory, in snake_case, so an import path shows its name.
fix:        Rename the package or its directory to one snake_case name, or name the package main.
