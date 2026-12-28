package odx

import "core:mem/virtual"
import "core:strings"
import "core:testing"

// A shape of nesting that `core:odin/parser` recurses on, as `open` repeated, then `middle`, then
// `close` repeated. `compiler_dies_at` is the smallest depth at which the pinned compiler's
// `odin check` ended by a signal when it was bisected.
@(private = "file")
Nesting_Shape :: struct {
    name:                string,
    head, open:          string,
    middle, close, tail: string,
    compiler_dies_at:    u32,
    brackets:            bool,
}

@(private = "file", rodata)
NESTING_SHAPES := [?]Nesting_Shape {
    {"parentheses", "X :: ", "(", "1", ")", "\n", 3285, true},
    {
        "else if",
        "f :: proc(c: bool) {\n\tif c {\n\t}",
        " else if c {\n\t}",
        "",
        "",
        "\n}\n",
        820,
        false,
    },
    {"unary operators", "X :: ", "- ", "1", "", "\n", 8655, false},
    {"pointers", "X :: ", "^", "int", "", "\n", 3383, false},
    {
        "ternaries",
        "f :: proc(c: bool) -> int {\n\treturn ",
        "c ? 1 : ",
        "0",
        "",
        "\n}\n",
        1040,
        false,
    },
    {"procedure literals", "f :: proc() {\n", "p := proc() {\n", "", "}\n", "}\n", 1479, true},
    {"binary operators", "X :: ", "1 + ", "1", "", "\n", 4750, false},
    {"array types", "X :: ", "[1]", "int", "", "\n", 3871, false},
    {"250 pointers per parenthesis", "x: ", POINTERS250 + "(", "int", ")", "\n", 65, false},
    {"map types", "x: ", "map[int]", "int", "", "\n", 3871, false},
    {"distinct types", "X :: ", "distinct ", "int", "", "\n", 3578, false},
    {"procedure results", "x: ", "proc() -> ", "int", "", "\n", 3236, false},
}

@(private = "file")
POINTERS250 :: POINTERS50 + POINTERS50 + POINTERS50 + POINTERS50 + POINTERS50

@(private = "file")
POINTERS50 :: "^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^"

// odx must never end on a file the compiler accepts, so the work stack has to carry the parser
// well past the depth that ends the compiler. Twice that depth is the margin the stack was sized
// against.
@(test)
the_work_stack_carries_the_parser_twice_as_deep_as_the_compiler_goes :: proc(t: ^testing.T) {
    failed := run_on_work_stack(proc() -> i32 {
        arena: virtual.Arena
        ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
        defer virtual.arena_destroy(&arena)
        context.allocator = virtual.arena_allocator(&arena)
        failed: i32
        for shape, i in NESTING_SHAPES {
            depth := 2 * shape.compiler_dies_at
            if shape.brackets {
                depth = min(depth, NEST_LIMIT - 1)
            }
            source := strings.concatenate(
                {
                    "package a\n\n",
                    shape.head,
                    strings.repeat(shape.open, int(depth), context.allocator),
                    shape.middle,
                    strings.repeat(shape.close, int(depth), context.allocator),
                    shape.tail,
                },
                context.allocator,
            )
            if _, parse_error := parse_source(source, context.allocator); parse_error != nil {
                failed |= 1 << u32(i)
            }
            virtual.arena_free_all(&arena)
        }
        return failed
    })
    for shape, i in NESTING_SHAPES {
        testing.expectf(t, failed & (1 << u32(i)) == 0, "%s didn't parse", shape.name)
    }
}

@(test)
run_on_work_stack_returns_what_the_work_returns :: proc(t: ^testing.T) {
    testing.expect_value(t, run_on_work_stack(proc() -> i32 {return 7}), 7)
}

@(test)
parse_source_reports_a_file_without_a_package_clause :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator

    cases := []struct {
        name, source: string,
        offset:       u32,
    } {
        {"a 0-byte file, for which the parser reports nothing", "", 0},
        {"a file of blank lines", "\n\n", 2},
        {"a comment-only file", "// note\n", 8},
    }
    for c in cases {
        _, parse_error := parse_source(c.source, context.allocator)
        e, found := parse_error.?
        testing.expectf(
            t,
            found && e.offset == c.offset && e.message == NO_PACKAGE_MESSAGE,
            "%s: got %v",
            c.name,
            parse_error,
        )
    }
}

@(private = "file", require_results)
nested_source :: proc(open, close: string, depth: i32) -> string {
    return strings.concatenate(
        {
            "package a\n\nX :: ",
            strings.repeat(open, int(depth), context.allocator),
            "1",
            strings.repeat(close, int(depth), context.allocator),
            "\n",
        },
        context.allocator,
    )
}

@(private = "file", require_results)
repeated :: proc(piece: string, count: i32) -> string {
    return strings.repeat(piece, int(count), context.allocator)
}

@(test)
parse_source_refuses_bracket_nesting_past_the_limit_the_compiler_already_rejects :: proc(
    t: ^testing.T,
) {
    failed := run_on_work_stack(proc() -> i32 {
        arena: virtual.Arena
        ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
        defer virtual.arena_destroy(&arena)
        context.allocator = virtual.arena_allocator(&arena)
        failed: i32
        prefix := len("package a\n\nX :: ")
        _, at_limit := parse_source(nested_source("(", ")", NEST_LIMIT), context.allocator)
        if at_limit != nil {
            failed |= 1
        }
        _, over := parse_source(nested_source("(", ")", NEST_LIMIT + 1), context.allocator)
        e, found := over.?
        if !found || e.offset != u32(prefix + NEST_LIMIT) {
            failed |= 2
        }
        if !strings.contains(e.message, "nested too deeply") {
            failed |= 4
        }
        _, mixed := parse_source(
            nested_source("{[(", ")]}", NEST_LIMIT / 3 + 1),
            context.allocator,
        )
        if mixed == nil {
            failed |= 8
        }
        text := strings.concatenate(
            {"package a\n\n// ", repeated("(", 3000), "\nX :: \"", repeated("{", 3000), "\"\n"},
            context.allocator,
        )
        if _, in_text := parse_source(text, context.allocator); in_text != nil {
            failed |= 16
        }
        row := strings.concatenate(
            {"package a\n\nX :: ", repeated("[1]", 3000), "int\n"},
            context.allocator,
        )
        if _, in_row := parse_source(row, context.allocator); in_row != nil {
            failed |= 32
        }
        return failed
    })
    testing.expect(t, failed & 1 == 0, "a file at the limit parses")
    testing.expect(t, failed & 2 == 0, "a file past the limit is refused at the bracket")
    testing.expect(t, failed & 4 == 0, "the message says the nesting is too deep")
    testing.expect(t, failed & 8 == 0, "mixed brackets count together")
    testing.expect(t, failed & 16 == 0, "brackets in a comment or a string don't count")
    testing.expect(t, failed & 32 == 0, "closed pairs in a row don't count")
}

@(private = "file", require_results)
flat_source :: proc(before, piece, after: string, count: i32) -> string {
    return strings.concatenate(
        {
            "package a\n\nX :: ",
            before,
            strings.repeat(piece, int(count), context.allocator),
            after,
            "\n",
        },
        context.allocator,
    )
}

@(test)
parse_source_refuses_a_flat_chain_of_operators_past_the_limit :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    prefix := len("package a\n\nX :: ")
    _, at_limit := parse_source(flat_source("1", " + 1", "", CHAIN_LIMIT), context.allocator)
    testing.expect(t, at_limit == nil, "a chain at the limit parses")
    _, over := parse_source(flat_source("1", " + 1", "", CHAIN_LIMIT + 1), context.allocator)
    e, found := over.?
    testing.expect(t, found, "a chain past the limit is refused")
    testing.expect(t, strings.contains(e.message, "nested too deeply"), e.message)
    testing.expect(t, e.offset > u32(prefix), "the error points into the chain")
    _, prefixed := parse_source(flat_source("", "!", "true", CHAIN_LIMIT + 1), context.allocator)
    testing.expect(t, prefixed != nil, "a run of prefix operators past the limit is refused")
    items: i32 = CHAIN_LIMIT * 2
    table := strings.repeat("1 + 1, ", int(items), context.allocator)
    _, listed := parse_source(
        strings.concatenate({"package a\n\nX :: []int{", table, "}\n"}, context.allocator),
        context.allocator,
    )
    testing.expect(t, listed == nil, "a long list of short sums parses")
}
