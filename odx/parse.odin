package odx

import "base:runtime"
import "core:fmt"
import "core:odin/ast"
import "core:odin/parser"
import "core:odin/tokenizer"
import "core:strings"

File_Tag :: struct {
    // The tag's text after the `#+`.
    body: string,
    pos:  tokenizer.Pos,
}

// The part of a file before its declarations, read with the tokenizer so a file the parser can't
// read still has one.
Header :: struct {
    tags:           [dynamic]File_Tag,
    // The identifier after the first `package` token, or "" when there is none.
    name:           string,
    // The byte offset of that `package` token, or -1.
    package_offset: i64,
}

// TODO-UPDATE-COMMENT: `src` is now named `source`
// ---
// The tags and name borrow from `src`. Allocates the tag list with `allocator`.
scan_header :: proc(source: string, allocator: runtime.Allocator) -> (header: Header) {
    header.tags = make([dynamic]File_Tag, allocator)
    header.package_offset = -1
    t: tokenizer.Tokenizer
    tokenizer.init(&t, source, "", nil)
    // odx:ignore loop-bound each pass consumes a token and it ends at EOF
    for {
        token := tokenizer.scan(&t)
        #partial switch token.kind {
        case .EOF:
            return
        case .File_Tag:
            // The compiler's tokenizer ends a tag at any `/`, where core's ends it only at a
            // comment.
            text := token.text[len("#+"):]
            if i := strings.index_byte(text, '/'); i >= 0 {
                text = text[:i]
            }
            _, _ = append(&header.tags, File_Tag{text, token.pos})
        case .Package:
            header.package_offset = i64(token.pos.offset)
            if next := tokenizer.scan(&t); next.kind == .Ident {
                header.name = next.text
            }
            return
        }
    }
}

Parse_Error :: struct {
    offset:  u32,
    message: string,
}

NO_PACKAGE_MESSAGE :: "Expected a package declaration at the start of the file"

// The compiler refuses a file nested past 100 levels with a clean syntax error, so odx refuses one
// past ten times that before the parser recurses into it.
NEST_LIMIT :: 1000

#assert(NEST_LIMIT > 100)

NEST_MESSAGE :: "Code nested too deeply: the limit is 1000 levels of brackets"

// The parser also recurses once per operator in a run of them, and a run ends at a comma or a
// semicolon. The work stack carries a run of a million in a debug build, so this stays well under
// that and over the 17310 unary operators the work stack test parses.
CHAIN_LIMIT :: 100_000

#assert(CHAIN_LIMIT > 20_000)

CHAIN_MESSAGE :: "Code nested too deeply: the limit is 100000 operators in a row"

@(require_results)
find_deep_nesting :: proc(source: string) -> (offset: u32, message: string, found: bool) {
    scanner: tokenizer.Tokenizer
    tokenizer.init(&scanner, source, "", nil)
    depth, chain: u32
    for _ in 0 ..= len(source) {
        token := tokenizer.scan(&scanner)
        #partial switch token.kind {
        case .EOF:
            return 0, "", false
        case .Comma, .Semicolon:
            chain = 0
        case .Add,
             .Sub,
             .Mul,
             .Quo,
             .Mod,
             .Mod_Mod,
             .And,
             .Or,
             .Xor,
             .And_Not,
             .Shl,
             .Shr,
             .Cmp_And,
             .Cmp_Or,
             .Cmp_Eq,
             .Not_Eq,
             .Lt,
             .Gt,
             .Lt_Eq,
             .Gt_Eq,
             .Not,
             .Pointer:
            chain += 1
            if chain > CHAIN_LIMIT {
                return u32(token.pos.offset), CHAIN_MESSAGE, true
            }
        case .Open_Paren, .Open_Bracket, .Open_Brace:
            depth += 1
            if depth > NEST_LIMIT {
                return u32(token.pos.offset), NEST_MESSAGE, true
            }
        case .Close_Paren, .Close_Bracket, .Close_Brace:
            depth -= 1 if depth > 0 else 0
        }
    }
    return 0, "", false
}

// TODO-UPDATE-COMMENT: `src` is now named `source`
// ---
// Parses `src` with `core:odin/parser` and returns its AST, or the error at the smallest offset
// that the parser or its tokenizer reports. `parse_file` returns true even when it reports errors
// (probe P5), and reports none for a 0-byte file, which has the error of a file without a package
// clause here. The parser recurses once per level of nesting and has no limit of its own, so this
// needs the stack of `run_on_work_stack`. The AST is allocated with `context.allocator`, which
// suits a scratch arena, and the error's message with `allocator`.
@(require_results)
parse_source :: proc(
    source: string,
    allocator: runtime.Allocator,
) -> (
    file: ^ast.File,
    parse_error: Maybe(Parse_Error),
) {
    if offset, message, too_deep := find_deep_nesting(source); too_deep {
        return nil, Parse_Error{offset, message}
    }
    first: Maybe(Parse_Error)
    p := parser.default_parser()
    p.warn = nil
    // The handler gets no user data, so the capture travels in the context.
    p.err = proc(pos: tokenizer.Pos, message: string, args: ..any) {
        first := (^Maybe(Parse_Error))(context.user_ptr)
        if e, found := first^.?; found && e.offset <= u32(pos.offset) {
            return
        }
        first^ = Parse_Error {
            u32(pos.offset),
            fmt.aprintf(message, ..args, allocator = context.allocator),
        }
    }
    file = new(ast.File, context.allocator)
    file.src = source
    context.user_ptr = &first
    _ = parser.parse_file(&p, file)
    e, found := first.?
    switch {
    case found:
        return nil, Parse_Error{e.offset, strings.clone(e.message, allocator)}
    case file.pkg_decl == nil:
        return nil, Parse_Error{0, NO_PACKAGE_MESSAGE}
    }
    return file, nil
}
