rule:       wide-directory
ignorable:  yes
why:        A directory of over 40 files and directories, or over 100 with its test files, is hard to scan, and its package likely does more than one job.
fix:        Move files into subpackages; an ignore with a reason is the exception.
