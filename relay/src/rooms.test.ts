import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { isValidRoomCode, isValidSeatCount, parseClientMessage } from './protocol.js';
import { MAX_WATCHERS } from './protocol.js';
import { occupied, OPEN, presentSeats, RoomRegistry, watchersOf } from './rooms.js';

/** Socket de mentira: o registro só pergunta se ele está aberto. */
class FakeSocket {
  constructor(public readyState: number = OPEN) {}

  kill(): void {
    this.readyState = 3; // CLOSED
  }
}

/** Chaves previsíveis, para o teste poder falar sobre uma delas. */
function registry(now: () => number = Date.now, roomLimit = 1_000): RoomRegistry<FakeSocket> {
  let issued = 0;
  return new RoomRegistry<FakeSocket>(
    90_000,
    4 * 60 * 60 * 1000,
    roomLimit,
    now,
    () => `k${issued++}`
  );
}

describe('RoomRegistry', () => {
  it('recusa salas novas depois do teto, e ainda assim deixa voltar às antigas', () => {
    const rooms = registry(Date.now, 2);
    const first = new FakeSocket();
    const second = new FakeSocket();

    assert.equal(rooms.openRoom('AAA111', 'chess', first).ok, true);
    assert.equal(rooms.openRoom('BBB222', 'chess', second).ok, true);

    const overflow = rooms.openRoom('CCC333', 'chess', new FakeSocket());
    assert.equal(overflow.ok, false);
    assert.equal(!overflow.ok && overflow.reason, 'too_many_rooms');

    // Abrir sala é o que o teto barra; **voltar** para uma sala que já existe não
    // cria nada, e barrar isso mataria a reconexão de quem já estava jogando.
    first.kill();
    assert.equal(rooms.openRoom('AAA111', 'chess', new FakeSocket()).ok, true);
  });

  it('junta dois jogadores na mesma sala', () => {
    const rooms = registry();
    const host = new FakeSocket();
    const guest = new FakeSocket();

    const opened = rooms.openRoom('ABC123', 'chess', host);
    assert.equal(opened.ok, true);
    assert.equal(opened.ok && opened.seat, 0, 'quem abre senta no assento 0');

    const joined = rooms.joinRoom('ABC123', guest);
    assert.equal(joined.ok, true);
    assert.equal(joined.ok && joined.seat, 1);
    assert.equal(joined.ok && joined.room.seats[0], host);
    assert.equal(joined.ok && joined.room.seats[1], guest);
  });

  // O que o Ludo precisa: a sala nasce com quatro lugares e enche em ordem.
  it('abre sala de quatro e senta cada um no seu lugar', () => {
    const rooms = registry();
    rooms.openRoom('LUDO01', 'ludo', new FakeSocket(), false, 0, 4);
    for (const expected of [1, 2, 3]) {
      const seated = rooms.joinRoom('LUDO01', new FakeSocket());
      assert.equal(seated.ok && seated.seat, expected);
    }

    const room = rooms.get('LUDO01');
    assert.ok(room);
    assert.equal(room.capacity, 4);
    assert.deepEqual(presentSeats(room), [0, 1, 2, 3]);

    const extra = rooms.joinRoom('LUDO01', new FakeSocket());
    assert.equal(extra.ok === false && extra.reason, 'room_full');
  });

  it('recusa capacidade fora da faixa', () => {
    const rooms = registry();
    const tooMany = rooms.openRoom('BIG001', 'ludo', new FakeSocket(), false, 0, 9);
    assert.equal(tooMany.ok === false && tooMany.reason, 'bad_seats');

    const alone = rooms.openRoom('ONE001', 'chess', new FakeSocket(), false, 0, 1);
    assert.equal(alone.ok === false && alone.reason, 'bad_seats', 'sozinho não é partida');
    assert.equal(rooms.size, 0, 'e a sala recusada não fica no registro');
  });

  it('recusa um segundo anfitrião enquanto o primeiro está vivo', () => {
    const rooms = registry();
    rooms.openRoom('ABC123', 'chess', new FakeSocket());

    const clash = rooms.openRoom('ABC123', 'chess', new FakeSocket());
    assert.equal(clash.ok, false);
    assert.equal(clash.ok === false && clash.reason, 'room_taken');
  });

  // A troca de Wi-Fi para 4G deixa o socket antigo de quem abriu "aberto" no
  // servidor até o ping matá-lo. Com a chave, a volta derruba o zumbi, como no
  // `join`; sem ela, era `room_taken` e a sala morria com o convidado dentro.
  it('devolve o assento 0 a quem abriu e volta com a chave, mesmo com o zumbi aberto', () => {
    const rooms = registry();
    const zombie = new FakeSocket();
    const opened = rooms.openRoom('ABC123', 'chess', zombie);
    const key = opened.ok ? opened.key : '';

    const back = new FakeSocket();
    const again = rooms.openRoom('ABC123', 'chess', back, false, 0, 2, '', key);
    assert.equal(again.ok && again.seat, 0);
    assert.equal(again.ok && again.evicted, zombie, 'o zumbi sai para o servidor derrubar');
    assert.equal(rooms.get('ABC123')?.seats[0], back);

    const stranger = rooms.openRoom('ABC123', 'chess', new FakeSocket(), false, 0, 2, '', 'errada');
    assert.equal(stranger.ok === false && stranger.reason, 'room_taken', 'chave errada não toma a sala');
  });

  // Quem abriu caiu e está voltando: o assento 0 é dele. Sentado ali, o convidado
  // ficava sozinho na sala e a volta de quem abriu dava `room_taken`.
  it('quem entra sem chave não pega o assento 0 de quem abriu', () => {
    const rooms = registry();
    const host = new FakeSocket();
    const opened = rooms.openRoom('ABC123', 'chess', host);
    const key = opened.ok ? opened.key : '';
    host.kill();

    const guest = rooms.joinRoom('ABC123', new FakeSocket());
    assert.equal(guest.ok && guest.seat, 1);
    const back = rooms.openRoom('ABC123', 'chess', new FakeSocket(), false, 0, 2, '', key);
    assert.equal(back.ok, true, 'e quem abriu volta');
  });

  // O código da sala não é segredo de quem abriu: o convidado o tem, e a lista de
  // partidas ao vivo o mostra. Só a chave prova quem é o dono da cadeira.
  it('com quem abriu fora do ar, o código sozinho não entrega a cadeira dele', () => {
    const rooms = registry();
    const host = new FakeSocket();
    const opened = rooms.openRoom('ABC123', 'chess', host);
    const key = opened.ok ? opened.key : '';
    rooms.joinRoom('ABC123', new FakeSocket());
    host.kill();

    for (const wrong of ['', 'errada']) {
      const thief = rooms.openRoom('ABC123', 'chess', new FakeSocket(), false, 0, 2, '', wrong);
      assert.equal(thief.ok === false && thief.reason, 'room_taken');
    }
    const back = rooms.openRoom('ABC123', 'chess', new FakeSocket(), false, 0, 2, '', key);
    assert.equal(back.ok && back.seat, 0);
  });

  // A rede caiu entre o `host` e o `joined`: a sala existe e a chave nunca chegou.
  // Sem partida nem convidado não há cadeira de ninguém para tomar.
  it('quem abriu e não recebeu a chave volta enquanto a sala está vazia', () => {
    const rooms = registry();
    const host = new FakeSocket();
    const opened = rooms.openRoom('ABC123', 'chess', host);
    host.kill();

    const back = rooms.openRoom('ABC123', 'chess', new FakeSocket());
    assert.equal(back.ok, true);
    assert.notEqual(back.ok && back.key, opened.ok && opened.key, 'dono novo, chave nova');
  });

  it('o assento 0 ainda serve quando é o único livre', () => {
    const rooms = registry();
    const host = new FakeSocket();
    rooms.openRoom('LUDO01', 'ludo', host, false, 0, 4);
    for (let i = 0; i < 3; i++) rooms.joinRoom('LUDO01', new FakeSocket());
    host.kill();

    const late = rooms.joinRoom('LUDO01', new FakeSocket());
    assert.equal(late.ok && late.seat, 0);
  });

  it('recusa um terceiro jogador numa sala de dois', () => {
    const rooms = registry();
    rooms.openRoom('ABC123', 'chess', new FakeSocket());
    rooms.joinRoom('ABC123', new FakeSocket());

    const extra = rooms.joinRoom('ABC123', new FakeSocket());
    assert.equal(extra.ok, false);
    assert.equal(extra.ok === false && extra.reason, 'room_full');
  });

  it('não conhece sala que ninguém abriu', () => {
    const rooms = registry();
    const missing = rooms.joinRoom('ZZZ999', new FakeSocket());
    assert.equal(missing.ok, false);
    assert.equal(missing.ok === false && missing.reason, 'room_not_found');
  });

  // O caso que justifica o relay inteiro: o celular troca de Wi-Fi para 4G, o
  // socket morre, e o mesmo jogador volta com o mesmo código.
  it('devolve o assento a quem caiu e voltou', () => {
    const rooms = registry();
    const host = new FakeSocket();
    const guest = new FakeSocket();
    rooms.openRoom('ABC123', 'chess', host);
    rooms.joinRoom('ABC123', guest);

    guest.kill();
    const room = rooms.get('ABC123');
    assert.ok(room);
    rooms.release(room, 1, guest);

    const back = new FakeSocket();
    const rejoined = rooms.joinRoom('ABC123', back);
    assert.equal(rejoined.ok, true);
    assert.equal(rejoined.ok && rejoined.room.seats[1], back);
    assert.equal(rejoined.ok && rejoined.room.seats[0], host, 'o assento 0 não é perturbado');
  });

  // Com quatro lugares, "o assento livre" deixa de identificar alguém: dois
  // jogadores caídos deixam dois buracos, e sem a chave o primeiro a voltar
  // senta no lugar do outro — e joga com os peões dele.
  it('a chave leva de volta ao mesmo assento, e não ao primeiro livre', () => {
    const rooms = registry();
    rooms.openRoom('LUDO02', 'ludo', new FakeSocket(), false, 0, 4);
    const second = rooms.joinRoom('LUDO02', new FakeSocket());
    const third = rooms.joinRoom('LUDO02', new FakeSocket());
    assert.ok(second.ok && third.ok);

    const room = rooms.get('LUDO02');
    assert.ok(room);
    const socketTwo = room.seats[1];
    const socketThree = room.seats[2];
    assert.ok(socketTwo && socketThree);
    socketTwo.kill();
    socketThree.kill();
    rooms.release(room, 1, socketTwo);
    rooms.release(room, 2, socketThree);

    // Quem volta é o do assento 2, e o primeiro assento livre é o 1.
    const back = new FakeSocket();
    const rejoined = rooms.joinRoom('LUDO02', back, third.key);
    assert.equal(rejoined.ok && rejoined.seat, 2, 'a chave manda, não a ordem');
    assert.equal(room.seats[1], null, 'o assento do outro continua esperando por ele');
  });

  it('chave desconhecida cai no primeiro assento livre', () => {
    const rooms = registry();
    rooms.openRoom('ABC124', 'chess', new FakeSocket());
    const seated = rooms.joinRoom('ABC124', new FakeSocket(), 'chave-de-outra-sala');
    assert.equal(seated.ok && seated.seat, 1);
  });

  // Sem troca de chave, a cadeira que muda de dono continua abrindo com a chave
  // do dono anterior: ele volta e derruba quem sentou, o derrubado reconecta com
  // a mesma chave e derruba de volta — dois aparelhos se expulsando a cada meio
  // segundo, e uma partida que não anda para nenhum dos dois.
  it('quem senta sem chave ganha chave nova, e a do dono anterior deixa de abrir o assento', () => {
    const rooms = registry();
    rooms.openRoom('TROCA1', 'uno', new FakeSocket(), false, 0, 4);
    const first = rooms.joinRoom('TROCA1', new FakeSocket());
    assert.ok(first.ok);
    const room = rooms.get('TROCA1');
    assert.ok(room);
    const gone = room.seats[1];
    assert.ok(gone);
    gone.kill();
    rooms.release(room, 1, gone);

    const stranger = new FakeSocket();
    const took = rooms.joinRoom('TROCA1', stranger);
    assert.equal(took.ok && took.seat, 1);
    assert.notEqual(took.ok && took.key, first.key, 'o novo dono não herda a chave');

    const returning = rooms.joinRoom('TROCA1', new FakeSocket(), first.key);
    assert.equal(returning.ok && returning.seat, 2, 'a chave antiga não abre mais o assento 1');
    assert.equal(room.seats[1], stranger, 'e quem sentou nele não é derrubado');
  });

  it('quem volta com a própria chave continua com ela', () => {
    const rooms = registry();
    rooms.openRoom('VOLTA1', 'uno', new FakeSocket(), false, 0, 4);
    const first = rooms.joinRoom('VOLTA1', new FakeSocket());
    assert.ok(first.ok);
    const room = rooms.get('VOLTA1');
    assert.ok(room);
    const gone = room.seats[1];
    assert.ok(gone);
    gone.kill();
    rooms.release(room, 1, gone);

    const back = rooms.joinRoom('VOLTA1', new FakeSocket(), first.key);
    assert.equal(back.ok && back.seat, 1);
    // A chave fica em disco no aparelho. Se ela mudasse a cada volta, a próxima
    // queda antes de a cópia em disco ser regravada perderia o assento.
    assert.equal(back.ok && back.key, first.key);
  });

  it('entrega o socket zumbi para o chamador derrubar', () => {
    const rooms = registry();
    const stale = new FakeSocket();
    rooms.openRoom('ABC123', 'chess', stale);
    stale.kill();

    const fresh = rooms.openRoom('ABC123', 'chess', new FakeSocket());
    assert.equal(fresh.ok, true);
    assert.equal(fresh.ok && fresh.evicted, stale);
  });

  // Um socket substituído por uma reconexão não pode anunciar a saída de quem
  // acabou de voltar: seria "jogador saiu" no meio da partida.
  it('ignora a liberação vinda de um socket já substituído', () => {
    const rooms = registry();
    const host = new FakeSocket();
    rooms.openRoom('ABC123', 'chess', host);
    const stale = new FakeSocket();
    rooms.joinRoom('ABC123', stale);
    stale.kill();
    const room = rooms.get('ABC123');
    assert.ok(room);
    rooms.release(room, 1, stale);

    const back = new FakeSocket();
    rooms.joinRoom('ABC123', back);
    rooms.release(room, 1, stale); // o close atrasado do zumbi

    assert.equal(room.seats[1], back);
    assert.equal(room.emptySince, null);
  });

  it('avisa os outros três quando um sai', () => {
    const rooms = registry();
    rooms.openRoom('LUDO03', 'ludo', new FakeSocket(), false, 0, 4);
    rooms.joinRoom('LUDO03', new FakeSocket());
    rooms.joinRoom('LUDO03', new FakeSocket());
    rooms.joinRoom('LUDO03', new FakeSocket());

    const room = rooms.get('LUDO03');
    assert.ok(room);
    const leaving = room.seats[2];
    assert.ok(leaving);
    const remaining = rooms.release(room, 2, leaving);
    assert.equal(remaining.length, 3, 'todo mundo que ficou precisa saber');
    assert.equal(occupied(room), 3);
  });

  it('só apaga a sala vazia depois da carência', () => {
    let clock = 1_000;
    const rooms = registry(() => clock);
    const host = new FakeSocket();
    rooms.openRoom('ABC123', 'chess', host);
    const room = rooms.get('ABC123');
    assert.ok(room);

    host.kill();
    rooms.release(room, 0, host);

    clock += 60_000;
    assert.equal(rooms.sweep().length, 0, 'ainda dentro da janela de reconexão');
    assert.equal(rooms.size, 1);

    clock += 60_000;
    assert.equal(rooms.sweep().length, 1);
    assert.equal(rooms.size, 0);
  });

  // A lista pública é opt-in, e o padrão é ficar de fora. Uma partida aberta
  // para um amigo não pode aparecer para estranhos por omissão.
  it('só lista quem pediu para ser listado', () => {
    const rooms = registry();
    rooms.openRoom('PRIV01', 'chess', new FakeSocket());
    rooms.openRoom('PUB001', 'chess', new FakeSocket(), true, 2);

    const listed = rooms.listPublic(10);
    assert.equal(listed.length, 1);
    assert.equal(listed[0]?.code, 'PUB001');
    assert.equal(listed[0]?.tc, 2, 'o ritmo viaja junto, para a lista mostrar');
  });

  it('esconde sala cheia e sala sem ninguém', () => {
    const rooms = registry();
    const lonely = new FakeSocket();
    rooms.openRoom('FULL01', 'chess', new FakeSocket(), true);
    rooms.joinRoom('FULL01', new FakeSocket());
    rooms.openRoom('DEAD01', 'chess', lonely, true);
    lonely.kill();

    assert.deepEqual(rooms.listPublic(10).map((room) => room.code), []);
  });

  // Quem caiu de uma partida de dois está voltando. Anunciada, a cadeira dele ia
  // para um estranho, e ele ouvia `room_full` da própria partida.
  it('a partida de dois que perdeu um não volta à lista nem recebe estranho', () => {
    const rooms = registry();
    rooms.openRoom('PUB002', 'chess', new FakeSocket(), true);
    const guest = new FakeSocket();
    const seated = rooms.joinRoom('PUB002', guest);
    const key = seated.ok ? seated.key : '';
    rooms.get('PUB002')!.started = true;
    guest.kill();

    assert.deepEqual(rooms.listPublic(10), []);
    const stranger = rooms.joinRoom('PUB002', new FakeSocket());
    assert.equal(stranger.ok === false && stranger.reason, 'room_full');
    const back = rooms.joinRoom('PUB002', new FakeSocket(), key);
    assert.equal(back.ok && back.seat, 1);
  });

  // Na mesa maior a cadeira vira máquina na hora, e quem chega a assume.
  it('a mesa de quatro começada continua na lista', () => {
    const rooms = registry();
    rooms.openRoom('LUDO05', 'ludo', new FakeSocket(), true, 0, 4);
    rooms.get('LUDO05')!.started = true;

    assert.equal(rooms.listPublic(10).length, 1);
    assert.equal(rooms.joinRoom('LUDO05', new FakeSocket()).ok, true);
  });

  // Uma sala de quatro com dois dentro continua valendo o anúncio: é o caso em
  // que a lista mais serve, porque a partida ainda precisa de gente.
  it('mantém na lista a sala de quatro que ainda tem lugar', () => {
    const rooms = registry();
    rooms.openRoom('LUDO04', 'ludo', new FakeSocket(), true, 0, 4);
    rooms.joinRoom('LUDO04', new FakeSocket());

    const listed = rooms.listPublic(10);
    assert.equal(listed.length, 1);
    assert.equal(listed[0]?.capacity, 4);
    assert.equal(occupied(listed[0]!), 2, 'a lista sabe dizer 2/4');
  });

  it('lista a mais nova primeiro e respeita o teto', () => {
    let clock = 1_000;
    const rooms = registry(() => clock);
    for (const code of ['AAA001', 'BBB002', 'CCC003']) {
      rooms.openRoom(code, 'chess', new FakeSocket(), true);
      clock += 1_000;
    }
    assert.deepEqual(
      rooms.listPublic(2).map((room) => room.code),
      ['CCC003', 'BBB002'],
      'quem acabou de abrir está olhando para a tela agora'
    );
  });

  it('apaga sala velha mesmo com gente dentro', () => {
    let clock = 1_000;
    const rooms = registry(() => clock);
    rooms.openRoom('ABC123', 'chess', new FakeSocket());

    clock += 5 * 60 * 60 * 1000;
    assert.equal(rooms.sweep().length, 1);
  });
});

describe('espectadores', () => {
  it('assiste a uma sala que existe, e não a uma que ninguém abriu', () => {
    const rooms = registry();
    rooms.openRoom('WATCH1', 'chess', new FakeSocket());
    const viewer = new FakeSocket();

    const watched = rooms.watchRoom('WATCH1', viewer);
    assert.equal(watched.ok, true);
    assert.deepEqual(watched.ok && watchersOf(watched.room), [viewer]);

    const nowhere = rooms.watchRoom('NOPE01', new FakeSocket());
    assert.equal(nowhere.ok === false && nowhere.reason, 'room_not_found');
  });

  // Espectador não é jogador: não ocupa assento, não muda a lotação e não
  // impede que a sala abandonada pelos jogadores expire.
  it('não ocupa assento nem segura a sala viva', () => {
    let clock = 1_000;
    const rooms = registry(() => clock);
    const opened = rooms.openRoom('WATCH2', 'chess', new FakeSocket());
    assert.ok(opened.ok);
    rooms.watchRoom('WATCH2', new FakeSocket());

    assert.equal(occupied(opened.room), 1);
    assert.equal(rooms.joinRoom('WATCH2', new FakeSocket()).ok, true, 'o assento livre continua livre');

    const room = opened.room;
    for (const [seat, socket] of room.seats.entries()) {
      if (socket !== null) rooms.release(room, seat, socket);
    }
    clock += 91_000;
    assert.equal(rooms.sweep().length, 1, 'a sala vazia de jogadores expira mesmo com espectador');
  });

  it('para no teto, contando só quem ainda está conectado', () => {
    const rooms = registry();
    rooms.openRoom('WATCH3', 'chess', new FakeSocket());
    const viewers = Array.from({ length: MAX_WATCHERS }, () => new FakeSocket());
    for (const viewer of viewers) assert.equal(rooms.watchRoom('WATCH3', viewer).ok, true);

    const extra = rooms.watchRoom('WATCH3', new FakeSocket());
    assert.equal(extra.ok === false && extra.reason, 'watch_full');

    // Quem caiu sem fechar não pode guardar a vaga.
    viewers[0]!.kill();
    assert.equal(rooms.watchRoom('WATCH3', new FakeSocket()).ok, true);
  });

  it('sai da lista de quem assiste', () => {
    const rooms = registry();
    rooms.openRoom('WATCH4', 'chess', new FakeSocket());
    const viewer = new FakeSocket();
    const watched = rooms.watchRoom('WATCH4', viewer);
    assert.ok(watched.ok);
    rooms.unwatch(watched.room, viewer);
    assert.deepEqual(watchersOf(watched.room), []);
  });

  // A lista ao vivo é o avesso da pública: só salas listadas **cheias**. Uma
  // sala privada continua só de quem tem o código.
  it('lista ao vivo só partida pública começada e com a mesa cheia, mais nova primeiro', () => {
    let clock = 1_000;
    const rooms = registry(() => clock);
    rooms.openRoom('PRIV02', 'chess', new FakeSocket());
    rooms.joinRoom('PRIV02', new FakeSocket());
    clock += 1_000;
    rooms.openRoom('WAIT02', 'chess', new FakeSocket(), true);
    clock += 1_000;
    rooms.openRoom('LIVE01', 'chess', new FakeSocket(), true);
    rooms.joinRoom('LIVE01', new FakeSocket());
    clock += 1_000;
    rooms.openRoom('LIVE02', 'checkers', new FakeSocket(), true);
    rooms.joinRoom('LIVE02', new FakeSocket());

    assert.deepEqual(rooms.listLive(10), [], 'cheia, mas quem abriu ainda não começou');
    for (const code of ['PRIV02', 'LIVE01', 'LIVE02']) rooms.get(code)!.started = true;
    assert.deepEqual(rooms.listLive(10).map((room) => room.code), ['LIVE02', 'LIVE01']);
    assert.deepEqual(rooms.listLive(1).map((room) => room.code), ['LIVE02']);
    assert.deepEqual(
      rooms.listPublic(10).map((room) => room.code),
      ['WAIT02'],
      'a lista de quem espera jogador não muda'
    );
  });
});

describe('protocolo', () => {
  it('aceita só códigos plausíveis', () => {
    assert.equal(isValidRoomCode('ABC123'), true);
    assert.equal(isValidRoomCode('abc123'), false, 'o servidor normaliza antes de validar');
    assert.equal(isValidRoomCode('AB'), false);
    assert.equal(isValidRoomCode('ABC-123'), false);
    assert.equal(isValidRoomCode(''), false);
  });

  it('aceita só quantidades de jogador que são uma partida', () => {
    assert.equal(isValidSeatCount(2), true);
    assert.equal(isValidSeatCount(4), true);
    assert.equal(isValidSeatCount(1), false);
    assert.equal(isValidSeatCount(7), false);
    assert.equal(isValidSeatCount(2.5), false);
  });

  it('entende o pedido de assistir', () => {
    assert.deepEqual(parseClientMessage('{"t":"watch","room":"ABC123"}'), {
      t: 'watch',
      room: 'ABC123',
    });
    assert.equal(parseClientMessage('{"t":"watch"}'), null);
  });

  it('devolve null para qualquer coisa que não seja do protocolo', () => {
    assert.equal(parseClientMessage('não é json'), null);
    assert.equal(parseClientMessage('"texto solto"'), null);
    assert.equal(parseClientMessage('null'), null);
    assert.equal(parseClientMessage('{"t":"desconhecido"}'), null);
    assert.equal(parseClientMessage('{"t":"host"}'), null, 'host sem sala');
    assert.equal(parseClientMessage('{"t":"join","room":7}'), null, 'sala não-texto');
  });

  // Um cliente escrito antes do Ludo não manda `seats` nem `key`, e o que ele
  // queria dizer com isso é "dois jogadores, primeira entrada". Um escrito antes
  // do apelido não manda `name`, e a sala dele entra sem dono nomeado — que é
  // como todas as salas eram.
  it('trata cliente antigo como sala de dois', () => {
    assert.deepEqual(parseClientMessage('{"t":"host","room":"ABC123","game":"chess"}'), {
      t: 'host',
      room: 'ABC123',
      game: 'chess',
      listed: false,
      tc: 0,
      seats: 2,
      name: '',
      token: '',
      key: '',
    });
    assert.deepEqual(parseClientMessage('{"t":"join","room":"ABC123"}'), {
      t: 'join',
      room: 'ABC123',
      key: '',
      token: '',
    });
  });

  it('deixa o conteúdo do jogo passar sem abrir', () => {
    const parsed = parseClientMessage('{"t":"msg","d":{"t":"move","p":[12,28]}}');
    assert.deepEqual(parsed, { t: 'msg', d: { t: 'move', p: [12, 28] } });
  });
});

describe('fila de quem joga a próxima', () => {
  function watchedRoom() {
    const rooms = registry();
    const host = new FakeSocket();
    const guest = new FakeSocket();
    const opened = rooms.openRoom('NEXT01', 'chess', host);
    assert.ok(opened.ok);
    rooms.joinRoom('NEXT01', guest);
    const ana = new FakeSocket();
    const beto = new FakeSocket();
    rooms.watchRoom('NEXT01', ana);
    rooms.watchRoom('NEXT01', beto);
    return { rooms, room: opened.room, host, guest, ana, beto };
  }

  it('entra por ordem de chegada, uma vez só, e só quem assiste', () => {
    const { rooms, room, guest, ana, beto } = watchedRoom();
    assert.equal(rooms.enqueue(room, beto, 'Beto', ''), true);
    assert.equal(rooms.enqueue(room, ana, 'Ana', ''), true);
    assert.equal(rooms.enqueue(room, beto, 'Beto', ''), false, 'pedir de novo não fura a fila');
    assert.equal(rooms.enqueue(room, guest, 'Gil', ''), false, 'jogador não entra na fila');
    assert.deepEqual(room.queue.map((entry) => entry.name), ['Beto', 'Ana']);

    assert.equal(rooms.dequeue(room, beto), true);
    assert.equal(rooms.dequeue(room, beto), false);
    assert.equal(rooms.unwatch(room, ana), true, 'parar de assistir tira da fila');
    assert.deepEqual(room.queue, []);
  });

  it('troca o jogador pelo primeiro da fila sem liberar o assento', () => {
    const { rooms, room, guest, ana, beto } = watchedRoom();
    rooms.enqueue(room, ana, 'Ana', 'tok');
    rooms.enqueue(room, beto, 'Beto', '');
    const oldKey = room.keys[1];

    const swapped = rooms.yieldSeat(room, 1, guest);
    assert.ok(swapped !== null);
    assert.equal(swapped.next.socket, ana);
    assert.equal(swapped.next.token, 'tok');
    assert.equal(room.seats[1], ana);
    assert.notEqual(swapped.key, oldKey, 'dono novo, chave nova');
    assert.equal(room.keys[1], swapped.key);
    assert.equal(occupied(room), 2);
    assert.equal(room.watchers.has(guest), true, 'quem cedeu passa a assistir');
    assert.equal(room.watchers.has(ana), false);
    assert.deepEqual(room.queue.map((entry) => entry.name), ['Beto']);
    assert.equal(rooms.joinRoom('NEXT01', new FakeSocket(), oldKey).ok, false, 'a chave antiga não abre mais');
  });

  it('não troca sem fila, nem por quem não está no assento, e pula quem caiu', () => {
    const { rooms, room, host, guest, ana, beto } = watchedRoom();
    assert.equal(rooms.yieldSeat(room, 1, guest), null, 'fila vazia');

    rooms.enqueue(room, ana, 'Ana', '');
    rooms.enqueue(room, beto, 'Beto', '');
    assert.equal(rooms.yieldSeat(room, 1, host), null, 'só o próprio assento');
    assert.equal(rooms.yieldSeat(room, 0, ana), null, 'espectador não cede nada');

    ana.kill();
    const swapped = rooms.yieldSeat(room, 1, guest);
    assert.equal(swapped?.next.socket, beto, 'quem caiu sem fechar perde a vez');
    assert.deepEqual(room.queue, []);
  });
});

describe('parseClientMessage da fila', () => {
  it('limpa o apelido e entende sair da fila', () => {
    assert.deepEqual(parseClientMessage('{"t":"queue","name":"  Ana\\n","token":"x"}'), {
      t: 'queue',
      on: true,
      name: 'Ana',
      token: 'x',
    });
    assert.deepEqual(parseClientMessage('{"t":"queue","on":false}'), {
      t: 'queue',
      on: false,
      name: '',
      token: '',
    });
    assert.deepEqual(parseClientMessage('{"t":"yield","seat":0}'), { t: 'yield' });
  });
});

describe('trava depois da troca', () => {
  it('no empate, o segundo a ceder não troca o outro assento', () => {
    let clock = 10_000;
    const rooms = registry(() => clock);
    const host = new FakeSocket();
    const guest = new FakeSocket();
    const opened = rooms.openRoom('NEXT02', 'chess', host);
    assert.ok(opened.ok);
    rooms.joinRoom('NEXT02', guest);
    const room = opened.room;
    const ana = new FakeSocket();
    const beto = new FakeSocket();
    for (const viewer of [ana, beto]) {
      rooms.watchRoom('NEXT02', viewer);
      rooms.enqueue(room, viewer, '', '');
    }

    assert.equal(rooms.yieldSeat(room, 1, guest)?.next.socket, ana);
    assert.equal(rooms.yieldSeat(room, 0, host), null, 'o toque cruzado chega e é ignorado');
    assert.equal(room.seats[0], host);

    clock += 3_001;
    assert.equal(rooms.yieldSeat(room, 0, host)?.next.socket, beto, 'na partida seguinte vale de novo');
  });
});
