import dgram from 'node:dgram';
import { WebSocket } from 'ws';

/**
 * Compara o canal UDP (`live/`) com o relay, mandando o que o boliche manda: 15
 * quadros por segundo, pelos dois caminhos ao mesmo tempo.
 *
 *   node relay/live-probe.mjs              # 30 segundos
 *   node relay/live-probe.mjs 300          # cinco minutos
 *   RELAY_URL=ws://127.0.0.1:8080/ws node relay/live-probe.mjs
 *
 * Os dois aparelhos moram neste processo, então o relógio é um só e o atraso é o
 * de ida, de quem joga para quem vê. O número que decide é o dos travamentos: no
 * relay, um pacote perdido segura todos os que vêm atrás dele.
 */

const WS = process.env.RELAY_URL ?? 'wss://relay.cascapp.com.br/ws';
const SECONDS = Number(process.argv[2] ?? 30);
const FRAME_MS = 1000 / 15;
/** Um buraco maior que isto é mais do que a folga de 0,2 s do boliche cobre. */
const STALL_MS = 200;
const CODE = `PROBE${Math.floor(Math.random() * 900 + 100)}`;

/** Onze corpos, sete números cada: em JSON, como hoje, e em binário, como vai ser. */
const POSES = Array.from({ length: 77 }, (_, i) => (i * 7919) % 20000 - 10000);
const UDP_FRAME = 170;

const HELLO = 1;
const WELCOME = 2;
const PING = 3;
const PONG = 4;
const DATA = 5;

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/** Abre o socket e devolve o bilhete, ou `null` num relay sem canal UDP. */
async function sit(hello) {
  const socket = new WebSocket(WS);
  await new Promise((resolve, reject) => {
    socket.once('open', resolve);
    socket.once('error', reject);
  });
  const ticket = new Promise((resolve, reject) => {
    let timer;
    socket.on('message', (raw) => {
      const message = JSON.parse(raw.toString());
      if (message.t === 'error') reject(new Error(message.detail));
      if (message.t === 'joined') timer = setTimeout(() => resolve(null), 2000);
      if (message.t === 'udp') {
        clearTimeout(timer);
        resolve(message);
      }
    });
  });
  socket.send(JSON.stringify(hello));
  return { socket, ticket: await ticket };
}

/** Entra no canal e mantém a sessão. `null` se o servidor não responder em 5 s. */
async function enter({ host, port, ticket }, onData) {
  const socket = dgram.createSocket('udp4');
  await new Promise((resolve, reject) => {
    socket.once('error', reject);
    socket.connect(port, host, resolve);
  });
  socket.on('error', () => {});
  let session = null;
  let proof = null;
  let ready = false;
  const ping = () => {
    const packet = Buffer.alloc(21);
    packet[0] = PING;
    session.copy(packet, 1);
    proof.copy(packet, 9);
    socket.send(packet);
  };
  socket.on('message', (packet) => {
    if (packet[0] === WELCOME) {
      session = Buffer.from(packet.subarray(1, 9));
      proof = Buffer.from(packet.subarray(9, 17));
      ping();
    } else if (packet[0] === PONG) {
      const fresh = Buffer.from(packet.subarray(1, 9));
      const moved = !fresh.equals(proof);
      proof = fresh;
      // Endereço novo: a prova dele volta na hora, sem esperar o próximo ping.
      if (moved) ping();
      else ready = true;
    } else if (packet[0] === DATA) {
      onData(packet.subarray(2));
    }
  });
  const hello = Buffer.concat([Buffer.from([HELLO]), Buffer.from(ticket, 'base64url')]);
  for (let attempt = 0; attempt < 20 && !ready; attempt += 1) {
    if (session === null) socket.send(hello);
    else ping();
    await wait(250);
  }
  if (!ready) {
    socket.close();
    return null;
  }
  const timer = setInterval(ping, 1000);
  return {
    send(body) {
      socket.send(Buffer.concat([Buffer.from([DATA]), session, body]));
    },
    close() {
      clearInterval(timer);
      socket.close();
    },
  };
}

/** O que chegou por um caminho: quando saiu e quando chegou cada quadro. */
class Path {
  constructor(name) {
    this.name = name;
    this.arrivals = new Map();
  }

  arrived(index) {
    if (!this.arrivals.has(index)) this.arrivals.set(index, performance.now());
  }

  report(departures) {
    const delays = [];
    const times = [];
    for (const [index, at] of this.arrivals) {
      delays.push(at - departures[index]);
      times.push(at);
    }
    if (delays.length === 0) {
      console.log(`${this.name.padEnd(6)} nada chegou`);
      return;
    }
    delays.sort((a, b) => a - b);
    times.sort((a, b) => a - b);
    const gaps = times.slice(1).map((at, i) => at - times[i]);
    const at = (share) => delays[Math.min(delays.length - 1, Math.floor(delays.length * share))].toFixed(1);
    const lost = (100 * (1 - this.arrivals.size / departures.length)).toFixed(2);
    console.log(
      `${this.name.padEnd(6)} mediana ${at(0.5)} ms | pior 1% ${at(0.99)} ms | perda ${lost}% | ` +
        `maior buraco ${Math.max(0, ...gaps).toFixed(0)} ms | buracos > ${STALL_MS} ms: ${gaps.filter((gap) => gap > STALL_MS).length}`
    );
  }
}

const relay = new Path('relay');
const udp = new Path('UDP');

const host = await sit({ t: 'host', room: CODE, game: 'bowling', seats: 2 });
const guest = await sit({ t: 'join', room: CODE, key: '' });
guest.socket.on('message', (raw) => {
  const message = JSON.parse(raw.toString());
  if (message.t === 'msg') relay.arrived(message.d.k);
});

let from = null;
let to = null;
if (host.ticket === null) {
  console.log('este relay não entrega bilhete do canal UDP; medindo só o relay');
} else {
  from = await enter(host.ticket, () => {});
  to = await enter(guest.ticket, (body) => udp.arrived(body.readUInt32BE(0)));
  if (from === null || to === null) {
    console.log(`sem resposta de ${host.ticket.host}:${host.ticket.port} por UDP; medindo só o relay`);
  }
}
const both = from !== null && to !== null;

const departures = [];
const started = performance.now();
const total = Math.round(SECONDS * 15);
for (let index = 0; index < total; index += 1) {
  departures.push(performance.now());
  host.socket.send(JSON.stringify({ t: 'msg', d: { t: 'frame', n: 0, k: index, x: POSES } }));
  if (both) {
    const body = Buffer.alloc(UDP_FRAME);
    body.writeUInt32BE(index, 0);
    from.send(body);
  }
  await wait(Math.max(0, started + (index + 1) * FRAME_MS - performance.now()));
}
await wait(2000);

console.log(`${total} quadros em ${SECONDS} s`);
relay.report(departures);
if (both) udp.report(departures);

from?.close();
to?.close();
host.socket.close();
guest.socket.close();
process.exit(both || host.ticket === null ? 0 : 1);
