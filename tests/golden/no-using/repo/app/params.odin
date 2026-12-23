#+feature using-stmt
package app

Visitor :: proc(using item: ^Item)

visit :: proc(using item: ^Item) {
    base.id = 0
}
