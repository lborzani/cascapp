import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { WebSocket } from 'ws';

import { MAX_WATCHERS, type ServerMessage } from './protocol.js';
import { createRelay, type Relay } from './server.js';

/**
 * Ponta a ponta com sockets de verdade em porta efêmera. O que interessa aqui
 * não é o repasse (trivial), é o que acontece quando um lado cai: esse é o
 * caminho que a rede móvel exercita o tempo todo e que nenhum teste unitário
 * do registro cobre sozinho.
 */

let relay: Relay;
let url: string;

before(async () => {
  relay = createRelay({ helloTimeoutMs: 500, roomGraceMs: 60_000 });
  const port = await relay.listen(0, '127.0.0.1');
  url = `ws://127.0.0.1:${port}/ws`;
});

after(async () => {
  await relay.close();
});

/** Socket com uma fila de mensagens, para o teste poder esperar por cada uma. */
class Client {
  private readonly inbox: ServerMessage[] = [];
  private waiting: ((message: ServerMessage) => void) | null = null;

  private constructor(private readonly socket: WebSocket) {
    socket.on('message', (raw) => {
      const message = JSON.parse(raw.toString()) as ServerMessage;
      if (this.waiting !== null) {
        const resolve = this.waiting;
        this.waiting = null;
        resolve(message);
      } else {
        this.inbox.push(message);
      }
    });
  }

  static open(target: string): Promise<Client> {
    return new Promise((resolve, reject) => {
      const socket = new WebSocket(target);
      socket.once('open', () => resolve(new Client(socket)));
      socket.once('error', reject);
    });
  }

  send(payload: unknown): void {
    this.socket.send(JSON.stringify(payload));
  }

  next(timeoutMs = 2_000): Promise<ServerMessage> {
    const queued = this.inbox.shift();
    if (queued !== undefined) return Promise.resolve(queued);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('nenhuma mensagem chegou')), timeoutMs);
      this.waiting = (message) => {
        clearTimeout(timer);
        resolve(message);
      };
    });
  }

  /** O `joined`, com a chave do assento — que é o que a reconexão precisa. */
  async joined(): Promise<{ seat: number; seats: number; present: number[]; key: string }> {
    const message = await this.next();
    assert.equal(message.t, 'joined');
    if (message.t !== 'joined') throw new Error('inalcançável');
    return { seat: message.seat, seats: message.seats, present: message.present, key: message.key };
  }

  closed(): Promise<void> {
    if (this.socket.readyState === WebSocket.CLOSED) return Promise.resolve();
    return new Promise((resolve) => this.socket.once('close', () => resolve()));
  }

  /** Corta sem handshake de fechamento — é o que a rede faz de verdade. */
  kill(): void {
    this.socket.terminate();
  }

  close(): void {
    this.socket.close();
  }
}

async function pair(code: string): Promise<{ host: Client; guest: Client }> {
  const host = await Client.open(url);
  host.send({ t: 'host', room: code, game: 'chess' });
  const opened = await host.joined();
  assert.equal(opened.seat, 0);
  assert.equal(opened.seats, 2);
  assert.deepEqual(opened.present, [0]);

  const guest = await Client.open(url);
  guest.send({ t: 'join', room: code });
  const seated = await guest.joined();
  assert.equal(seated.seat, 1);
  assert.deepEqual(seated.present, [0, 1]);
  assert.deepEqual(await host.next(), { t: 'peer', seat: 1 });

  return { host, guest };
}

/**
 * Sala de quatro, cheia. Devolve os clientes e as chaves na ordem dos assentos
 * — a chave é o que a reconexão precisa apresentar para voltar ao seu lugar.
 */
async function table(code: string): Promise<{ players: Client[]; keys: string[] }> {
  const first = await Client.open(url);
  first.send({ t: 'host', room: code, game: 'ludo', seats: 4 });
  const opened = await first.joined();
  assert.equal(opened.seats, 4);

  const players = [first];
  const keys = [opened.key];
  for (const seat of [1, 2, 3]) {
    const client = await Client.open(url);
    client.send({ t: 'join', room: code });
    const seated = await client.joined();
    assert.equal(seated.seat, seat);
    // Cada um dos que já estavam vê o novo chegar, e sabe em que lugar.
    for (const earlier of players) {
      assert.deepEqual(await earlier.next(), { t: 'peer', seat });
    }
    players.push(client);
    keys.push(seated.key);
  }
  return { players, keys };
}

describe('relay', () => {
  it('repassa mensagens de jogo nos dois sentidos sem abrir o conteúdo', async () => {
    const { host, guest } = await pair('AAA111');

    host.send({ t: 'msg', d: { t: 'move', p: [12, 28], pr: 0, n: 0 } });
    assert.deepEqual(await guest.next(), {
      t: 'msg',
      d: { t: 'move', p: [12, 28], pr: 0, n: 0 },
      from: 0,
    });

    guest.send({ t: 'msg', d: { t: 'move', p: [52, 36], pr: 0, n: 1 } });
    assert.deepEqual(await host.next(), {
      t: 'msg',
      d: { t: 'move', p: [52, 36], pr: 0, n: 1 },
      from: 1,
    });

    host.close();
    guest.close();
  });

  // Uma Metrópole longa passa de 32 KB, e a volta de uma queda leva o histórico
  // inteiro numa mensagem só.
  it('leva o histórico de uma partida longa, e derruba o que passa do teto', async () => {
    const { host, guest } = await pair('LONGA1');
    const sync = { t: 'sync', m: Array.from({ length: 6000 }, () => ({ p: [1, 6, 6], pr: 0 })) };
    guest.send({ t: 'msg', d: sync });
    assert.deepEqual(await host.next(), { t: 'msg', d: sync, from: 1 });

    guest.send({ t: 'msg', d: 'x'.repeat(128 * 1024) });
    await guest.closed();
    host.close();
  });

  // A razão de o relay ter mudado: quatro jogadores numa sala só, e cada lance
  // chegando aos outros três assinado por quem o jogou.
  it('leva o lance de um aos outros três, dizendo de quem veio', async () => {
    const { players } = await table('LUDO11');

    players[2]!.send({ t: 'msg', d: { t: 'move', p: [3, 1] } });
    for (const seat of [0, 1, 3]) {
      assert.deepEqual(await players[seat]!.next(), {
        t: 'msg',
        d: { t: 'move', p: [3, 1] },
        from: 2,
      });
    }

    for (const player of players) player.close();
  });

  it('recusa o quinto jogador numa mesa de quatro', async () => {
    const { players } = await table('LUDO12');

    const intruder = await Client.open(url);
    intruder.send({ t: 'join', room: 'LUDO12' });
    const refusal = await intruder.next();
    assert.equal(refusal.t === 'error' && refusal.reason, 'room_full');
    await intruder.closed();

    for (const player of players) player.close();
  });

  it('recusa mesa com gente demais', async () => {
    const client = await Client.open(url);
    client.send({ t: 'host', room: 'BIG001', game: 'ludo', seats: 9 });
    const refusal = await client.next();
    assert.equal(refusal.t === 'error' && refusal.reason, 'bad_seats');
    await client.closed();
  });

  it('responde ao keepalive', async () => {
    const { host, guest } = await pair('AAA112');
    host.send({ t: 'ping' });
    assert.deepEqual(await host.next(), { t: 'pong' });
    host.close();
    guest.close();
  });

  it('avisa quem ficou, dizendo qual assento vagou', async () => {
    const { host, guest } = await pair('AAA113');
    guest.kill();
    assert.deepEqual(await host.next(), { t: 'peer_left', seat: 1 });
    host.close();
  });

  // O caso que justifica o relay: o celular troca de Wi-Fi para 4G no meio da
  // partida e volta para a mesma sala.
  it('deixa quem caiu voltar para o mesmo assento', async () => {
    const { host, guest } = await pair('AAA114');
    guest.kill();
    assert.deepEqual(await host.next(), { t: 'peer_left', seat: 1 });

    const back = await Client.open(url);
    back.send({ t: 'join', room: 'AAA114' });
    const seated = await back.joined();
    assert.equal(seated.seat, 1);
    assert.deepEqual(await host.next(), { t: 'peer', seat: 1 });

    back.send({ t: 'msg', d: { t: 'sync', moves: [] } });
    assert.deepEqual(await host.next(), { t: 'msg', d: { t: 'sync', moves: [] }, from: 1 });

    host.close();
    back.close();
  });

  // Numa mesa de quatro, dois buracos abertos ao mesmo tempo tornam "o assento
  // livre" uma resposta errada: sem a chave, quem volta senta no lugar do outro
  // e passa a jogar com os peões dele.
  it('a chave devolve o assento certo quando há mais de um buraco', async () => {
    const { players, keys } = await table('LUDO13');

    // Derrubados os assentos 1 e 2, o primeiro livre passa a ser o 1 — e quem
    // volta primeiro é o do 2.
    players[1]!.kill();
    players[2]!.kill();
    for (const watching of [0, 3]) {
      const vacated = [await players[watching]!.next(), await players[watching]!.next()]
        .map((message) => (message.t === 'peer_left' ? message.seat : -1))
        .sort();
      assert.deepEqual(vacated, [1, 2], 'quem ficou soube dos dois buracos');
    }

    const back = await Client.open(url);
    back.send({ t: 'join', room: 'LUDO13', key: keys[2] });
    const seated = await back.joined();
    assert.equal(seated.seat, 2, 'a chave manda, não a ordem dos buracos');

    back.close();
    players[0]!.close();
    players[3]!.close();
  });

  it('recusa código que ninguém abriu', async () => {
    const client = await Client.open(url);
    client.send({ t: 'join', room: 'ZZZ999' });
    const refusal = await client.next();
    assert.equal(refusal.t === 'error' && refusal.reason, 'room_not_found');
    await client.closed();
  });

  it('recusa código malformado', async () => {
    const client = await Client.open(url);
    client.send({ t: 'host', room: 'a!', game: 'chess' });
    const refusal = await client.next();
    assert.equal(refusal.t === 'error' && refusal.reason, 'bad_code');
    await client.closed();
  });

  it('derruba quem conecta e não diz a que veio', async () => {
    const client = await Client.open(url);
    const refusal = await client.next();
    assert.equal(refusal.t === 'error' && refusal.reason, 'hello_timeout');
    await client.closed();
  });

  // O health check identifica o processo que respondeu, e é assim que se
  // descobre que existe mais de um: com uma sala aberta, duas chamadas que
  // devolvem `machine` diferentes explicam por que os jogadores não se acham.
  // Sem esse campo, o sintoma é só "código não encontrado".
  it('publica na lista só quem pediu, com lotação, e some quando enche', async () => {
    const address = relay.httpServer.address();
    assert.ok(typeof address === 'object' && address !== null);
    const listing = async () =>
      (await (await fetch(`http://127.0.0.1:${address.port}/rooms`)).json()) as {
        rooms: {
          code: string;
          game: string;
          host: string;
          tc: number;
          seats: number;
          taken: number;
        }[];
      };

    const quiet = await Client.open(url);
    quiet.send({ t: 'host', room: 'QUIET1', game: 'chess' });
    await quiet.next();

    // O apelido chega sujo de propósito: quebra de linha no meio e comprido
    // demais. Ele vai ser desenhado na tela de estranhos, e o cliente que o
    // manda é o menos confiável dos dois lados.
    const open = await Client.open(url);
    open.send({
      t: 'host',
      room: 'OPEN01',
      game: 'checkers',
      listed: true,
      tc: 3,
      name: '  Lucas\nfalso o abridor de salas  ',
    });
    await open.next();

    const before = await listing();
    assert.deepEqual(
      before.rooms.map((room) => room.code),
      ['OPEN01'],
      'a sala sem `listed` fica fora'
    );
    assert.equal(before.rooms[0]?.game, 'checkers');
    assert.equal(before.rooms[0]?.tc, 3);
    assert.equal(before.rooms[0]?.seats, 2);
    assert.equal(before.rooms[0]?.taken, 1, 'a lista sabe dizer 1/2');
    assert.equal(
      before.rooms[0]?.host,
      'Lucasfalso o abrid',
      'o apelido chega limpo e cortado no limite do cartão'
    );

    // Assim que enche, a sala deixa de ser oferecida: anunciá-la só renderia um
    // `room_full` para quem tocasse nela.
    const guest = await Client.open(url);
    guest.send({ t: 'join', room: 'OPEN01' });
    await guest.next();
    assert.deepEqual((await listing()).rooms, []);

    quiet.close();
    open.close();
    guest.close();
  });

  it('libera as listas para a versão web, que as pede de outra origem', async () => {
    const address = relay.httpServer.address();
    assert.ok(typeof address === 'object' && address !== null);
    for (const path of ['/rooms', '/live']) {
      const response = await fetch(`http://127.0.0.1:${address.port}${path}`, {
        headers: { origin: 'https://jogar.exemplo' },
      });
      assert.equal(response.headers.get('access-control-allow-origin'), '*', path);
      await response.arrayBuffer();
    }
  });

  it('publica um health check que identifica o processo', async () => {
    const address = relay.httpServer.address();
    assert.ok(typeof address === 'object' && address !== null);
    const response = await fetch(`http://127.0.0.1:${address.port}/healthz`);
    assert.equal(response.status, 200);
    const body = (await response.json()) as {
      ok: boolean;
      rooms: number;
      machine: string;
    };
    assert.equal(body.ok, true);
    assert.equal(typeof body.rooms, 'number');
    assert.ok(body.machine.length > 0, 'a máquina que respondeu vem no corpo');
  });
  it('o espectador recebe a partida e não fala nada para ninguém', async () => {
    const { host, guest } = await pair('WATCH5');

    const viewer = await Client.open(url);
    viewer.send({ t: 'watch', room: 'WATCH5' });
    assert.deepEqual(await viewer.next(), {
      t: 'watching',
      game: 'chess',
      seats: 2,
      present: [0, 1],
      watchers: 1,
    });
    // Os jogadores ficam sabendo: ninguém é assistido sem saber.
    assert.deepEqual(await host.next(), { t: 'watchers', n: 1 });
    assert.deepEqual(await guest.next(), { t: 'watchers', n: 1 });

    const e4 = { t: 'msg', d: { t: 'move', p: [12, 28], n: 0 }, from: 0 };
    host.send({ t: 'msg', d: e4.d });
    assert.deepEqual(await guest.next(), e4);
    assert.deepEqual(await viewer.next(), e4);

    // O que o espectador manda morre no servidor: um `bye` forjado por ele não
    // pode encerrar a partida de ninguém.
    viewer.send({ t: 'msg', d: { t: 'bye' } });
    const e5 = { t: 'msg', d: { t: 'move', p: [52, 36], n: 1 }, from: 1 };
    guest.send({ t: 'msg', d: e5.d });
    assert.deepEqual(
      await host.next(),
      e5,
      'o próximo que o anfitrião ouve é o lance, e não o bye do espectador'
    );
    assert.deepEqual(await viewer.next(), e5);

    // A conversa é a exceção: ela sai, com o `from` da plateia, para os
    // jogadores e para os outros espectadores, e não volta para quem mandou.
    const other = await Client.open(url);
    other.send({ t: 'watch', room: 'WATCH5' });
    assert.equal((await other.next()).t, 'watching');
    assert.deepEqual(await host.next(), { t: 'watchers', n: 2 });
    assert.deepEqual(await guest.next(), { t: 'watchers', n: 2 });
    const cheer = { t: 'msg', d: { t: 'chat', e: 0, n: 'Caio' }, from: -1 };
    viewer.send({ t: 'msg', d: cheer.d });
    assert.deepEqual(await host.next(), cheer);
    assert.deepEqual(await guest.next(), cheer);
    assert.deepEqual(await other.next(), cheer);
    other.close();
    assert.deepEqual(await host.next(), { t: 'watchers', n: 1 });
    assert.deepEqual(await guest.next(), { t: 'watchers', n: 1 });

    // A saída de um jogador chega a quem assiste; a do espectador baixa o contador.
    guest.kill();
    assert.deepEqual(await host.next(), { t: 'peer_left', seat: 1 });
    assert.deepEqual(await viewer.next(), { t: 'peer_left', seat: 1 });
    viewer.close();
    assert.deepEqual(await host.next(), { t: 'watchers', n: 0 });

    host.close();
  });

  it('quem senta depois já sabe quantos assistem', async () => {
    const { host, guest } = await pair('WATCH6');
    const viewer = await Client.open(url);
    viewer.send({ t: 'watch', room: 'WATCH6' });
    await viewer.next();
    await host.next();
    await guest.next();

    guest.kill();
    await host.next();
    const back = await Client.open(url);
    back.send({ t: 'join', room: 'WATCH6' });
    const seated = await back.next();
    assert.equal(seated.t === 'joined' && seated.watchers, 1);
    assert.deepEqual(await viewer.next(), { t: 'peer_left', seat: 1 });
    assert.deepEqual(await viewer.next(), { t: 'peer', seat: 1 }, 'quem assiste vê o jogador voltar');

    for (const client of [host, back, viewer]) client.close();
  });

  it('recusa espectador de sala inexistente e o que passa do teto', async () => {
    const lost = await Client.open(url);
    lost.send({ t: 'watch', room: 'NOPE02' });
    const missing = await lost.next();
    assert.equal(missing.t === 'error' && missing.reason, 'room_not_found');
    await lost.closed();

    const { host, guest } = await pair('WATCH7');
    const viewers: Client[] = [];
    for (let index = 0; index < MAX_WATCHERS; index += 1) {
      const viewer = await Client.open(url);
      viewer.send({ t: 'watch', room: 'WATCH7' });
      assert.equal((await viewer.next()).t, 'watching');
      viewers.push(viewer);
    }
    const extra = await Client.open(url);
    extra.send({ t: 'watch', room: 'WATCH7' });
    const refusal = await extra.next();
    assert.equal(refusal.t === 'error' && refusal.reason, 'watch_full');
    await extra.closed();

    for (const client of [host, guest, ...viewers]) client.close();
  });

  it('lista ao vivo só a partida pública em andamento, com espectadores', async () => {
    const address = relay.httpServer.address();
    assert.ok(typeof address === 'object' && address !== null);
    const live = async () =>
      (await (await fetch(`http://127.0.0.1:${address.port}/live`)).json()) as {
        rooms: { code: string; game: string; seats: number; taken: number; watchers: number }[];
      };

    const open = await Client.open(url);
    open.send({ t: 'host', room: 'LIVE11', game: 'chess', listed: true });
    await open.next();
    assert.equal(
      (await live()).rooms.some((room) => room.code === 'LIVE11'),
      false,
      'esperando jogador ainda não é ao vivo'
    );

    const guest = await Client.open(url);
    guest.send({ t: 'join', room: 'LIVE11' });
    await guest.next();
    const viewer = await Client.open(url);
    viewer.send({ t: 'watch', room: 'LIVE11' });
    await viewer.next();

    assert.equal(
      (await live()).rooms.some((room) => room.code === 'LIVE11'),
      false,
      'mesa cheia que quem abriu ainda não começou também não'
    );
    open.send({ t: 'msg', d: { t: 'welcome' } });
    assert.equal((await viewer.next()).t, 'msg');

    const entry = (await live()).rooms.find((room) => room.code === 'LIVE11');
    assert.ok(entry, 'a mesa cheia e pública aparece');
    assert.equal(entry.game, 'chess');
    assert.equal(entry.taken, 2);
    assert.equal(entry.watchers, 1);

    const hidden = await pair('LIVE12');
    assert.equal(
      (await live()).rooms.some((room) => room.code === 'LIVE12'),
      false,
      'sala privada não aparece, nem cheia'
    );

    for (const client of [open, guest, viewer, hidden.host, hidden.guest]) client.close();
  });
});
