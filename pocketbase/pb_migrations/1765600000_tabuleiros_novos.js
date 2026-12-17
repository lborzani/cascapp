/// <reference path="../pb_data/types.d.ts" />

// Cinco tabuleiros novos do xadrez e das damas entram na loja com preço. Tem de
// rodar antes de sair a versão do app que os traz: item sem registro em
// `shop_items` é grátis.
const PRICES = {
  board_boardwalk: 300, board_leather: 300, board_tile: 250, board_cloth: 250, board_slate: 200,
}

migrate((app) => {
  const shop = app.findCollectionByNameOrId("shop_items")
  for (const item of Object.keys(PRICES)) {
    try {
      app.findFirstRecordByData("shop_items", "item", item)
      continue
    } catch (_) {
      // Ainda não está no catálogo.
    }
    const row = new Record(shop)
    row.set("item", item)
    row.set("price", PRICES[item])
    row.set("exclusive", false)
    row.set("active", true)
    app.save(row)
  }
}, (app) => {
  for (const item of Object.keys(PRICES)) {
    try {
      app.delete(app.findFirstRecordByData("shop_items", "item", item))
    } catch (_) {
      // Já não estava.
    }
  }
})
