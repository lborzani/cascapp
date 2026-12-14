import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, describe, it } from 'node:test';

import { createRelay, type Relay } from './server.js';
import { Client } from './testing.js';
import { AUDIENCE_SEAT, signTicket } from './ticket.js';

/**
 * O bilhete do canal UDP. Quem o lê é o servidor em Go (`live/`), e os exemplos
 * em `live/testdata/tickets.json` são os mesmos nos dois testes: é o que impede
 * os dois lados de divergirem em silêncio.
 */

interface Example {
  name: string;
  room: string;
  seat: number;
  epoch: number;
  expires: number;
  ticket: string;
}

const SECRET = 'segredo-so-de-teste-com-mais-de-32-caracteres';

function read(ticket: string): { room: string; seat: number; epoch: number; expires: number } {
  const raw = Buffer.from(ticket, 'base64url');
  return {
    room: raw.subarray(1, 9).toString('hex'),
    seat: raw.readUInt8(9),
    epoch: raw.readUInt32BE(10),
    expires: raw.readUInt32BE(14),
  };
}

describe('bilhete do canal UDP', () => {
  it('assina igual aos exemplos que o servidor em Go confere', () => {
    const file = new URL('../../live/testdata/tickets.json', import.meta.url);
    const { secret, tickets } = JSON.parse(readFileSync(file, 'utf8')) as { secret: string; tickets: Example[] };
    assert.ok(tickets.length > 0);
    for (const { name, room, ticket, ...rest } of tickets) {
      assert.equal(signTicket({ room: Buffer.from(room, 'hex'), ...rest }, secret), ticket, name);
    }
  });

  let relay: Relay;
  let url: string;

  before(async () => {
    relay = createRelay({ roomMaxMs: 60_000, udp: { host: 'live.exemplo', port: 443, secret: SECRET } });
    url = `ws://127.0.0.1:${await relay.listen(0, '127.0.0.1')}/ws`;
  });

  after(async () => {
    await relay.close();
  });

  it('cada um da sala recebe o seu, e a troca de assento entrega outros', async () => {
    const host = await Client.open(url);
    host.send({ t: 'host', room: 'UDPTST', game: 'chess' });
    const sent = await host.nextOf('udp');
    assert.equal(sent.host, 'live.exemplo');
    assert.equal(sent.port, 443);
    const first = read(sent.ticket);
    assert.equal(first.seat, 0);
    const left = first.expires - Date.now() / 1000;
    assert.ok(left > 50 && left <= 61, `vale até a sala vencer (${left} s)`);

    const guest = await Client.open(url);
    guest.send({ t: 'join', room: 'UDPTST' });
    const second = read((await guest.nextOf('udp')).ticket);
    const viewer = await Client.open(url);
    viewer.send({ t: 'watch', room: 'UDPTST' });
    const third = read((await viewer.nextOf('udp')).ticket);
    assert.deepEqual([second.seat, third.seat], [1, AUDIENCE_SEAT]);
    assert.deepEqual([second.room, third.room], [first.room, first.room]);

    viewer.send({ t: 'queue', on: true, name: 'Caio' });
    await guest.nextOf('queue');
    guest.send({ t: 'yield' });
    const seated = read((await viewer.nextOf('udp')).ticket);
    const watching = read((await guest.nextOf('udp')).ticket);
    assert.deepEqual([seated.seat, watching.seat], [1, AUDIENCE_SEAT]);
    const epochs = [first, second, third, seated, watching].map(({ epoch }) => epoch);
    assert.deepEqual(epochs, [1, 2, 3, 4, 5], 'a ocupação só cresce');

    for (const client of [host, guest, viewer]) client.close();
  });

  it('sem servidor configurado, ninguém recebe bilhete', async () => {
    const plain = createRelay();
    const client = await Client.open(`ws://127.0.0.1:${await plain.listen(0, '127.0.0.1')}/ws`);
    client.send({ t: 'host', room: 'NOUDP1', game: 'chess' });
    await client.nextOf('joined');
    await client.quiet();
    client.close();
    await plain.close();
  });
});
