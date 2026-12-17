/// <reference path="../pb_data/types.d.ts" />

// O evento ganha rascunho e aviso (regras em `pb_hooks/eventos.js`):
//
//   published   falso é rascunho: ninguém vê, mesmo dentro da janela
//   notice      o aviso que vai para os celulares quando começa; vazio, não vai
//   notified    quando o aviso saiu; só o servidor escreve
//
// A missão passa a pagar um conjunto: `reward_items`, uma lista de ids como a do
// kit de presente (`1764500000_presente_kit.js`), no lugar do `reward_item` único.
//
// E os itens do Natal entram no catálogo como exclusivos. Tem de rodar antes de
// sair a versão do app que os traz: item sem registro em `shop_items` é grátis.
const ITEMS = [
  "pieces_christmas", "board_snow", "ball_ornament", "cue_candy", "deck_christmas", "token_tree",
  "frame_lights", "title_christmas", "hat_santa", "banner_village", "name_frost",
]

migrate((app) => {
  const events = app.findCollectionByNameOrId("events")
  events.fields.add(new BoolField({ name: "published" }))
  events.fields.add(new TextField({ name: "notice", max: 160 }))
  events.fields.add(new DateField({ name: "notified" }))
  app.save(events)
  // Os que já existiam valiam sem publicar.
  app.db().newQuery("UPDATE events SET published = TRUE").execute()

  const missions = app.findCollectionByNameOrId("missions")
  missions.fields.add(new JSONField({ name: "reward_items", maxSize: 2000 }))
  app.save(missions)
  app.db().newQuery("UPDATE missions SET reward_items = json_array(reward_item) WHERE reward_item != ''").execute()
  missions.fields.removeByName("reward_item")
  app.save(missions)

  const shop = app.findCollectionByNameOrId("shop_items")
  for (const item of ITEMS) {
    const row = new Record(shop)
    row.set("item", item)
    row.set("price", 0)
    row.set("exclusive", true)
    row.set("active", true)
    app.save(row)
  }
}, (app) => {
  for (const item of ITEMS) {
    app.delete(app.findFirstRecordByData("shop_items", "item", item))
  }
  const missions = app.findCollectionByNameOrId("missions")
  missions.fields.add(new TextField({ name: "reward_item", max: 40 }))
  app.save(missions)
  // Do conjunto, sobra o primeiro.
  app.db().newQuery("UPDATE missions SET reward_item = COALESCE(json_extract(reward_items, '$[0]'), '')").execute()
  missions.fields.removeByName("reward_items")
  app.save(missions)
  const events = app.findCollectionByNameOrId("events")
  for (const name of ["published", "notice", "notified"]) events.fields.removeByName(name)
  app.save(events)
})
