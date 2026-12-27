package odx

import "core:mem/virtual"
import "core:odin/ast"
import "core:os"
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
    sources := new_source_cache(context.allocator)
    value := decl_value(tree, &sources, "a.odin", offset_of("limit ::"))
    literal, is_literal := value.derived.(^ast.Basic_Lit)
    testing.expect(t, is_literal && literal.tok.text == "4")
    local := decl_value(tree, &sources, "a.odin", offset_of("local :="))
    testing.expect(t, local != nil)
    second := decl_value(tree, &sources, "a.odin", offset_of("h ::"))
    second_literal, is_second := second.derived.(^ast.Basic_Lit)
    testing.expect(t, is_second && second_literal.tok.text == "2")
    testing.expect(t, decl_value(tree, &sources, "a.odin", 3) == nil)
}

@(test)
decl_value_walks_a_tree_once_however_many_lookups_it_serves :: proc(t: ^testing.T) {
    arena: virtual.Arena
    ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
    defer virtual.arena_destroy(&arena)
    context.allocator = virtual.arena_allocator(&arena)
    tree, _ := parse_source(DECL_SOURCE, context.allocator)
    sources := new_source_cache(context.allocator)
    _ = decl_value(tree, &sources, "a.odin", offset_of("limit ::"))
    index := sources.decls["a.odin"]
    testing.expect_value(t, len(index), 5)
    _ = decl_value(tree, &sources, "a.odin", offset_of("g,"))
    _ = decl_value(tree, &sources, "a.odin", 3)
    testing.expect_value(t, len(sources.decls), 1)
    testing.expect_value(t, len(sources.decls["a.odin"]), 5)
}

@(test)
source_tree_is_shared_by_path_across_semantics_that_number_their_files_differently :: proc(
    t: ^testing.T,
) {
    dir, dir_error := os.make_directory_temp("", "odx-cache-*", context.temp_allocator)
    ensure(dir_error == nil, "no temp directory")
    path := strings.concatenate({dir, "/shared.odin"}, context.temp_allocator)
    ensure(os.write_entire_file(path, DECL_SOURCE) == nil, "can't write the fixture")
    defer {
        _ = os.remove_all(dir)
    }
    arena: virtual.Arena
    ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
    defer virtual.arena_destroy(&arena)
    sources := new_source_cache(virtual.arena_allocator(&arena))
    first := Semantics {
        files = {"other.odin", path},
    }
    second := Semantics {
        files = {path},
    }
    one := source_tree(first, &sources, 1)
    two := source_tree(second, &sources, 0)
    testing.expect(t, one != nil && one == two, "one parse serves both")
    testing.expect_value(t, len(sources.trees), 1)
    a := decl_value(one, &sources, path, offset_of("limit ::"))
    b := decl_value(two, &sources, path, offset_of("limit ::"))
    testing.expect(t, a != nil && a == b, "one index serves both")
}

@(test)
source_cache_drops_everything_once_its_arena_passes_the_budget :: proc(t: ^testing.T) {
    dir, dir_error := os.make_directory_temp("", "odx-cache-*", context.temp_allocator)
    ensure(dir_error == nil, "no temp directory")
    path := strings.concatenate({dir, "/kept.odin"}, context.temp_allocator)
    ensure(os.write_entire_file(path, DECL_SOURCE) == nil, "can't write the fixture")
    defer {
        _ = os.remove_all(dir)
    }
    arena: virtual.Arena
    ensure(virtual.arena_init_growing(&arena) == nil, "out of memory")
    defer virtual.arena_destroy(&arena)
    sources := new_source_cache(virtual.arena_allocator(&arena))
    sem := Semantics {
        files = {path},
    }
    _ = source_tree(sem, &sources, 0)
    testing.expect_value(t, len(sources.trees), 1)
    reset_source_cache_over(&sources, &arena, 1 << 40)
    testing.expect_value(t, len(sources.trees), 1)
    reset_source_cache_over(&sources, &arena, 0)
    testing.expect_value(t, len(sources.trees), 0)
    testing.expect_value(t, len(sources.texts), 0)
    testing.expect_value(t, len(sources.decls), 0)
    testing.expect(t, source_tree(sem, &sources, 0) != nil, "it parses again after a reset")
}
