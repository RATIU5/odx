rule:       vet-disabled
ignorable:  yes
why:        Every file gets the compiler's vet checks, analyses and divide-by-zero trap, so a #+vet, #+analysis or #+feature tag can't turn one off for a file.
fix:        Remove the items that turn checks off, and fix what the compiler then reports.
