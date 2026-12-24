package app

import "core:fmt"
import "core:sync/chan"

LIMIT :: 5

my_int :: i64

Println :: fmt.println

UPDATES :: chan.Chan(i64)

Size :: size_of(i64)

other_limit :: LIMIT

Paren_limit :: (LIMIT)

typed_limit: i64 : LIMIT
