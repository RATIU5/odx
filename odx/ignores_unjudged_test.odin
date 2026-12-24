package odx

import "core:fmt"
import "core:slice"
import "core:testing"

@(private = "file")
DROPS :: `package fx

import "core:os"

drop :: proc() {
    // odx:ignore unchecked-error the file may be gone
    os.remove("y")
}
`

@(private = "file")
DROPS_IN_A_TEST :: `#+test
package fx

import "core:os"

drop_tagged :: proc() {
    // odx:ignore unchecked-error,line-length the file may be gone
    os.remove("y")
}
`

@(private = "file")
STALE :: `package fx

// odx:ignore unchecked-error there is nothing to drop here
keep :: proc() {
}
`

@(test)
an_ignore_is_unused_only_where_its_rules_could_run :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(
        t,
        {
            {path = "stale.odin", text = STALE},
            {path = "drop_windows.odin", text = DROPS},
            {path = "tagged.odin", text = DROPS_IN_A_TEST},
        },
    )
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    apply_ignores(fx.packages[:], &result)
    sort_and_dedupe_findings(&result.findings)
    unused := make([dynamic]string, context.temp_allocator)
    for f in result.findings {
        if f.rule == .Ignore_Unused {
            _, _ = append(&unused, fmt.tprintf("%s:%d", f.path, f.line))
        }
    }
    testing.expectf(t, slice.equal(unused[:], []string{"stale.odin:3"}), "got %v", unused)
}
