rule:       address-sanitizer
ignorable:  yes
why:        AddressSanitizer found memory used after it was freed or past its end, and it ends the whole test run at the first one.
fix:        Fix the access at the reported line, and rerun to see the next finding.
