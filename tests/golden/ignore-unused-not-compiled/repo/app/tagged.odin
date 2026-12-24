#+test
package app

import "core:os"

drop_in_a_test :: proc() {
    // odx:ignore unchecked-error the file may be gone
    os.remove("y")
}
