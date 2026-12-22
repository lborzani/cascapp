import { randomUUID } from 'node:crypto';

import { isValidSeatCount, MAX_WATCHERS, MIN_SEATS, type Seat } from './protocol.js';

/**
 * Registro de salas, separado do transporte para poder ser testado sem abrir
 * socket nenhum. Só depende de `OpenState`, que é o mínimo que um socket
 * precisa expor para responder "você ainda está vivo?".
 *
 * A sala tem **N assentos**, e não anfitrião e convidado. Ver `protocol.ts`
 * para o porquê; aqui a consequência é que um assento é um índice num array, e
 * "o outro lado" virou "os outros".
 */

/**
 * Depois de uma troca, a sala ignora outro `yield` por este tempo.
 *
 * No empate os dois jogadores veem "Dar lugar", e com dois na fila os dois toques
 * trocariam os dois assentos: a partida seguinte sairia sem nenhum dos dois que
 * jogavam. O segundo `yield` chega dentro da latência da rede, e uma partida nova
 * não acaba em três segundos.
 */
export const SWAP_COOLDOWN_MS = 3_000;

export interface OpenState {
  readonly readyState: number;
}

/** Mesmo valor de `WebSocket.OPEN`, sem importar `ws` só por uma constante. */
export const OPEN = 1;

export interface Room<S extends OpenState> {
  readonly code: string;
  readonly game: string;
  /** Aparece na lista pública. Falso salvo pedido explícito de quem abriu. */
  readonly listed: boolean;
  /** Índice do ritmo do lado do jogo; o servidor só repassa. */
  readonly tc: number;
  /** Quantos jogadores esta partida quer. Decidido por quem abriu. */
  readonly capacity: number;
  /**
   * Apelido de quem abriu, já limpo na fronteira. Só serve à lista pública —
   * numa sala privada ele é guardado e nunca sai daqui.
   *
   * Fixo depois de aberta: quem voltar ao assento 0 depois de uma queda não
   * renomeia a sala que os outros já estão vendo na lista.
   */
  readonly host: string;
  readonly seats: (S | null)[];
  /**
   * Segredo por assento, entregue a quem o ocupou. É o que permite voltar para
   * o **mesmo** lugar depois de uma queda — com dois assentos bastava pegar o
   * livre, com quatro isso trocaria dois jogadores de lugar.
   *
   * Muda quando o assento muda de dono (ver `joinRoom`), e só nessa hora: quem
   * volta com a própria chave continua com ela, porque é a cópia em disco no
   * aparelho que vai trazê-lo de volta na próxima queda.
   */
  readonly keys: string[];
  /**
   * Quem assiste. Fora de `seats` de propósito: espectador não ocupa lugar, não
   * conta na lotação e não segura a sala viva — `emptySince` só olha assentos.
   */
  readonly watchers: Set<S>;
  /**
   * Espectadores que pediram para jogar a próxima, por ordem de chegada. Todo
   * socket aqui está em `watchers`: sair de lá tira daqui (`unwatch`).
   */
  readonly queue: QueueEntry<S>[];
  /** Última troca pela fila, ou 0. Ver `SWAP_COOLDOWN_MS`. */
  swappedAt: number;
  /**
   * A partida começou: quem abriu mandou o `welcome`. A mesa cheia sozinha não
   * basta, porque ela espera quem abriu. Ver `startsMatch` e `waitingForOff`.
   */
  started: boolean;
  readonly createdAt: number;
  /**
   * Momento em que a sala ficou sem ninguém. `null` enquanto houver alguém.
   * Uma sala vazia **não** é apagada na hora: os jogadores podem ter caído
   * juntos porque a rede caiu, e voltam com o mesmo código.
   */
  emptySince: number | null;
}

/** Um lugar na fila: o apelido que ela mostra e o token conferido quando ele sentar. */
export interface QueueEntry<S extends OpenState> {
  readonly socket: S;
  readonly name: string;
  readonly token: string;
}

export type SeatOutcome<S extends OpenState> =
  | { ok: true; room: Room<S>; seat: Seat; key: string; evicted: S | null }
  | {
      ok: false;
      reason: 'room_taken' | 'room_not_found' | 'room_full' | 'bad_seats' | 'too_many_rooms';
    }
  | { ok: false; reason: 'game_off'; game: string };

export type WatchOutcome<S extends OpenState> =
  | { ok: true; room: Room<S> }
  | { ok: false; reason: 'room_not_found' | 'watch_full' };

export function isOpen<S extends OpenState>(socket: S | null | undefined): socket is S {
  return socket !== null && socket !== undefined && socket.readyState === OPEN;
}

/** Assentos ocupados por um socket vivo. */
export function occupied<S extends OpenState>(room: Room<S>): number {
  return room.seats.reduce((total, socket) => total + (isOpen(socket) ? 1 : 0), 0);
}

export function presentSeats<S extends OpenState>(room: Room<S>): Seat[] {
  const seats: Seat[] = [];
  room.seats.forEach((socket, seat) => {
    if (isOpen(socket)) seats.push(seat);
  });
  return seats;
}

/** Os outros sockets vivos da sala. Substituiu "o outro lado". */
export function peersOf<S extends OpenState>(room: Room<S>, seat: Seat): S[] {
  const peers: S[] = [];
  room.seats.forEach((socket, index) => {
    if (index !== seat && isOpen(socket)) peers.push(socket);
  });
  return peers;
}

/**
 * Partida de dois em andamento: a cadeira vazia é de quem caiu e está voltando.
 * Na mesa maior ela vira máquina na hora, e quem chega pode assumi-la.
 */
function awaitsReturn<S extends OpenState>(room: Room<S>): boolean {
  return room.started && room.capacity === 2;
}

/** Espectadores com socket vivo. */
export function watchersOf<S extends OpenState>(room: Room<S>): S[] {
  return [...room.watchers].filter((socket) => isOpen(socket));
}

export class RoomRegistry<S extends OpenState> {
  private readonly rooms = new Map<string, Room<S>>();

  constructor(
    private readonly graceMs: number,
    private readonly maxAgeMs: number,
    /**
     * Teto de salas simultâneas.
     *
     * Abrir sala é a única coisa que um estranho consegue pedir a este processo
     * sem dar nada em troca, e cada sala fica na memória por até quatro horas
     * (`maxAgeMs`) mesmo depois de esvaziar. Sem teto, um laço de conexões que
     * abre e desliga enche a máquina de 256 MB com salas que ninguém vai usar, e
     * o sintoma para quem está jogando é o processo sendo reiniciado pelo Fly no
     * meio da partida.
     *
     * É a mesma defesa que o antigo servidor de Bomberman tinha
     * (`BomberProtocol.MAX_ROOMS`) e que faltava deste lado. Recusar uma sala
     * nova é ruim; ficar sem servidor para todo mundo é pior, e a recusa tem
     * texto próprio para quem a vê saber que não foi o código dele.
     */
    private readonly roomLimit: number,
    private readonly now: () => number = Date.now,
    private readonly newKey: () => string = () => randomUUID().slice(0, 8),
    /** O jogo está desligado no painel. Ver `games.ts`. */
    private readonly gameOff: (game: string) => boolean = () => false
  ) {}

  get size(): number {
    return this.rooms.size;
  }

  get(code: string): Room<S> | undefined {
    return this.rooms.get(code);
  }

  /**
   * Abre a sala, ou devolve o assento 0 a quem caiu e voltou.
   *
   * Quem volta apresenta a chave que recebeu no `joined`.
   *
   * A capacidade é de quem abriu e não muda depois: ela é o que os outros
   * jogadores estão entrando para jogar, e uma sala que encolhe no meio
   * expulsaria alguém.
   */
  openRoom(
    code: string,
    game: string,
    socket: S,
    listed = false,
    tc = 0,
    capacity = MIN_SEATS,
    host = '',
    key = ''
  ): SeatOutcome<S> {
    if (!isValidSeatCount(capacity)) {
      return { ok: false, reason: 'bad_seats' };
    }
    const existing = this.rooms.get(code);
    if (existing !== undefined) {
      // Só a chave prova quem abriu: o código, o convidado também tem. Com ela, um
      // socket ainda aberto é o zumbi que a troca de rede deixou — o mesmo caso
      // que o `join` resolve derrubando-o.
      if (existing.keys[0] !== key) {
        // A exceção é a rede ter caído entre o `host` e o `joined`: a sala existe
        // e a chave não chegou a ninguém. Sem partida e sem gente, a cadeira não
        // é de ninguém, e ganha chave nova como em `joinRoom`.
        if (key !== '' || existing.started || occupied(existing) > 0) {
          return { ok: false, reason: 'room_taken' };
        }
        existing.keys[0] = this.newKey();
      }
      return this.take(existing, 0, socket);
    }
    // A checagem vem **depois** da sala existente: voltar para uma sala que já
    // está na memória não cria nada, e recusar essa volta por causa do teto
    // mataria justamente a reconexão de quem já estava jogando.
    if (this.rooms.size >= this.roomLimit) {
      return { ok: false, reason: 'too_many_rooms' };
    }
    if (this.gameOff(game)) {
      return { ok: false, reason: 'game_off', game };
    }
    const room: Room<S> = {
      code,
      game,
      listed,
      tc,
      capacity,
      host,
      seats: new Array<S | null>(capacity).fill(null),
      keys: Array.from({ length: capacity }, () => this.newKey()),
      watchers: new Set<S>(),
      queue: [],
      swappedAt: 0,
      started: false,
      createdAt: this.now(),
      emptySince: null,
    };
    this.rooms.set(code, room);
    return this.take(room, 0, socket);
  }


  /**
   * Salas públicas que ainda cabem alguém: com pelo menos um jogador conectado
   * e um assento livre. Uma sala cheia na lista só renderia um `room_full` do
   * outro lado, e uma sala que esvaziou é uma promessa vazia.
   *
   * Mais nova primeiro: quem acabou de abrir está olhando para a tela agora, e
   * é com quem a partida realmente começa.
   */
  listPublic(limit: number): Room<S>[] {
    const open: Room<S>[] = [];
    for (const room of this.rooms.values()) {
      if (!room.listed || awaitsReturn(room)) continue;
      if (!room.started && this.gameOff(room.game)) continue;
      const taken = occupied(room);
      if (taken === 0 || taken >= room.capacity) continue;
      open.push(room);
    }
    open.sort((a, b) => b.createdAt - a.createdAt);
    return open.slice(0, limit);
  }

  /** Todas as salas na memória. A presença dos amigos procura nelas onde cada conta está sentada. */
  all(): IterableIterator<Room<S>> {
    return this.rooms.values();
  }

  /**
   * Partidas públicas em andamento: listadas, começadas e com a mesa cheia. É o avesso de
   * `listPublic` — lá aparece quem ainda espera jogador, aqui quem já está
   * jogando e pode ser assistido.
   *
   * Uma sala privada nunca aparece aqui: quem quer assistir a ela precisa do
   * código, que continua sendo o segredo que sempre foi.
   */
  listLive(limit: number): Room<S>[] {
    const live: Room<S>[] = [];
    for (const room of this.rooms.values()) {
      if (room.listed && room.started && occupied(room) >= room.capacity) live.push(room);
    }
    live.sort((a, b) => b.createdAt - a.createdAt);
    return live.slice(0, limit);
  }

  /**
   * Põe o socket para assistir. Vale com a mesa ainda enchendo: quem chega cedo
   * vê o aperto de mão passar e a partida começar.
   *
   * O teto conta só sockets vivos — um espectador que caiu sem `close` não pode
   * ocupar a vaga de quem quer entrar.
   */
  watchRoom(code: string, socket: S): WatchOutcome<S> {
    const room = this.rooms.get(code);
    if (room === undefined) {
      return { ok: false, reason: 'room_not_found' };
    }
    for (const watcher of room.watchers) {
      if (!isOpen(watcher)) this.unwatch(room, watcher);
    }
    if (room.watchers.size >= MAX_WATCHERS) {
      return { ok: false, reason: 'watch_full' };
    }
    room.watchers.add(socket);
    return { ok: true, room };
  }

  /** Para de assistir, e sai da fila junto. Verdadeiro se a fila mudou. */
  unwatch(room: Room<S>, socket: S): boolean {
    room.watchers.delete(socket);
    return this.dequeue(room, socket);
  }

  /**
   * Põe o espectador no fim da fila. Só quem assiste entra, e uma vez só: pedir
   * de novo não fura a fila. Verdadeiro se a fila mudou.
   *
   * O teto é o de espectadores, porque a fila é feita deles.
   */
  enqueue(room: Room<S>, socket: S, name: string, token: string): boolean {
    if (!room.watchers.has(socket) || room.queue.some((entry) => entry.socket === socket)) {
      return false;
    }
    room.queue.push({ socket, name, token });
    return true;
  }

  dequeue(room: Room<S>, socket: S): boolean {
    const at = room.queue.findIndex((entry) => entry.socket === socket);
    if (at < 0) return false;
    room.queue.splice(at, 1);
    return true;
  }

  /**
   * Quem está no assento cede o lugar ao primeiro da fila, num passo só: o
   * desafiante senta, quem cedeu passa a assistir. O assento nunca fica livre —
   * numa sala listada, um estranho da lista pública o pegaria no meio da troca —,
   * e por isso ninguém ouve `peer_left`.
   *
   * Só o próprio assento: `socket` tem de ser quem está nele. Chave nova, porque
   * o dono mudou (o mesmo raciocínio de `joinRoom`): a chave antiga, no disco de
   * quem cedeu, não pode mais abrir esta cadeira.
   *
   * `null` quando não há troca: fila vazia (ou só de sockets mortos), ou quem
   * pediu não está sentado ali.
   */
  yieldSeat(room: Room<S>, seat: Seat, socket: S): { next: QueueEntry<S>; key: string } | null {
    if (room.seats[seat] !== socket) return null;
    if (room.swappedAt > 0 && this.now() - room.swappedAt < SWAP_COOLDOWN_MS) return null;
    let next = room.queue.shift();
    while (next !== undefined && !(isOpen(next.socket) && room.watchers.has(next.socket))) {
      next = room.queue.shift();
    }
    if (next === undefined) return null;
    room.watchers.delete(next.socket);
    room.watchers.add(socket);
    room.seats[seat] = next.socket;
    room.swappedAt = this.now();
    room.keys[seat] = this.newKey();
    return { next, key: room.keys[seat] ?? '' };
  }

  /**
   * Senta na sala. Com `key`, no assento que aquela chave abriu — é a volta de
   * quem caiu, e ela vale mesmo que o assento pareça ocupado, porque o que está
   * lá é o socket zumbi da conexão anterior. Sem chave, no primeiro livre.
   */
  joinRoom(code: string, socket: S, key = ''): SeatOutcome<S> {
    const room = this.rooms.get(code);
    if (room === undefined) {
      return { ok: false, reason: 'room_not_found' };
    }
    if (key !== '') {
      const seat = room.keys.indexOf(key);
      if (seat >= 0) {
        return this.take(room, seat, socket);
      }
    }
    // A partida que já começou segue até o fim, inclusive com quem volta sem a chave.
    if (!room.started && this.gameOff(room.game)) {
      return { ok: false, reason: 'game_off', game: room.game };
    }
    // O código de uma sala listada é público (`/live` o mostra), então sem a chave
    // quem chega é um estranho. Numa sala privada o código ainda basta: é um dos
    // dois, que perdeu a chave.
    if (room.listed && awaitsReturn(room)) {
      return { ok: false, reason: 'room_full' };
    }
    // O assento 0 por último. Livre, ele quase sempre é de quem abriu e está
    // voltando de uma queda; sentado nele, quem chega ficava sozinho na sala, e a
    // volta de quem abriu dava `room_taken`.
    let free = room.seats.findIndex((seated, seat) => seat > 0 && !isOpen(seated));
    if (free < 0 && !isOpen(room.seats[0])) free = 0;
    if (free < 0) {
      return { ok: false, reason: 'room_full' };
    }
    // Quem senta sem chave é um **novo dono** para o assento, e ganha chave nova.
    //
    // O assento livre pode ser o de alguém que caiu e ainda tem a chave em disco.
    // Sem a troca, os dois abririam a mesma cadeira: o antigo volta e derruba o
    // novo (`take` expulsa o socket que estiver lá, porque é assim que o zumbi da
    // própria conexão sai), o novo reconecta com a mesma chave e derruba de volta.
    // Com a troca, a chave antiga deixa de achar o assento e quem volta com ela
    // senta no próximo livre — ou ouve que a sala encheu.
    room.keys[free] = this.newKey();
    return this.take(room, free, socket);
  }

  private take(room: Room<S>, seat: Seat, socket: S): SeatOutcome<S> {
    const previous = room.seats[seat] ?? null;
    room.seats[seat] = socket;
    room.emptySince = null;
    return {
      ok: true,
      room,
      seat,
      key: room.keys[seat] ?? '',
      evicted: previous !== socket ? previous : null,
    };
  }

  /** Libera o assento. Devolve os outros sockets vivos, para quem quiser avisá-los. */
  release(room: Room<S>, seat: Seat, socket: S): S[] {
    if (room.seats[seat] === socket) {
      room.seats[seat] = null;
    }
    if (occupied(room) === 0) {
      room.emptySince = this.now();
    }
    return peersOf(room, seat);
  }

  /**
   * Salas que ainda esperam jogador num jogo que foi desligado: ninguém mais
   * entra nelas, e quem abriu ficaria olhando para um código que não serve.
   */
  waitingForOff(): Room<S>[] {
    return [...this.rooms.values()].filter((room) => !room.started && this.gameOff(room.game));
  }

  /** Salas vencidas, já removidas do registro. O chamador fecha os sockets. */
  sweep(): Room<S>[] {
    const now = this.now();
    const expired: Room<S>[] = [];
    for (const [code, room] of this.rooms) {
      const emptyTooLong = room.emptySince !== null && now - room.emptySince > this.graceMs;
      const tooOld = now - room.createdAt > this.maxAgeMs;
      if (emptyTooLong || tooOld) {
        this.rooms.delete(code);
        expired.push(room);
      }
    }
    return expired;
  }
}
