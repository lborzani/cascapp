/// <reference path="../pb_data/types.d.ts" />

// Os itens do avatar (`core/cosmetics.gd`, gerados por `art/avatar/build_avatar.py`)
// entram na loja com preço. O que o avatar veste sem escolha (cabelo curto,
// camiseta, calça e tênis) e as cores não têm linha: são grátis. A Jaqueta
// Pioneira (`top_pioneer`) entra como exclusiva e no kit dos testadores
// (`pb_hooks/presentes.js` `TESTER_KIT`); quem já ganhou o kit recebe a jaqueta
// num presente à parte, "Do cascapp", na caixa de Presentes.
const PRICES = {
  hair_buzz: 150, hair_long: 250, hair_bun: 200, hair_curly: 250, hair_spiky: 200,
  hat_cap: 200, hat_beanie: 200, hat_bucket: 250, hat_crown: 500,
  face_glasses: 150, face_shades: 200, face_visor: 300,
  top_tank: 150, top_hoodie: 300, top_bowling: 350,
  bottom_shorts: 150, bottom_joggers: 250,
  shoes_boots: 300, shoes_bowling: 350,
}
const PIONEER = ["top_pioneer"]
const MESSAGE = "O avatar chegou, e os fundadores vestem a Jaqueta Pioneira. Valeu por estar aqui desde o começo!"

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
