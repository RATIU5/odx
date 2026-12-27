package odx

import "core:mem/virtual"
import "core:odin/ast"
import "core:strings"
import "core:testing"

@(private = "file")
DECL_SOURCE ::
    "package a\n\nlimit :: 4\n\nf :: proc() {\n    local := 9\n    local += 1\n}\n" +
    "\ng, h :: 1, 2\n"

@(private = "file", require_results)
offset_of :: proc(needle: string) -> u32 {
    return u32(strings.index(DECL_SOURCE, needle))
}

@(test)
decl_value_finds_a_declared_value_by_the_offset_of_its_name :: proc(t: ^testing.T) {
    arena: virtual.Arena
    ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
    defer virtual.arena_destroy(&arena)
    context.allocator = virtual.arena_allocator(&arena)
    tree, parse_error := parse_source(DECL_SOURCE, context.allocator)
    testing.expect(t, parse_error == nil)
    sources := Source_Cache {
        allocator = context.allocator,
    }
    value := decl_value(tree, &sources, 0, offset_of("limit ::"))
    literal, is_literal := value.derived.(^ast.Basic_Lit)
    testing.expect(t, is_literal && literal.tok.text == "4")
    local := decl_value(tree, &sources, 0, offset_of("local :="))
    testing.expect(t, local != nil)
    second := decl_value(tree, &sources, 0, offset_of("h ::"))
    second_literal, is_second := second.derived.(^ast.Basic_Lit)
    testing.expect(t, is_second && second_literal.tok.text == "2")
    testing.expect(t, decl_value(tree, &sources, 0, 3) == nil)
}

@(test)
decl_value_walks_a_tree_once_however_many_lookups_it_serves :: proc(t: ^testing.T) {
    arena: virtual.Arena
    ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
    defer virtual.arena_destroy(&arena)
    context.allocator = virtual.arena_allocator(&arena)
    tree, _ := parse_source(DECL_SOURCE, context.allocator)
    sources := Source_Cache {
        allocator = context.allocator,
    }
    _ = decl_value(tree, &sources, 0, offset_of("limit ::"))
    index := sources.decls[0]
    testing.expect_value(t, len(index), 5)
    _ = decl_value(tree, &sources, 0, offset_of("g,"))
    _ = decl_value(tree, &sources, 0, 3)
    testing.expect_value(t, len(sources.decls), 1)
    testing.expect_value(t, len(sources.decls[0]), 5)
}
