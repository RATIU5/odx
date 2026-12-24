package app

import "../paths"

OUTSIDE :: "../../outside.txt"
CHAINED :: OUTSIDE
INSIDE :: "inside.txt"

FROM_CONSTANT :: #load(CHAINED, string)
JOINED :: #load("../../" + "outside.txt", string)
IMPORTED :: #load(paths.UP + "outside.txt", string)
KEPT :: #load(INSIDE, string)
