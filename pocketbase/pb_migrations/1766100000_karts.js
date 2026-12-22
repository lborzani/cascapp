/// <reference path="../pb_data/types.d.ts" />

// Os karts da loja (`core/cosmetics.gd`, gerados por `art/kart/build_karts.py`).
// O padrão não tem linha: é grátis. O Kart Pioneiro (`kart_pioneer`) entra como
// exclusivo e no kit dos testadores (`pb_hooks/presentes.js` `TESTER_KIT`); quem
// já ganhou o kit recebe o kart num presente à parte, na caixa de Presentes.
const PRICES = {
  kart_rolima: 200, kart_formula: 300, kart_calhambeque: 400,
  kart_batebate: 450, kart_banheira: 500, kart_tubarao: 600,
}
const PIONEER = ["kart_pioneer"]
const MESSAGE = "O Kart chegou, e os fundadores correm de foguete. Valeu por estar aqui desde o começo!"

migrate((app) => {
  const shop = app.findCollectionByNameOrId("shop_items")
  const add = (item, price, exclusive) => {
    try {
      app.findFirstRecordByData("shop_items", "item", item)
      return
    } catch (_) {
      // Ainda não está no catálogo.
    }
    const row = new Record(shop)
    row.set("item", item)
    row.set("price", price)
    row.set("exclusive", exclusive)
    row.set("active", true)
    app.save(row)
  }
  for (const item of Object.keys(PRICES)) add(item, PRICES[item], false)
  for (const item of PIONEER) add(item, 0, true)

  const gifts = app.findCollectionByNameOrId("gifts")
  // O dia de Brasília, como `loja.brDay`.
  const day = new Date(Date.now() - 3 * 3600 * 1000).toISOString().slice(0, 10)
  const testers = app.findRecordsByFilter("users", "tester_kit = true", "", 0, 0)
  for (let i = 0; i < testers.length; i++) {
    const user = testers[i]
    // O `owned` é um campo JSON: lido como texto, como `loja.jsonOf`.
    let owned = []
    try {
      owned = JSON.parse(user.getString("owned") || "[]") || []
    } catch (_) {
      owned = []
    }
    const missing = PIONEER.filter((item) => !owned.includes(item))
    if (missing.length === 0) continue
    const gift = new Record(gifts)
    gift.set("to", user.id)
    gift.set("item", "")
    gift.set("coins", 0)
    gift.set("items", missing)
    gift.set("message", MESSAGE)
    gift.set("day", day)
    gift.set("opened", false)
    app.save(gift)
  }
}, (app) => {
  for (const item of Object.keys(PRICES).concat(PIONEER)) {
    try {
      app.delete(app.findFirstRecordByData("shop_items", "item", item))
    } catch (_) {
      // Já não estava.
    }
  }
})
