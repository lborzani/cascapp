import { randomBytes } from 'node:crypto';
import http from 'node:http';

import type { Account, TokenVerifier } from './accounts.js';
import { decide, MIN_PLIES, type Report, type ResultReporter } from './ratings.js';
import { WebSocket, WebSocketServer } from 'ws';

import {
  AUDIENCE,
  isChat,
  isValidRoomCode,
  startsMatch,
  parseClientMessage,
  type ClientMessage,
  type ErrorReason,
  type FriendStatus,
  type LiveSummary,
  type RoomSummary,
  type Seat,
  type ServerMessage,
} from './protocol.js';
import {
  isOpen,
  occupied,
  peersOf,
  presentSeats,
  RoomRegistry,
  watchersOf,
  type Room,
  type SeatOutcome,
} from './rooms.js';
import { AUDIENCE_SEAT, signTicket } from './ticket.js';

/**
 * Relay de partidas: alguns sockets, uma sala, repasse cego.
 *
 * Este processo é o único componente do jogo que precisa de endereço público, e
 * existe por um motivo só: em rede móvel os aparelhos estão atrás de CGNAT e
 * nenhum deles aceita conexão de entrada. Com um ponto de encontro comum, todos
 * discam para fora e o problema desaparece.
 *
 * O servidor não conhece xadrez. Os clientes rodam o mesmo ruleset
 * determinístico e validam cada lance recebido contra a própria lista de lances
 * legais, então um relay comprometido não consegue forjar uma partida — no
 * máximo derrubá-la.
 *
 * A sala tem **N assentos** (2 a 6, escolhidos por quem abre). Eram dois, com
 * nome de papel; o Ludo tem quatro jogadores e um par de nomes não cresce. Ver
 * `protocol.ts`.
 *
 * Fábrica, e não script: `relay.test.ts` sobe uma instância em porta efêmera.
 * Um servidor que só existe como efeito colateral de importar o módulo não tem
 * como ser testado ponta a ponta.
 */

export interface RelayOptions {
  /** Janela de reconexão. Trocar de Wi-Fi para 4G leva segundos; um metrô, mais. */
  roomGraceMs?: number;
  /** Teto absoluto: sala esquecida aberta não vira vazamento de memória. */
  roomMaxMs?: number;
  /** Socket que conecta e não diz a que veio é varrido. */
  helloTimeoutMs?: number;
  sweepIntervalMs?: number;
  pingIntervalMs?: number;
  /** Um lance ocupa ~40 bytes; o sync de uma partida inteira, alguns KB. */
  maxPayload?: number;
  rateWindowMs?: number;
  rateMaxMessages?: number;
  /** Teto da lista pública. Rolagem infinita não é o problema deste jogo. */
  roomListLimit?: number;
  /** Teto de salas na memória. Ver `RoomRegistry`. */
  roomLimit?: number;
  /**
   * Confere o token de conta mandado no `host`/`join`. Ausente, nenhum nome é
   * confirmado e a sala é exatamente como era antes das contas.
   */
  verifyToken?: TokenVerifier;
  /**
   * Grava no PocketBase o resultado de xadrez que os dois lados contaram igual.
   * Ausente, nenhuma partida conta para o Elo. Ver `ratings.ts`.
   */
  reportResult?: ResultReporter;
  /**
   * O servidor do canal UDP (`live/`) e o segredo dividido com ele. Ausente,
   * ninguém recebe bilhete e as partidas passam inteiras por aqui.
   */
  udp?: { host: string; port: number; secret: string };
  /**
   * O recado de um jogo desligado no painel, ou `null` se ele está no ar (ver
   * `games.ts`). Ausente, todo jogo está no ar.
   */
  gameNotice?: (game: string) => string | null;
  /** Quanto tempo o assento do outro fica vazio até o relato de quem ficou valer sozinho. */
  abandonMs?: number;
}

/**
 * Identifica o processo que respondeu. No Fly vem de `FLY_MACHINE_ID`; fora
 * dele, um número aleatório já serve para distinguir duas instâncias locais.
 */
const MACHINE_ID =
  process.env.FLY_MACHINE_ID ?? `local-${Math.random().toString(36).slice(2, 8)}`;

const DEFAULTS = {
  roomGraceMs: 90_000,
  roomMaxMs: 4 * 60 * 60 * 1000,
  helloTimeoutMs: 10_000,
  sweepIntervalMs: 15_000,
  pingIntervalMs: 25_000,
  // O histórico inteiro viaja numa mensagem só quando alguém volta de uma queda.
  // Na Metrópole são ~19 bytes por lance: cabem perto de 6900. O app aceita o
  // dobro (`BUFFER_SIZE` em `net/relay_bridge.gd`).
  maxPayload: 128 * 1024,
  rateWindowMs: 1_000,
  rateMaxMessages: 40,
  roomListLimit: 40,
  // Mil salas são duas mil pessoas jogando ao mesmo tempo, bem acima do que uma
  // máquina compartilhada aguenta em conexões (o `hard_limit` do Fly é 500).
  // O teto não existe para limitar o jogo: existe para o abuso bater num número
  // antes de bater na memória.
  roomLimit: 1_000,
} as const satisfies Required<Omit<RelayOptions, 'verifyToken' | 'reportResult' | 'udp' | 'gameNotice' | 'abandonMs'>>;

/**
 * O app espera 95 s de ausência antes de dizer "o oponente saiu"; o relay
 * aceita o relato de quem ficou um pouco antes disso, para não somar as duas
 * esperas.
 */
const ABANDON_MS = 60_000;

/**
 * O estado por conexão mora aqui e não em campos enxertados no `WebSocket`,
 * que é de terceiros. Um `WeakMap` some junto com o socket sem `delete`
 * explícito, o que remove a única forma de vazar memória neste processo.
 */
interface Session {
  room: Room<WebSocket> | null;
  seat: Seat | null;
  /** Assiste à sala em `room`, sem assento. */
  watching: boolean;
  /**
   * Socket de presença (ver `presence` em `protocol.ts`): o id da conta, `''`
   * enquanto o token é conferido, `null` num socket de sala.
   */
  presence: string | null;
  /** Os amigos que esta presença declarou. */
  friends: Set<string>;
  alive: boolean;
  helloTimer: NodeJS.Timeout;
  rateStart: number;
  rateCount: number;
}

const ERROR_DETAIL: Record<
  'room_taken' | 'room_not_found' | 'room_full' | 'bad_seats' | 'too_many_rooms',
  string
> = {
  room_taken: 'Já existe uma partida com esse código.',
  room_not_found: 'Nenhuma partida com esse código.',
  room_full: 'Essa partida já está cheia.',
  bad_seats: 'Número de jogadores fora do que o servidor aceita.',
  too_many_rooms: 'O servidor está cheio. Tente de novo em alguns minutos.',
};

const GAME_OFF_DETAIL = 'Este jogo está em manutenção. Volte mais tarde.';

export interface Relay {
  readonly httpServer: http.Server;
  listen(port: number, host?: string): Promise<number>;
  close(): Promise<void>;
  readonly roomCount: number;
}

export function createRelay(options: RelayOptions = {}): Relay {
  const config = { ...DEFAULTS, abandonMs: ABANDON_MS, ...options };
  const sessions = new WeakMap<WebSocket, Session>();
  const gameNotice = config.gameNotice ?? (() => null);
  const registry = new RoomRegistry<WebSocket>(
    config.roomGraceMs,
    config.roomMaxMs,
    config.roomLimit,
    undefined,
    undefined,
    (game) => gameNotice(game) !== null
  );

  /**
   * As listas são públicas, e a versão web do app as pede de outra origem (a
   * página não mora no relay). Sem este cabeçalho o navegador recebe a resposta
   * e a esconde do jogo, e as listas aparecem vazias.
   */
  const LIST_HEADERS = { 'content-type': 'application/json', 'access-control-allow-origin': '*' };

  const httpServer = http.createServer((request, response) => {
    // Lista pública de salas esperando alguém. Só entra quem pediu para
    // aparecer: uma partida aberta para um amigo continua invisível, e o código
    // continua sendo o segredo que ela sempre foi.
    if (request.url === '/rooms') {
      const rooms: RoomSummary[] = registry
        .listPublic(config.roomListLimit)
        .map((room) => ({
          code: room.code,
          game: room.game,
          host: room.host,
          tc: room.tc,
          age: Math.round((Date.now() - room.createdAt) / 1000),
          seats: room.capacity,
          taken: occupied(room),
        }));
      response.writeHead(200, LIST_HEADERS);
      response.end(JSON.stringify({ rooms }));
      return;
    }
    // Partidas públicas em andamento, para quem quer assistir. Mesmo critério de
    // privacidade de `/rooms`: só aparece quem abriu a sala pedindo para aparecer.
    if (request.url === '/live') {
      const rooms: LiveSummary[] = registry
        .listLive(config.roomListLimit)
        .map((room) => ({
          code: room.code,
          game: room.game,
          host: room.host,
          tc: room.tc,
          age: Math.round((Date.now() - room.createdAt) / 1000),
          seats: room.capacity,
          taken: occupied(room),
          watchers: watchersOf(room).length,
        }));
      response.writeHead(200, LIST_HEADERS);
      response.end(JSON.stringify({ rooms }));
      return;
    }
    if (request.url === '/healthz') {
      response.writeHead(200, { 'content-type': 'application/json' });
      // `machine` responde à única pergunta que este serviço não consegue
      // responder sozinho: quantos processos existem. As salas moram na memória
      // de um deles, então dois processos atrás do mesmo endereço colocam os
      // jogadores em lados opostos de um muro — e o sintoma, do lado do
      // jogador, é "nenhuma partida com esse código", que parece erro de
      // digitação. Duas chamadas a /healthz devolvendo `machine` diferentes
      // custam menos que uma tarde entendendo isso.
      response.end(
        JSON.stringify({ ok: true, rooms: registry.size, machine: MACHINE_ID })
      );
      return;
    }
    response.writeHead(404);
    response.end();
  });

  const wss = new WebSocketServer({
    server: httpServer,
    path: '/ws',
    maxPayload: config.maxPayload,
  });

  wss.on('connection', (socket: WebSocket) => {
    const session: Session = {
      room: null,
      seat: null,
      watching: false,
      presence: null,
      friends: new Set(),
      alive: true,
      helloTimer: setTimeout(() => {
        if (session.room === null && session.presence === null) {
          fail(socket, 'hello_timeout', 'Nenhuma sala foi informada.');
        }
      }, config.helloTimeoutMs),
      rateStart: Date.now(),
      rateCount: 0,
    };
    sessions.set(socket, session);

    socket.on('pong', () => {
      session.alive = true;
    });

    socket.on('message', (raw) => {
      if (rateLimited(session)) {
        fail(socket, 'rate_limited', 'Mensagens demais.');
        return;
      }
      const message = parseClientMessage(raw.toString());
      if (message === null) return;
      handle(socket, session, message);
    });

    socket.on('close', () => {
      clearTimeout(session.helloTimer);
      leavePresence(socket, session);
      releaseSeat(socket, session);
    });

    socket.on('error', () => socket.terminate());
  });

  function handle(socket: WebSocket, session: Session, message: ClientMessage): void {
    if (session.presence !== null) {
      // Conta ainda sendo conferida: o que chegar antes da resposta é ignorado.
      if (session.presence !== '') handlePresence(socket, session, message);
      return;
    }
    if (session.room === null) {
      switch (message.t) {
        case 'presence':
          openPresence(socket, session, message.token, message.friends);
          break;
        case 'host':
          claimSeat(socket, session, message.room, message.token, (code) =>
            registry.openRoom(
              code,
              message.game,
              socket,
              message.listed,
              message.tc,
              message.seats,
              message.name,
              message.key
            )
          );
          break;
        case 'join':
          claimSeat(socket, session, message.room, message.token, (code) =>
            registry.joinRoom(code, socket, message.key)
          );
          break;
        case 'watch':
          watch(socket, session, message.room);
          break;
        default:
          fail(socket, 'not_in_room', 'Entre em uma sala antes de enviar mensagens.');
      }
      return;
    }

    switch (message.t) {
      case 'msg': {
        // Para todos os outros, e com a assinatura de quem falou. Com dois
        // assentos "o outro" era um endereço; com quatro, quem recebe precisa
        // saber de quem veio para saber de quem é a vez.
        //
        // Espectador não tem assento: do que ele manda só a conversa sai, com o
        // `from` da plateia. É isso que deixa a sala aberta a quem só tem o
        // código sem abrir a partida a um lance, um `bye` ou um `sync` forjado
        // por ele.
        if (session.seat === null) {
          if (session.watching && isChat(message.d)) {
            const said: ServerMessage = { t: 'msg', d: message.d, from: AUDIENCE };
            for (const peer of peersOf(session.room, AUDIENCE)) send(peer, said);
            for (const watcher of watchersOf(session.room)) {
              if (watcher !== socket) send(watcher, said);
            }
          }
          break;
        }
        if (startsMatch(message.d, session.seat)) session.room.started = true;
        const relayed: ServerMessage = { t: 'msg', d: message.d, from: session.seat };
        for (const peer of peersOf(session.room, session.seat)) {
          send(peer, relayed);
        }
        for (const watcher of watchersOf(session.room)) {
          send(watcher, relayed);
        }
        break;
      }
      case 'ping':
        send(socket, { t: 'pong' });
        break;
      case 'leave':
        socket.close(1000, 'leave');
        break;
      case 'result':
        if (session.seat === null) break;
        receiveReport(session.room, session.seat, message);
        break;
      case 'queue': {
        if (!session.watching) break;
        const changed = message.on
          ? registry.enqueue(session.room, socket, message.name, message.token)
          : registry.dequeue(session.room, socket);
        if (changed) announceQueue(session.room);
        break;
      }
      case 'yield':
        if (session.seat === null) break;
        swapSeat(socket, session, session.room, session.seat);
        break;
      default:
        break;
    }
  }

  // --- Elo do xadrez: o relay como árbitro (ver `ratings.ts`) ------------------

  interface Rating {
    reports: Map<Seat, Report>;
    /** Quando cada assento ficou vazio; sem entrada, ocupado. */
    leftAt: Map<Seat, number>;
    /** Partidas (pelo hash dos lances) já decididas nesta sala. */
    settled: Set<string>;
    timer: NodeJS.Timeout | null;
  }

  const ratings = new WeakMap<Room<WebSocket>, Rating>();

  function ratingOf(room: Room<WebSocket>): Rating {
    let rating = ratings.get(room);
    if (rating === undefined) {
      rating = { reports: new Map(), leftAt: new Map(), settled: new Set(), timer: null };
      ratings.set(room, rating);
    }
    return rating;
  }

  function rated(room: Room<WebSocket>): boolean {
    return config.reportResult !== undefined && room.game === 'chess' && room.capacity === 2;
  }

  function receiveReport(room: Room<WebSocket>, seat: Seat, message: { t: 'result' } & Report): void {
    if (!rated(room)) return;
    const rating = ratingOf(room);
    if (rating.settled.has(message.moves)) return;
    const { winner, white, plies, moves } = message;
    rating.reports.set(seat, { winner, white, plies, moves });
    judge(room);
  }

  function judge(room: Room<WebSocket>): void {
    const rating = ratingOf(room);
    if (rating.timer !== null) clearTimeout(rating.timer);
    rating.timer = null;
    const verdict = decide(rating.reports, rating.leftAt, Date.now(), config.abandonMs);
    if (verdict.kind === 'wait') {
      rating.timer = setTimeout(() => judge(room), verdict.ms);
      rating.timer.unref();
      return;
    }
    if (verdict.kind === 'none') return;
    const report = verdict.report;
    // A conta de alguém ainda está sendo conferida (o PocketBase responde em até
    // 5 s): os relatos ficam, e a confirmação chama `judge` de novo.
    const people = identitiesOf(room);
    if (!people.has(0) || !people.has(1)) return;
    rating.settled.add(report.moves);
    rating.reports.clear();
    void settle(room, report);
  }

  /** Os dois concordaram (ou o outro abandonou): grava e conta para a mesa. */
  async function settle(room: Room<WebSocket>, report: Report): Promise<void> {
    const people = identitiesOf(room);
    const black: Seat = report.white === 0 ? 1 : 0;
    const whiteAccount = people.get(report.white);
    const blackAccount = people.get(black);
    // Sem conta dos dois lados não há de quem mudar o Elo, e contra si mesmo
    // (dois aparelhos na mesma conta) não há o que medir.
    if (whiteAccount === undefined || blackAccount === undefined) return;
    if (whiteAccount.id === blackAccount.id || report.plies < MIN_PLIES) return;
    const result = report.winner === -1 ? 'draw' : report.winner === report.white ? 'white' : 'black';
    const outcome = await config.reportResult?.({
      key: `${room.code}:${room.createdAt}:${report.moves}`,
      white: whiteAccount.id,
      black: blackAccount.id,
      result,
      plies: report.plies,
    });
    if (outcome === null || outcome === undefined) return;
    whiteAccount.elo = outcome.white.elo;
    blackAccount.elo = outcome.black.elo;
    config.verifyToken?.setElo?.(whiteAccount.id, outcome.white.elo);
    config.verifyToken?.setElo?.(blackAccount.id, outcome.black.elo);
    const message: ServerMessage = {
      t: 'rated',
      ratings: [
        { seat: report.white, ...outcome.white },
        { seat: black, ...outcome.black },
      ],
    };
    for (const seated of room.seats) {
      if (seated !== null) send(seated, message);
    }
    for (const watcher of watchersOf(room)) send(watcher, message);
  }

  function claimSeat(
    socket: WebSocket,
    session: Session,
    rawCode: string,
    token: string,
    claim: (code: string) => SeatOutcome<WebSocket>
  ): void {
    const code = rawCode.toUpperCase();
    if (!isValidRoomCode(code)) {
      fail(socket, 'bad_code', 'Código de sala inválido.');
      return;
    }
    const outcome = claim(code);
    if (!outcome.ok) {
      if (outcome.reason === 'game_off') failGameOff(socket, outcome.game);
      else fail(socket, outcome.reason, ERROR_DETAIL[outcome.reason]);
      return;
    }

    clearTimeout(session.helloTimer);
    session.room = outcome.room;
    session.seat = outcome.seat;
    ratingOf(outcome.room).leftAt.delete(outcome.seat);
    // O socket antigo do mesmo assento é um zumbi que a rede móvel deixou para
    // trás; derrubá-lo evita que o `close` dele apague o assento novo.
    if (outcome.evicted !== null) {
      const stale = sessions.get(outcome.evicted);
      if (stale !== undefined) stale.room = null;
      outcome.evicted.terminate();
    }

    send(socket, {
      t: 'joined',
      seat: outcome.seat,
      game: outcome.room.game,
      seats: outcome.room.capacity,
      present: presentSeats(outcome.room),
      key: outcome.key,
      watchers: watchersOf(outcome.room).length,
    });
    sendTicket(socket, outcome.room, outcome.seat);
    for (const peer of peersOf(outcome.room, outcome.seat)) {
      send(peer, { t: 'peer', seat: outcome.seat });
    }
    for (const watcher of watchersOf(outcome.room)) {
      send(watcher, { t: 'peer', seat: outcome.seat });
    }
    sendIdentities(socket, outcome.room);
    sendQueue(socket, outcome.room);
    confirmIdentity(socket, session, outcome.room, outcome.seat, token);
  }

  // --- canal UDP (ver `ticket.ts`) --------------------------------------------

  /** Por sala, o id dela no servidor UDP e o último bilhete. Some junto com a sala. */
  const channels = new WeakMap<Room<WebSocket>, { id: Buffer; epoch: number }>();

  /**
   * O bilhete vale até a sala vencer (`roomMaxMs`), e não por minutos: se o
   * servidor UDP cair e voltar no meio da partida, o aparelho entra de novo com o
   * que já tem. Quem perde o assento perde o bilhete quando o dono novo entra.
   */
  function sendTicket(socket: WebSocket, room: Room<WebSocket>, seat: Seat): void {
    if (config.udp === undefined) return;
    let channel = channels.get(room);
    if (channel === undefined) {
      channel = { id: randomBytes(8), epoch: 0 };
      channels.set(room, channel);
    }
    channel.epoch += 1;
    const expires = Math.ceil((room.createdAt + config.roomMaxMs) / 1000);
    const { host, port, secret } = config.udp;
    const ticket = signTicket({ room: channel.id, seat, epoch: channel.epoch, expires }, secret);
    send(socket, { t: 'udp', host, port, ticket });
  }

  // --- fila de quem joga a próxima -------------------------------------------

  /** A fila como `socket` a vê: os apelidos e a posição dele nela. Fila vazia não manda nada. */
  function sendQueue(socket: WebSocket, room: Room<WebSocket>): void {
    if (room.queue.length === 0) return;
    queueTo(socket, room);
  }

  function queueTo(socket: WebSocket, room: Room<WebSocket>): void {
    send(socket, {
      t: 'queue',
      names: room.queue.map((entry) => entry.name),
      you: room.queue.findIndex((entry) => entry.socket === socket),
    });
  }

  /** Inteira para todos, inclusive vazia: é assim que o último a sair some da tela. */
  function announceQueue(room: Room<WebSocket>): void {
    for (const seated of room.seats) {
      if (seated !== null) queueTo(seated, room);
    }
    for (const watcher of watchersOf(room)) queueTo(watcher, room);
  }

  /**
   * O jogador cede o assento ao primeiro da fila (ver `RoomRegistry.yieldSeat`).
   *
   * Os relatos de Elo pendentes são descartados: o assento já é de outra conta, e
   * um relato que esperasse pela confirmação dela gravaria a partida que acabou
   * no nome de quem acabou de sentar. A partida decidida antes da troca já
   * capturou as contas em `settle` e não é afetada.
   */
  function swapSeat(socket: WebSocket, session: Session, room: Room<WebSocket>, seat: Seat): void {
    const outcome = registry.yieldSeat(room, seat, socket);
    if (outcome === null) return;
    const challenger = outcome.next.socket;
    const other = sessions.get(challenger);
    if (other === undefined) return;
    session.seat = null;
    session.watching = true;
    other.seat = seat;
    other.watching = false;

    const rating = ratingOf(room);
    rating.reports.clear();
    if (rating.timer !== null) clearTimeout(rating.timer);
    rating.timer = null;
    rating.leftAt.delete(seat);

    const swap: ServerMessage = {
      t: 'swap',
      seat,
      name: outcome.next.name,
      watchers: watchersOf(room).length,
    };
    for (const seated of room.seats) {
      if (seated === null) continue;
      send(seated, seated === challenger ? { ...swap, key: outcome.key } : swap);
    }
    for (const watcher of watchersOf(room)) send(watcher, swap);
    sendTicket(challenger, room, seat);
    sendTicket(socket, room, AUDIENCE_SEAT);
    announceQueue(room);
    confirmIdentity(challenger, other, room, seat, outcome.next.token);
  }

  // --- nomes confirmados pela conta -----------------------------------------

  /** Por sala, a conta conferida de cada assento. Some junto com a sala. */
  const identities = new WeakMap<Room<WebSocket>, Map<Seat, Account>>();

  function identitiesOf(room: Room<WebSocket>): Map<Seat, Account> {
    let map = identities.get(room);
    if (map === undefined) {
      map = new Map();
      identities.set(room, map);
    }
    return map;
  }

  function identityMessage(seat: Seat, account: Account): ServerMessage {
    const message = { t: 'identity', seat, name: account.name, user: account.id, avatar: account.avatar, elo: account.elo } as const;
    return account.look === undefined ? message : { ...message, look: account.look };
  }

  /** Quem chega fica sabendo dos nomes já confirmados na sala. */
  function sendIdentities(socket: WebSocket, room: Room<WebSocket>): void {
    for (const [seat, account] of identitiesOf(room)) {
      send(socket, identityMessage(seat, account));
    }
  }

  /**
   * O assento acabou de ser ocupado: o nome confirmado de antes era de quem
   * estava nele, e sai. A conferência roda por fora — a entrada na sala não
   * espera o PocketBase —, e só vale se, quando a resposta chegar, o mesmo
   * socket ainda estiver no mesmo assento.
   */
  function confirmIdentity(
    socket: WebSocket,
    session: Session,
    room: Room<WebSocket>,
    seat: Seat,
    token: string
  ): void {
    identitiesOf(room).delete(seat);
    if (token === '' || config.verifyToken === undefined) return;
    void config.verifyToken(token).then((account) => {
      if (account === null || session.room !== room || session.seat !== seat) return;
      if (room.seats[seat] !== socket) return;
      // Cópia: o Elo dela muda aqui (`settle`) sem mexer no cache do verificador.
      identitiesOf(room).set(seat, { ...account });
      // Um relato que chegou antes desta confirmação esperava por ela.
      if (rated(room)) judge(room);
      const message = identityMessage(seat, account);
      for (const seated of room.seats) {
        if (seated !== null) send(seated, message);
      }
      for (const watcher of watchersOf(room)) send(watcher, message);
    });
  }

  // --- presença dos amigos -----------------------------------------------------
  //
  // Um socket por app aberto, fora das salas: "esta conta está aqui". A lista de
  // amigos vem do próprio app, e o relay não consulta o PocketBase para isso: uma
  // conta só aparece para outra quando **as duas** se listam. Quem mente na
  // própria lista não descobre nada — falta a outra metade.

  /** Conta → os sockets de presença dela (um por aparelho com o app aberto). */
  const online = new Map<string, Set<WebSocket>>();

  function openPresence(socket: WebSocket, session: Session, token: string, friends: string[]): void {
    clearTimeout(session.helloTimer);
    session.presence = '';
    session.friends = new Set(friends);
    const verify = config.verifyToken;
    if (verify === undefined) {
      fail(socket, 'bad_token', 'Este servidor não confere contas.');
      return;
    }
    void verify(token).then((account) => {
      if (!isOpen(socket)) return;
      if (account === null) {
        fail(socket, 'bad_token', 'Conta não confirmada.');
        return;
      }
      session.presence = account.id;
      let sockets = online.get(account.id);
      if (sockets === undefined) {
        sockets = new Set();
        online.set(account.id, sockets);
      }
      sockets.add(socket);
      send(socket, { t: 'friends', online: friendsOf(account.id, session.friends) });
    });
  }

  function handlePresence(socket: WebSocket, session: Session, message: ClientMessage): void {
    const me = session.presence ?? '';
    switch (message.t) {
      case 'who':
        session.friends = new Set(message.friends);
        send(socket, { t: 'friends', online: friendsOf(me, session.friends) });
        break;
      case 'invite': {
        if (!session.friends.has(message.to) || !lists(message.to, me)) break;
        const invited: ServerMessage = { t: 'invited', from: me, game: message.game, room: message.room };
        for (const target of online.get(message.to) ?? []) send(target, invited);
        break;
      }
      case 'ping':
        send(socket, { t: 'pong' });
        break;
      case 'leave':
        socket.close(1000, 'leave');
        break;
      default:
        break;
    }
  }

  /** Algum aparelho de `id` com o app aberto tem `other` na lista. */
  function lists(id: string, other: string): boolean {
    for (const socket of online.get(id) ?? []) {
      if (sessions.get(socket)?.friends.has(other)) return true;
    }
    return false;
  }

  function friendsOf(me: string, friends: Set<string>): FriendStatus[] {
    const result: FriendStatus[] = [];
    let seated: Map<string, Room<WebSocket>> | null = null;
    for (const id of friends) {
      if (!lists(id, me)) continue;
      seated ??= seatedAccounts();
      const room = seated.get(id);
      result.push({
        id,
        game: room?.game ?? '',
        room: room?.code ?? '',
        playing: room !== undefined && occupied(room) >= room.capacity,
      });
    }
    return result;
  }

  /**
   * Conta → a sala em que ela está sentada agora, pela conta conferida de cada
   * assento ocupado.
   *
   * ponytail: varre todas as salas a cada `who` com amigo online (≤ 1000 salas,
   * o app pergunta a cada 5 s só com a lista aberta). Índice mantido em
   * `confirmIdentity`/`releaseSeat` se isso aparecer no perfil do processo.
   */
  function seatedAccounts(): Map<string, Room<WebSocket>> {
    const seated = new Map<string, Room<WebSocket>>();
    for (const room of registry.all()) {
      for (const [seat, account] of identitiesOf(room)) {
        if (isOpen(room.seats[seat])) seated.set(account.id, room);
      }
    }
    return seated;
  }

  function leavePresence(socket: WebSocket, session: Session): void {
    const id = session.presence;
    session.presence = null;
    if (id === null || id === '') return;
    const sockets = online.get(id);
    sockets?.delete(socket);
    if (sockets?.size === 0) online.delete(id);
  }

  function watch(socket: WebSocket, session: Session, rawCode: string): void {
    const code = rawCode.toUpperCase();
    if (!isValidRoomCode(code)) {
      fail(socket, 'bad_code', 'Código de sala inválido.');
      return;
    }
    const outcome = registry.watchRoom(code, socket);
    if (!outcome.ok) {
      fail(
        socket,
        outcome.reason,
        outcome.reason === 'watch_full'
          ? 'Essa partida já tem espectadores demais.'
          : ERROR_DETAIL.room_not_found
      );
      return;
    }
    clearTimeout(session.helloTimer);
    session.room = outcome.room;
    session.watching = true;
    const watchers = watchersOf(outcome.room).length;
    send(socket, {
      t: 'watching',
      game: outcome.room.game,
      seats: outcome.room.capacity,
      present: presentSeats(outcome.room),
      watchers,
    });
    sendTicket(socket, outcome.room, AUDIENCE_SEAT);
    sendIdentities(socket, outcome.room);
    sendQueue(socket, outcome.room);
    announceWatchers(outcome.room);
  }

  /** O contador dos jogadores. Vai inteiro, e não como "+1": um aviso perdido não deixa o número errado para sempre. */
  function announceWatchers(room: Room<WebSocket>): void {
    const n = watchersOf(room).length;
    for (const seated of room.seats) {
      if (seated !== null) send(seated, { t: 'watchers', n });
    }
  }

  function releaseSeat(socket: WebSocket, session: Session): void {
    const { room, seat } = session;
    if (room !== null && session.watching) {
      session.room = null;
      if (registry.unwatch(room, socket)) announceQueue(room);
      announceWatchers(room);
      return;
    }
    if (room === null || seat === null) return;
    session.room = null;

    // Um socket já substituído por uma reconexão não ocupa mais o assento, e
    // `release` o ignora — sem isso o zumbi anunciaria a saída de quem acabou
    // de voltar, e os outros veriam "jogador saiu" no meio da partida.
    if (room.seats[seat] === socket) {
      ratingOf(room).leftAt.set(seat, Date.now());
      judge(room);
    }
    for (const peer of registry.release(room, seat, socket)) {
      send(peer, { t: 'peer_left', seat });
    }
    for (const watcher of watchersOf(room)) {
      send(watcher, { t: 'peer_left', seat });
    }
  }

  function send(socket: WebSocket, payload: ServerMessage): void {
    if (isOpen(socket)) {
      socket.send(JSON.stringify(payload));
    }
  }

  function fail(socket: WebSocket, reason: ErrorReason, detail: string): void {
    send(socket, { t: 'error', reason, detail });
    socket.close(1008, reason);
  }

  /** O recado do painel vai no `detail`, que o app antigo mostra como veio. */
  function failGameOff(socket: WebSocket, game: string): void {
    fail(socket, 'game_off', gameNotice(game) || GAME_OFF_DETAIL);
  }

  function rateLimited(session: Session): boolean {
    const now = Date.now();
    if (now - session.rateStart > config.rateWindowMs) {
      session.rateStart = now;
      session.rateCount = 0;
    }
    session.rateCount += 1;
    return session.rateCount > config.rateMaxMessages;
  }

  /** Sockets mortos em rede móvel não fecham sozinhos; o ping é quem os acha. */
  const pingTimer = setInterval(() => {
    for (const socket of wss.clients) {
      const session = sessions.get(socket);
      if (session === undefined) continue;
      if (!session.alive) {
        socket.terminate();
        continue;
      }
      session.alive = false;
      socket.ping();
    }
  }, config.pingIntervalMs);
  pingTimer.unref();

  const sweepTimer = setInterval(() => {
    for (const room of registry.sweep()) {
      for (const seated of room.seats) {
        seated?.terminate();
      }
      for (const watcher of room.watchers) {
        watcher.terminate();
      }
    }
    for (const room of registry.waitingForOff()) {
      for (const socket of [...room.seats, ...room.watchers]) {
        if (isOpen(socket)) failGameOff(socket, room.game);
      }
    }
  }, config.sweepIntervalMs);
  sweepTimer.unref();

  return {
    httpServer,
    get roomCount() {
      return registry.size;
    },
    listen(port, host = '0.0.0.0') {
      return new Promise((resolve) => {
        httpServer.listen(port, host, () => {
          const address = httpServer.address();
          resolve(typeof address === 'object' && address !== null ? address.port : port);
        });
      });
    },
    close() {
      clearInterval(pingTimer);
      clearInterval(sweepTimer);
      for (const socket of wss.clients) {
        socket.terminate();
      }
      return new Promise((resolve) => {
        wss.close(() => httpServer.close(() => resolve()));
      });
    },
  };
}
