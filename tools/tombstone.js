// Lê o tombstone de um relato de crash (`crash_reports.trace`, protobuf do
// `tombstone.proto` do AOSP) sem protoc: assinatura do sistema, sinal, causa e a
// pilha da thread que caiu. Aceita o tombstone cortado (o app manda até 192 KB).
//
//   echo "<trace>" | base64 -d > t.pb && node tools/tombstone.js t.pb [all]
//
// `all` mostra a pilha de todas as threads. Os frames do `libgodot_android.so`
// vêm sem nome; ver o runbook "Ler relato de crash do Cascapp" para traduzir.
const buf = require("fs").readFileSync(process.argv[2])
function varint(b, i) { let r = 0n, s = 0n; for (;;) { if (i >= b.length) throw "eof"; const c = b[i++]; r |= BigInt(c & 0x7f) << s; s += 7n; if (!(c & 0x80)) return [r, i] } }
function fields(b) {
  const out = []; let i = 0
  try {
    while (i < b.length) {
      let k; [k, i] = varint(b, i); const f = Number(k >> 3n), t = Number(k & 7n)
      if (t === 0) { let v; [v, i] = varint(b, i); out.push([f, v]) }
      else if (t === 2) { let l; [l, i] = varint(b, i); l = Number(l); if (i + l > b.length) { out.push([f, b.subarray(i), true]); break } out.push([f, b.subarray(i, i + l)]); i += l }
      else if (t === 1) { out.push([f, b.readBigUInt64LE(i)]); i += 8 }
      else if (t === 5) { out.push([f, b.readUInt32LE(i)]); i += 4 }
      else break
    }
  } catch (_) {}
  return out
}
const str = (x) => Buffer.isBuffer(x) ? x.toString("utf8") : String(x)
const top = fields(buf)
const get = (fs, n) => fs.filter((x) => x[0] === n).map((x) => x[1])
console.log("fingerprint:", str(get(top, 2)[0]))
console.log("timestamp:", str(get(top, 4)[0]), "pid:", get(top, 5)[0], "tid:", get(top, 6)[0])
const tid = get(top, 6)[0]
for (const s of get(top, 10)) { const sf = fields(s); console.log("signal:", str(get(sf, 2)[0]), str(get(sf, 4)[0]), "fault addr:", (get(sf, 9)[0] ?? 0n).toString(16)) }
for (const a of get(top, 14)) console.log("abort:", str(a))
for (const c of get(top, 15)) console.log("cause:", str(get(fields(c), 1)[0]))
for (const entry of get(top, 16)) {
  const e = fields(entry); const key = get(e, 1)[0]; const th = get(e, 2)[0]
  if (!th) continue
  const tf = fields(th)
  if (BigInt(key) !== BigInt(tid) && process.argv[3] !== "all") continue
  console.log(`\nthread ${key} "${str(get(tf, 2)[0])}"`)
  for (const n of get(tf, 7)) console.log("  note:", str(n))
  get(tf, 4).forEach((fr, idx) => {
    const ff = fields(fr)
    console.log(`  #${String(idx).padStart(2, "0")} pc ${(get(ff, 1)[0] ?? 0n).toString(16).padStart(8, "0")} ${str(get(ff, 6)[0] ?? "")} ${str(get(ff, 4)[0] ?? "")}${get(ff, 5)[0] ? "+" + get(ff, 5)[0] : ""}`)
  })
}
const logs = get(top, 18)
console.log("\nlog buffers:", logs.length)
for (const lb of logs) { const lf = fields(lb); console.log("buffer", str(get(lf, 1)[0]), "entries", get(lf, 2).length)
  for (const le of get(lf, 2).slice(-60)) { const ef = fields(le); console.log("  ", str(get(ef, 6)[0] ?? ""), str(get(ef, 7)[0] ?? "").trim()) } }
