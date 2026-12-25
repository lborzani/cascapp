// Todas as suítes do projeto, em paralelo, com um comando. A CI usa este mesmo
// arquivo: suíte nova entra na lista daqui e roda nos dois lugares.
//
//   node tools/test.mjs                  tudo que dá para rodar nesta máquina
//   node tools/test.mjs telas ble        só estes grupos
//   node tools/test.mjs uno              só as suítes com "uno" no nome
//
//   GODOT        o executável do Godot (padrão: `godot` do PATH)
//   POCKETBASE   o executável do PocketBase, para o grupo `contas`, na versão do
//                `pocketbase/Dockerfile` (padrão: `pocketbase` do PATH)
//   JOBS         quantas suítes ao mesmo tempo (padrão: metade dos núcleos, até 6)
//
// Sem argumento, o grupo que não tem o que precisa é pulado, e o fim diz qual.
// Pedido pelo nome, ele falha. Cada suíte tem um `user://` só dela, e o log fica
// na pasta que a primeira linha mostra.
//
// Classe nova (`class_name`) pede `godot --headless --path . --import` antes.
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const GODOT = process.env.GODOT ?? 'godot';
const POCKETBASE = process.env.POCKETBASE ?? 'pocketbase';
const JOBS = Number(process.env.JOBS) || Math.min(6, Math.max(2, os.availableParallelism() >> 1));
const LIMIT_MS = 360_000;
const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'cascapp-testes-'));
const UDP_SECRET = 'segredo-de-teste-sem-valor-nenhum-fora-daqui';

// `tscn` é a suíte que precisa dos autoloads. `fps` anda 1/60 s por quadro sem
// esperar o relógio: a física roda inteira em segundos. As demoradas vêm antes,
// para não sobrarem sozinhas no fim.
const TELAS = [
  { name: 'kart_tune_probe', fps: true },
  { name: 'kart_cup_probe', fps: true },
  ...['serra', 'parque', 'vila', 'metropole', 'orla', 'salao', 'fliperama'].map((track) => (
    { name: 'kart_race_probe', as: `kart_race_${track}`, fps: true, args: ['--', track] })),
  ...['serra', 'parque', 'vila', 'metropole', 'orla', 'salao', 'fliperama'].map((track) => (
    { name: 'kart_items_probe', as: `kart_itens_${track}`, fps: true, args: ['--', track] })),
  { name: 'scene_probe', tscn: true },
  { name: 'resync_probe', tscn: true },
  { name: 'test_runner' },
  { name: 'volley_probe' },
  { name: 'volley_net_probe' },
  { name: 'volley_net_probe', as: 'volley_net_ruim', args: ['--', 'ruim'] },
  { name: 'pool_scene_probe', tscn: true },
  { name: 'uno_scene_probe', tscn: true },
  { name: 'truco_scene_probe', tscn: true },
  { name: 'pool_bot_probe' },
  { name: 'pool_probe' },
  { name: 'ota_probe', tscn: true },
  { name: 'ui_kit_probe' },
  { name: 'ludo_probe', tscn: true },
  { name: 'monopoly_probe' },
  { name: 'uno_probe', tscn: true },
  { name: 'truco_probe', tscn: true },
  { name: 'bowling_probe' },
  { name: 'bowling_physics_probe', fps: true },
  { name: 'bowling_scene_probe', fps: true, tscn: true },
  { name: 'kart_physics_probe', fps: true },
  { name: 'kart_hazards_probe', fps: true },
  { name: 'kart_items_probe', fps: true },
  { name: 'kart_scene_probe', fps: true },
  { name: 'kart_net_probe', fps: true },
  { name: 'volley_scene_probe', fps: true },
  { name: 'sound_probe', fps: true, tscn: true },
  { name: 'avatar_import_probe' },
  { name: 'avatar_bust_probe', tscn: true },
];

// O que cada jogo leva no `welcome` (assentos, bots, semente, regra da casa) e que,
// divergindo, não dá erro: dá duas partidas diferentes, uma em cada aparelho.
const PARTIDAS = [
  'relay_smoke', 'table_smoke', 'ludo_net_smoke', 'ludo_bots_smoke', 'uno_net_smoke',
  'truco_net_smoke', 'bowling_net_smoke', 'monopoly_net_smoke', 'pool_net_smoke', 'look_smoke',
].map((name) => ({ name }));

// Contra um relay de verdade. O `live_smoke` sobe e derruba o canal UDP na 7777, e
// por isso tem um relay só dele: as outras veem o canal fora do ar do começo ao fim.
// O `friends_smoke` também tem o seu, que confere contas de mentira.
const REDE = [
  { name: 'lobby_stress', args: ['--', '--rounds=20'] },
  { name: 'rejoin_smoke' },
  // Abre salas, uma delas pública: contra o relay de produção ela apareceria na
  // lista de quem está jogando.
  { name: 'pairing_probe', tscn: true },
  { name: 'spectate_smoke' },
  { name: 'next_up_smoke' },
  { name: 'live_smoke', needs: 'live' },
  // Três aparelhos jogando de verdade: com o canal UDP fora do ar e com ele no ar.
  { name: 'kart_net_smoke', tscn: true },
  { name: 'kart_net_smoke', as: 'kart_net_smoke_udp', tscn: true, needs: 'udp' },
  { name: 'kart_net_smoke', as: 'kart_net_volta', tscn: true, args: ['--', 'volta'] },
  { name: 'kart_net_smoke', as: 'kart_net_volta_udp', tscn: true, needs: 'udp', args: ['--', 'volta'] },
  { name: 'kart_net_smoke', as: 'kart_net_campeonato', tscn: true, args: ['--', 'campeonato'] },
  { name: 'kart_net_smoke', as: 'kart_net_campeonato_udp', tscn: true, needs: 'udp', args: ['--', 'campeonato'] },
  { name: 'kart_net_smoke', as: 'kart_net_saltos', tscn: true, args: ['--', 'saltos'] },
  { name: 'kart_net_smoke', as: 'kart_net_saltos_udp', tscn: true, needs: 'udp', args: ['--', 'saltos'] },
  { name: 'kart_net_smoke', as: 'kart_net_itens', tscn: true, args: ['--', 'itens'] },
  { name: 'kart_net_smoke', as: 'kart_net_itens_udp', tscn: true, needs: 'udp', args: ['--', 'itens'] },
  { name: 'volley_net_smoke', tscn: true },
  { name: 'volley_net_smoke', as: 'volley_net_smoke_udp', tscn: true, needs: 'udp' },
  { name: 'volley_net_smoke', as: 'volley_net_volta', tscn: true, args: ['--', 'volta'] },
  { name: 'volley_net_smoke', as: 'volley_net_volta_udp', tscn: true, needs: 'udp', args: ['--', 'volta'] },
  { name: 'friends_smoke', tscn: true, needs: 'friends' },
  ...PARTIDAS,
];

const CONTAS = [
  'account_probe', 'gifts_probe', 'missions_probe', 'shop_probe', 'games_probe',
  'blocks_probe', 'crash_probe', 'recovery_probe', 'report_probe',
].map((name) => ({ name, tscn: true }));

const cleanups = [];

const groups = {
  // Regras e telas, sem rede: o endereço do relay não responde, para nenhuma delas
  // falar com o de produção.
  telas: {
    missing: () => tool(GODOT, 'GODOT'),
    jobs: () => TELAS.map((suite) => () => godot('telas', suite, { CHESS_RELAY_URL: 'ws://127.0.0.1:9/ws' })),
  },
  // As partidas pelo Bluetooth falso (`tests/fake_ble.gd`), contra o relay em
  // miniatura do anfitrião (`net/ble_room.gd`).
  ble: {
    missing: () => tool(GODOT, 'GODOT'),
    jobs: () => [{ name: 'ble_smoke' }, ...PARTIDAS].map(
      (suite) => () => godot('ble', suite, { CHESS_RELAY_URL: 'ble://' })
    ),
  },
  rede: {
    missing: () => tool(GODOT, 'GODOT') ?? tool('go', 'go', ['version']) ?? relayDeps(),
    jobs: async () => {
      buildRelay();
      // Sempre no mesmo caminho: o firewall do Windows pergunta uma vez por programa.
      const live = path.join(ROOT, 'live', process.platform === 'win32' ? 'live.exe' : 'live');
      must('go', ['build', '-o', live, '.'], path.join(ROOT, 'live'));
      const ports = {
        undefined: await startRelay('relay', '127.0.0.1:9'),
        live: await startRelay('relay-live', '127.0.0.1:7777'),
        friends: await startFriendsRelay(),
        udp: await startRelay('relay-udp', '127.0.0.1:7778'),
      };
      // O das partidas em tempo real fica no ar; o `live_smoke` derruba o dele.
      const server = start(live, [], { CASCAPP_UDP_SECRET: UDP_SECRET, PORT: '7778' }, path.join(OUT, 'live-udp.log'));
      cleanups.push(() => server.kill());
      return REDE.map((suite) => () => godot('rede', suite, {
        CHESS_RELAY_URL: `ws://127.0.0.1:${ports[suite.needs]}/ws`,
        ...(suite.needs === 'udp' ? { EXPECT_UDP: '1' } : {}),
        ...(suite.needs === 'live' ? { CASCAPP_UDP_SECRET: UDP_SECRET, LIVE_BIN: live } : {}),
      }));
    },
  },
  contas: {
    missing: () => tool(GODOT, 'GODOT') ?? tool(POCKETBASE, 'POCKETBASE'),
    jobs: () => CONTAS.map((suite) => () => withPocketBase(suite)),
  },
  // Os testes que não passam pelo Godot.
  servidores: {
    missing: () => tool('go', 'go', ['version']) ?? relayDeps(),
    jobs: () => {
      buildRelay();
      const hooks = files('pocketbase', /\.test\.js$/);
      return [
        () => run('servidores', 'relay', process.execPath, ['--test', ...files('relay/dist', /\.test\.js$/)]),
        () => run('servidores', 'hooks', process.execPath, ['--test', ...hooks]),
        () => run('servidores', 'live_vet', 'go', ['vet', './...'], {}, path.join(ROOT, 'live')),
        () => run('servidores', 'live_test', 'go', ['test', './...'], {}, path.join(ROOT, 'live')),
      ];
    },
  },
};

const asked = process.argv.slice(2);
const chosen = asked.filter((word) => word in groups);
const words = asked.filter((word) => !(word in groups));
const results = [];
const skipped = [];
process.on('SIGINT', () => { cleanup(); process.exit(130); });

console.log(`${JOBS} ao mesmo tempo, logs em ${OUT}`);
const queue = [];
for (const [name, group] of Object.entries(groups)) {
  if (chosen.length > 0 && !chosen.includes(name)) continue;
  const missing = group.missing();
  if (missing !== null) {
    skipped.push(`${name}: ${missing}`);
    if (chosen.includes(name)) results.push({ ok: false });
    continue;
  }
  try {
    queue.push(...(await group.jobs()));
  } catch (error) {
    console.log(`FALHOU  ${name}: ${error.message}`);
    results.push({ ok: false });
  }
}
await Promise.all(Array.from({ length: JOBS }, async () => {
  for (let job = queue.shift(); job !== undefined; job = queue.shift()) {
    const result = await job();
    if (result !== null) results.push(result);
  }
}));
cleanup();

const failed = results.filter((result) => !result.ok).length;
for (const line of skipped) console.log(`PULADO  ${line}`);
console.log(`${results.length - failed} passaram, ${failed} falharam${skipped.length ? `, ${skipped.length} grupo(s) pulado(s)` : ''}`);
process.exit(failed > 0 || results.length === 0 ? 1 : 0);

/** Uma suíte do Godot, com `user://` próprio. */
function godot(group, suite, env = {}) {
  const name = suite.as ?? suite.name;
  const home = path.join(OUT, `${group}-${name}-user`);
  const target = suite.tscn ? [`res://tests/${suite.name}.tscn`] : ['--script', `res://tests/${suite.name}.gd`];
  const args = ['--headless', '--path', '.', ...(suite.fps ? ['--fixed-fps', '60'] : []), ...target, ...(suite.args ?? [])];
  return run(group, name, GODOT, args, { APPDATA: home, XDG_DATA_HOME: home, ...env });
}

/** Roda e conta. `null` quando a suíte não foi pedida. */
async function run(group, name, command, args, env = {}, cwd = ROOT) {
  if (words.length > 0 && !words.some((word) => name.includes(word))) return null;
  if (env.APPDATA) fs.mkdirSync(env.APPDATA, { recursive: true });
  const log = path.join(OUT, `${group}-${name}.log`);
  const started = Date.now();
  const child = start(command, args, env, log, cwd);
  const timer = setTimeout(() => { fs.appendFileSync(log, '\ntempo esgotado\n'); kill(child); }, LIMIT_MS);
  const code = await new Promise((resolve) => {
    child.once('error', () => resolve(-1));
    child.once('exit', resolve);
  });
  clearTimeout(timer);
  const ok = code === 0;
  const lines = fs.readFileSync(log, 'utf8').trimEnd().split('\n');
  // O Godot sai com 0 mesmo quando um script não carregou.
  const errors = lines.filter((line) => line.includes('SCRIPT ERROR')).length;
  const note = errors > 0 ? `  (${errors} SCRIPT ERROR no log)` : '';
  console.log(`${ok ? 'ok    ' : 'FALHOU'}  ${group.padEnd(10)} ${name.padEnd(24)} ${Math.round((Date.now() - started) / 1000)} s${note}`);
  if (!ok) {
    const bad = lines.filter((line) => /FALHOU|\bFAIL\b|SCRIPT ERROR|not ok|✖/.test(line)).slice(0, 15);
    for (const line of [...bad, '…', ...lines.slice(-15)]) console.log(`        ${line}`);
  }
  return { ok };
}

/** Um banco e um servidor por suíte: o limite de contas por minuto é por servidor. */
async function withPocketBase(suite) {
  if (words.length > 0 && !words.some((word) => suite.name.includes(word))) return null;
  const dir = path.join(OUT, `contas-${suite.name}-pb`);
  const shared = ['--dir', dir, '--migrationsDir', path.join(ROOT, 'pocketbase/pb_migrations'), '--hooksDir', path.join(ROOT, 'pocketbase/pb_hooks')];
  const env = {
    CASCAPP_RELAY_SECRET: 'segredo-de-teste',
    CASCAPP_PB_SUPERUSER: 'probe@ci.test:senha-da-ci-123',
    CASCAPP_MAIL_CAPTURE: '1',
  };
  const port = await freePort();
  must(POCKETBASE, ['superuser', 'upsert', ...env.CASCAPP_PB_SUPERUSER.split(':'), ...shared], ROOT);
  const server = start(POCKETBASE, ['serve', '--http', `127.0.0.1:${port}`, '--automigrate=false', ...shared], env, path.join(OUT, `contas-${suite.name}-pb.log`));
  cleanups.push(() => server.kill());
  await listening(port);
  const result = await godot('contas', suite, { ...env, CASCAPP_PB_URL: `http://127.0.0.1:${port}` });
  server.kill();
  return result;
}

async function startRelay(name, udp) {
  const port = await freePort();
  const env = { PORT: String(port), CASCAPP_UDP_SECRET: UDP_SECRET, CASCAPP_UDP_ADDR: udp };
  const relay = start(process.execPath, ['relay/dist/main.js'], env, path.join(OUT, `${name}.log`));
  cleanups.push(() => relay.kill());
  await listening(port);
  return port;
}

/** O token é o nome da conta (ver `tests/friends_smoke.gd`). */
async function startFriendsRelay() {
  const port = await freePort();
  const code = `import('./relay/dist/server.js').then((m) => {
    const ids = { ana: 'anaanaanaana123', bia: 'biabiabiabia123' };
    const verifyToken = async (t) => (ids[t] ? { id: ids[t], name: t, avatar: '', elo: 1200 } : null);
    m.createRelay({ verifyToken }).listen(${port}, '127.0.0.1');
  })`;
  const relay = start(process.execPath, ['-e', code], {}, path.join(OUT, 'relay-friends.log'));
  cleanups.push(() => relay.kill());
  await listening(port);
  return port;
}

function buildRelay() {
  must(process.execPath, ['node_modules/typescript/bin/tsc'], path.join(ROOT, 'relay'));
}

function start(command, args, env, log, cwd = ROOT) {
  const out = fs.openSync(log, 'w');
  const child = spawn(command, args, { cwd, env: { ...process.env, ...env }, stdio: ['ignore', out, out], windowsHide: true });
  fs.closeSync(out);
  child.on('error', () => {});
  return child;
}

/** No Windows o Godot de console é só um lançador: o `kill` deixaria o jogo vivo. */
function kill(child) {
  if (process.platform === 'win32') spawnSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { windowsHide: true });
  else child.kill('SIGKILL');
}

function must(command, args, cwd) {
  const done = spawnSync(command, args, { cwd, encoding: 'utf8', windowsHide: true });
  if (done.status !== 0) throw new Error(`${path.basename(command)} ${args[0]}: ${(done.stderr || done.stdout || String(done.error)).trim().slice(-600)}`);
}

/** O que falta para usar `command`, ou `null` se ele roda. */
function tool(command, label, args = ['--version']) {
  return spawnSync(command, args, { windowsHide: true }).error === undefined ? null : `não achei ${label} (${command})`;
}

function relayDeps() {
  return fs.existsSync(path.join(ROOT, 'relay/node_modules/typescript')) ? null : 'falta `npm ci` em relay/';
}

function files(dir, pattern) {
  return fs.readdirSync(path.join(ROOT, dir)).filter((name) => pattern.test(name)).map((name) => path.join(ROOT, dir, name));
}

function freePort() {
  return new Promise((resolve) => {
    const server = net.createServer().listen(0, '127.0.0.1', () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

async function listening(port) {
  for (let i = 0; i < 100; i++) {
    const open = await new Promise((resolve) => {
      const socket = net.connect(port, '127.0.0.1', () => { socket.destroy(); resolve(true); });
      socket.once('error', () => resolve(false));
    });
    if (open) return;
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  throw new Error(`nada respondeu na porta ${port}; veja os logs`);
}

function cleanup() {
  for (const stop of cleanups.splice(0)) stop();
}
