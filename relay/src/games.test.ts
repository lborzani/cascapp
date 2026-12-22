import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, it } from 'node:test';

import { createGameSwitch, parseOff } from './games.js';
import { createRelay, type Relay } from './server.js';
import { Client } from './testing.js';

describe('a lista de jogos desligados', () => {
  it('lê o recado, e o que não é a resposta da rota não vale', () => {
    assert.deepEqual([...(parseOff({ off: { pool: 'Volta já', uno: 3 } }) ?? [])], [['pool', 'Volta já'], ['uno', '']]);
    // Meio emoji faria o Godot recusar a resposta (ver `cut`).
    assert.equal(parseOff({ off: { pool: 'a'.repeat(139) + '🎲🎲' } })?.get('pool'), 'a'.repeat(139) + '🎲');
    for (const body of [null, {}, { off: null }, { off: ['pool'] }, 'x']) assert.equal(parseOff(body), null);
  });

  it('com o servidor fora do ar, vale a última resposta', async () => {
    const answers: (() => Promise<Response>)[] = [
      () => Promise.reject(new Error('fora')),
      () => Promise.resolve(Response.json({ off: { pool: '' } })),
      () => Promise.resolve(new Response('erro', { status: 500 })),
      () => Promise.resolve(Response.json({ message: 'não é a rota' })),
      () => Promise.reject(new Error('fora')),
      () => Promise.resolve(Response.json({ off: {} })),
    ];
    const fetchImpl = (() => answers.shift()!()) as unknown as typeof fetch;
    const games = createGameSwitch('http://pb', { fetchImpl });
    await new Promise((resolve) => setImmediate(resolve));
    assert.equal(games.notice('pool'), null, 'nunca leu: no ar');
    await games.refresh();
    for (let i = 0; i < 4; i++) {
      assert.equal(games.notice('pool'), '');
      if (i < 3) await games.refresh();
    }
    await games.refresh();
    assert.equal(games.notice('pool'), null, 'religou');
    games.stop();
  });
});

describe('jogo desligado no relay', () => {
  let relay: Relay;
  let base: string;
  const off = new Map<string, string>();

  before(async () => {
    relay = createRelay({ sweepIntervalMs: 40, gameNotice: (game) => off.get(game) ?? null });
    base = `127.0.0.1:${await relay.listen(0, '127.0.0.1')}`;
  });
  after(() => relay.close());
  beforeEach(() => off.clear());

  const open = () => Client.open(`ws://${base}/ws`);
  const host = async (room: string, extra = {}) => {
    const client = await open();
    client.send({ t: 'host', room, game: 'pool', listed: true, ...extra });
    return { client, key: (await client.nextOf('joined')).key };
  };

  it('recusa sala nova com o recado do painel, ou o padrão', async () => {
    off.set('pool', 'Volta hoje à noite.');
    const client = await open();
    client.send({ t: 'host', room: 'AAAA22', game: 'pool' });
    assert.deepEqual(await client.next(), { t: 'error', reason: 'game_off', detail: 'Volta hoje à noite.' });
    off.set('pool', '');
    const other = await open();
    other.send({ t: 'host', room: 'AAAA22', game: 'pool' });
    assert.match((await other.nextOf('error')).detail, /manutenção/);
    const chess = await open();
    chess.send({ t: 'host', room: 'AAAA23', game: 'chess' });
    await chess.nextOf('joined');
    chess.close();
  });

  it('sala que ainda esperava é desfeita', async () => {
    const { client } = await host('BBBB22');
    off.set('pool', '');
    assert.equal((await client.nextOf('error')).reason, 'game_off');
  });

  it('quem chega numa sala que esperava é recusado, e ela sai da lista', async () => {
    const slow = createRelay({ sweepIntervalMs: 60_000, gameNotice: (game) => off.get(game) ?? null });
    const port = await slow.listen(0, '127.0.0.1');
    const waiting = await Client.open(`ws://127.0.0.1:${port}/ws`);
    waiting.send({ t: 'host', room: 'BBBB23', game: 'pool', listed: true });
    await waiting.nextOf('joined');
    const listed = async () => ((await (await fetch(`http://127.0.0.1:${port}/rooms`)).json()) as { rooms: unknown[] }).rooms.length;
    assert.equal(await listed(), 1);
    off.set('pool', '');
    assert.equal(await listed(), 0);
    const guest = await Client.open(`ws://127.0.0.1:${port}/ws`);
    guest.send({ t: 'join', room: 'BBBB23' });
    assert.equal((await guest.nextOf('error')).reason, 'game_off');
    await slow.close();
  });

  it('partida em andamento continua, e quem cai volta', async () => {
    const { client, key } = await host('CCCC22');
    const guest = await open();
    guest.send({ t: 'join', room: 'CCCC22' });
    const seat = await guest.nextOf('joined');
    await client.nextOf('peer');
    client.send({ t: 'msg', d: { t: 'welcome' } });
    await guest.nextOf('msg');
    off.set('pool', '');
    await client.quiet(150);
    guest.close();
    await client.nextOf('peer_left');
    const back = await open();
    back.send({ t: 'join', room: 'CCCC22', key: seat.key });
    await back.nextOf('joined');
    client.close();
    await back.nextOf('peer_left');
    const hostBack = await open();
    hostBack.send({ t: 'host', room: 'CCCC22', game: 'pool', key });
    await hostBack.nextOf('joined');
    hostBack.send({ t: 'msg', d: { t: 'move' } });
    await back.nextOf('msg');
  });

  it('mesa cheia que ainda não começou é desfeita', async () => {
    const { client } = await host('EEEE22');
    const guest = await open();
    guest.send({ t: 'join', room: 'EEEE22' });
    await client.nextOf('peer');
    off.set('pool', '');
    assert.equal((await client.nextOf('error')).reason, 'game_off');
  });

  it('partida retomada depois de o relay reiniciar conta como começada', async () => {
    const { client } = await host('FFFF22');
    const guest = await open();
    guest.send({ t: 'join', room: 'FFFF22' });
    await client.nextOf('peer');
    guest.send({ t: 'msg', d: { t: 'resume' } });
    await client.nextOf('msg');
    off.set('pool', '');
    await client.quiet(150);
  });

  it('mesa que começou com bots nas cadeiras vazias também continua', async () => {
    const { client } = await host('DDDD22', { seats: 4 });
    const guest = await open();
    guest.send({ t: 'join', room: 'DDDD22' });
    await client.nextOf('peer');
    client.send({ t: 'msg', d: { t: 'welcome', bots: [2, 3] } });
    await guest.nextOf('msg');
    off.set('pool', '');
    await client.quiet(150);
  });
});
