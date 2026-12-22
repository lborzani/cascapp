/**
 * Contrato do relay, num arquivo só.
 *
 * O servidor conhece exatamente estes verbos. Tudo o que o jogo fala viaja
 * opaco dentro de `RelayMessage.d`, que este processo repassa sem abrir — o
 * protocolo do jogo pode mudar sem que o relay precise ser reimplantado.
 *
 * O espelho em GDScript é `net/relay_bridge.gd`; mudar um lado exige mudar o
 * outro.
 *
 * ## Assento é número, não papel
 *
 * Era `'host' | 'guest'`, e isso bastava enquanto todo jogo do catálogo tinha
 * exatamente dois jogadores. O Ludo tem quatro, e um par de nomes não tem como
 * crescer: "guest2" e "guest3" seriam papéis inventados para dizer "o segundo" e
 * "o terceiro", que é o que um índice já diz.
 *
 * Agora a sala nasce com uma **capacidade** (`seats`, escolhida por quem abre) e
 * cada jogador recebe um índice `0..seats-1`. O assento 0 é quem abriu — o que
 * antes se chamava anfitrião —, e continua sendo quem manda o `welcome` do lado
 * do jogo.
 *
 * ## A chave do assento
 *
 * Com dois assentos, "voltar para o seu lugar" era trivial: só havia um livre.
 * Com quatro, quem cai e volta precisa provar **qual** era o seu, senão ocupa o
 * assento de outro que também caiu e as duas partidas ficam trocadas.
 *
 * Por isso o servidor devolve uma `key` no `joined`, e o cliente a manda de
 * volta no `join` da reconexão. Ela não protege a sala — o segredo da sala é o
 * código —, ela só responde "qual assento era o meu".
 */

import { parseReport, type Report } from './ratings.js';

/** Motivos de recusa. O cliente escolhe a mensagem que mostra a partir daqui. */
export type ErrorReason =
  | 'bad_code'
  | 'bad_seats'
  | 'room_taken'
  | 'room_not_found'
  | 'room_full'
  | 'too_many_rooms'
  /** O jogo foi desligado no painel. O `detail` é o recado de lá. */
  | 'game_off'
  | 'hello_timeout'
  | 'rate_limited'
  | 'not_in_room'
  | 'watch_full'
  /** A presença pede conta: token que o PocketBase não confirmou. */
  | 'bad_token';

/** Índice do assento na sala. 0 é quem abriu. */
export type Seat = number;

/**
 * Dois é o mínimo que ainda é uma partida; seis é folga deliberada sobre os
 * quatro do Ludo, para o próximo jogo de mesa não precisar de outro deploy do
 * relay. O teto existe porque `seats` vem do cliente: sem ele, um número
 * absurdo viraria um array absurdo.
 */
export const MIN_SEATS = 2;
export const MAX_SEATS = 6;

/**
 * Teto de espectadores por sala.
 *
 * Cada espectador é um socket a mais recebendo cada lance, e entrar só pede o
 * código: sem teto, uma sala vira um alto-falante para quantos sockets alguém
 * quiser abrir. Oito cobre a roda de amigos olhando por cima do ombro, que é o
 * caso deste app.
 */
export const MAX_WATCHERS = 8;

/**
 * O `from` da conversa de quem assiste. Espectador não tem assento, e a plateia
 * inteira fala por este número; o nome vem dentro da mensagem (`n`).
 */
export const AUDIENCE: Seat = -1;

/** O único envelope que o relay aceita de espectador: a conversa (`t: 'chat'`). */
export function isChat(d: unknown): boolean {
  return typeof d === 'object' && d !== null && (d as { t?: unknown }).t === 'chat';
}

/**
 * A mensagem diz que há partida: o `welcome` de quem abriu a sala (mesmo com
 * cadeira vazia, de bot), ou o `resume` de quem ficou, que é o que chega depois
 * de o relay reiniciar no meio de uma partida.
 */
export function startsMatch(d: unknown, seat: number): boolean {
  if (typeof d !== 'object' || d === null) return false;
  const { t } = d as { t?: unknown };
  return t === 'resume' || (t === 'welcome' && seat === 0);
}

export type ClientMessage =
  | {
      t: 'host';
      room: string;
      game: string;
      listed: boolean;
      tc: number;
      seats: number;
      /** Como quem abriu quer ser chamado na lista pública. Vazio é anônimo. */
      name: string;
      /** Token da conta (PocketBase). Vazio é jogador sem conta. Ver `accounts.ts`. */
      token: string;
      /**
       * Chave do assento 0, na volta de quem abriu. Vazia na abertura. Com ela a
       * volta derruba o socket zumbi que a troca de rede deixou aberto.
       */
      key: string;
    }
  /** `key` vazia é a primeira entrada; preenchida, é uma volta ao mesmo assento. */
  | { t: 'join'; room: string; key: string; token: string }
  /**
   * Entra como espectador: recebe tudo o que os jogadores falam, e nada do que
   * ele mandar sai daqui. Não ocupa assento, então não muda a lotação da sala
   * nem impede que ela expire quando os jogadores vão embora.
   */
  | { t: 'watch'; room: string }
  /**
   * Espectador entra (`on`) ou sai da fila de quem joga a próxima. `name` é o
   * apelido que a fila mostra; `token` é conferido só quando ele senta.
   */
  | { t: 'queue'; on: boolean; name: string; token: string }
  /**
   * Jogador cede o próprio assento ao primeiro da fila e passa a assistir. Sem
   * fila, não acontece nada. Ver `RoomRegistry.yieldSeat`.
   */
  | { t: 'yield' }
  | { t: 'msg'; d: unknown }
  | { t: 'ping' }
  | { t: 'leave' }
  /** Como a partida de xadrez acabou, do ponto de vista deste aparelho. Ver `ratings.ts`. */
  | ({ t: 'result' } & Report)
  /**
   * Abre a **presença**: este socket não entra em sala nenhuma, só diz "esta
   * conta está com o app aberto" e quem ela tem como amigo (ids do PocketBase).
   * O relay só revela uma conta a outra quando as duas listas se contêm — ver
   * `server.ts`.
   */
  | { t: 'presence'; token: string; friends: string[] }
  /** Quem dos meus amigos está online, e onde. A lista vai junto: amigo novo vale na hora. */
  | { t: 'who'; friends: string[] }
  /** Chama um amigo para a sala `room`, que quem chama acabou de abrir. */
  | { t: 'invite'; to: string; game: string; room: string };

/**
 * Um amigo online, na resposta ao `who`. `room` e `game` vazios: com o app
 * aberto, fora de sala. `playing`: a mesa dele está cheia (partida rolando, dá
 * para assistir); falso com `room` preenchido é sala esperando gente.
 */
export interface FriendStatus {
  id: string;
  game: string;
  room: string;
  playing: boolean;
}

/**
 * Uma sala na lista pública. É tudo o que o servidor conta sobre uma partida, e
 * o servidor não guarda nada além disto.
 *
 * `host` é o apelido que quem abriu escolheu no próprio aparelho — não é
 * identidade, não é conta, e nada o verifica. Ele existe porque uma lista de
 * códigos de seis letras não diz com quem se vai jogar, e quem procura partida
 * escolhe pela pessoa antes de escolher pelo ritmo.
 */
export interface RoomSummary {
  code: string;
  game: string;
  /** Apelido de quem abriu, já limpo. Vazio quando ninguém escolheu um. */
  host: string;
  /** Índice do ritmo em `Game.TIME_CONTROLS`, do lado do jogo. */
  tc: number;
  /** Há quantos segundos a sala está aberta. */
  age: number;
  /** Capacidade e ocupação: a lista mostra "2/4" sem precisar adivinhar. */
  seats: number;
  taken: number;
}

/**
 * Uma partida em andamento na lista "ao vivo" (`/live`). É a mesma descrição de
 * `/rooms` mais quantos já estão assistindo; os nomes dos jogadores não são
 * daqui, porque o servidor só conhece o apelido de quem abriu.
 */
export interface LiveSummary extends RoomSummary {
  watchers: number;
}

export type ServerMessage =
  /**
   * `present` é a sala inteira vista de fora: quem já está sentado, por índice.
   * Com dois assentos isso era um booleano ("o outro chegou?"); com quatro, a
   * pergunta certa passou a ser "quem chegou", e um booleano não responde.
   */
  | {
      t: 'joined';
      seat: Seat;
      game: string;
      seats: number;
      present: Seat[];
      key: string;
      /** Espectadores já na sala: quem volta de uma queda vê o contador certo. */
      watchers: number;
    }
  /** A resposta ao `watch`. Sem assento e sem chave: espectador não tem lugar. */
  | {
      t: 'watching';
      game: string;
      seats: number;
      present: Seat[];
      watchers: number;
    }
  /** Para os jogadores: quantos espectadores há agora. Vai a cada entrada e saída. */
  | { t: 'watchers'; n: number }
  /**
   * A fila de quem joga a próxima, para todos na sala. `you` é a posição de quem
   * recebe (0 é o próximo), ou -1 fora da fila. Vai a cada mudança.
   */
  | { t: 'queue'; names: string[]; you: number }
  /**
   * O assento `seat` trocou de dono: quem estava nele passou a assistir, e o
   * primeiro da fila (`name`) sentou. Só a cópia de quem sentou leva `key`.
   * `watchers` é o contador para quem acaba de virar jogador: espectador não o
   * recebia.
   */
  | { t: 'swap'; seat: Seat; name: string; watchers: number; key?: string }
  /**
   * O canal UDP desta sala, para quem acabou de sentar ou de assistir: o endereço
   * do servidor (`live/`) e o bilhete que o abre (`ticket.ts`). Vem outro a cada
   * troca de assento. Sem servidor configurado, não vem, e tudo passa por aqui.
   */
  | { t: 'udp'; host: string; port: number; ticket: string }
  | { t: 'peer'; seat: Seat }
  | { t: 'peer_left'; seat: Seat }
  /**
   * `from` é quem falou. Com mais de dois na sala, "o outro" deixou de existir.
   * [AUDIENCE] é a plateia, e dela só chega `chat`.
   */
  | { t: 'msg'; d: unknown; from: Seat }
  /**
   * O nome da conta de quem está no assento, conferido pelo servidor. Chega
   * depois do `joined`/`peer` (a conferência não atrasa a entrada), e para quem
   * entra depois vem logo após o `joined`/`watching`. Assento sem `identity` é
   * jogador sem conta confirmada: vale o apelido que o próprio aparelho mandar.
   *
   * `user` é o id da conta, `avatar` o nome do arquivo da foto nela (`''` sem
   * foto; o app monta o endereço) e `elo` o Elo do xadrez (0 sem Elo). App de
   * antes do perfil lê só o nome e ignora o resto.
   */
  | { t: 'identity'; seat: Seat; name: string; user: string; avatar: string; elo: number; look?: Record<string, string> }
  /**
   * A partida contou para o Elo: o Elo novo e a mudança de cada assento. Vai
   * para os dois jogadores e para quem assiste.
   */
  | { t: 'rated'; ratings: { seat: Seat; elo: number; delta: number }[] }
  /** Resposta ao `presence` e a cada `who`: só os amigos mútuos com o app aberto. */
  | { t: 'friends'; online: FriendStatus[] }
  /** Um amigo chamou para a sala `room`. O nome e a foto o app já tem na lista dele. */
  | { t: 'invited'; from: string; game: string; room: string }
  | { t: 'pong' }
  | { t: 'error'; reason: ErrorReason; detail: string };

/**
 * Sem `0`/`O`/`1`/`I` na origem (`autoload/pairing.gd`), porque o código é lido
 * de uma tela e digitado à mão. Aqui a faixa é folgada de propósito: validar o
 * alfabeto exato acoplaria o servidor a uma decisão de UI do cliente.
 */
const CODE_PATTERN = /^[A-Z0-9]{4,12}$/;

export function isValidRoomCode(code: string): boolean {
  return CODE_PATTERN.test(code);
}

export function isValidSeatCount(seats: number): boolean {
  return Number.isInteger(seats) && seats >= MIN_SEATS && seats <= MAX_SEATS;
}

/**
 * Mesmo limite do campo de nome do app. Ele existe lá pelo layout do cartão;
 * existe **aqui** por outro motivo, e é por isso que é repetido em vez de
 * confiado ao cliente.
 */
export const MAX_NAME_LENGTH = 18;

/**
 * O apelido, reduzido ao que pode ser desenhado na tela de um estranho.
 *
 * Esta string sai do teclado de uma pessoa e vai para a lista de todas as
 * outras. O cliente já limpa a dele, e isso não conta para nada: quem manda o
 * `host` é um socket qualquer, e um cliente adulterado é a hipótese normal e
 * não a exótica.
 *
 * Some tudo abaixo de U+0020 — quebra de linha inclusive, que esticaria a linha
 * da lista para fora do cartão —, e o resto é cortado no limite. Não há
 * escapamento de HTML porque não há HTML: quem desenha é `draw_string` num
 * `Control`, e ali uma tag é literalmente o texto "<b>".
 */
/** Token de conta é um JWT de algumas centenas de bytes; muito maior é lixo. */
export const MAX_TOKEN_LENGTH = 2048;

export function cleanToken(value: unknown): string {
  return typeof value === 'string' && value.length <= MAX_TOKEN_LENGTH ? value : '';
}

export function cleanName(value: unknown): string {
  if (typeof value !== 'string') return '';
  let clean = '';
  for (const character of value) {
    const code = character.codePointAt(0) ?? 0;
    // Meio emoji (um surrogate sozinho) vira `\ud83c` no JSON, e o Godot de quem
    // recebe recusa a mensagem inteira.
    const half = code >= 0xd800 && code <= 0xdfff;
    if (code >= 0x20 && code !== 0x7f && !half) clean += character;
  }
  return cut(clean.trim(), MAX_NAME_LENGTH);
}

/** Corta por caractere. O `slice` conta em UTF-16 e parte um emoji ao meio. */
export function cut(text: string, max: number): string {
  return [...text].slice(0, max).join('');
}

/** O formato do id do PocketBase: 15 caracteres, minúsculas e dígitos. */
export const ID_PATTERN = /^[a-z0-9]{15}$/;

/**
 * Teto da lista de amigos. A lista vem do cliente e é guardada por socket;
 * duzentos ids são ~3 KB, bem abaixo do `maxPayload`.
 */
export const MAX_FRIENDS = 200;

/** Ids de conta, só os de forma conhecida, sem repetir, até o teto. */
export function cleanIds(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  const ids = new Set<string>();
  for (const id of value) {
    if (typeof id === 'string' && ID_PATTERN.test(id)) ids.add(id);
    if (ids.size >= MAX_FRIENDS) break;
  }
  return [...ids];
}

/**
 * Teto do identificador de jogo. Os do catálogo têm no máximo dez caracteres
 * (`battleship`), então vinte e quatro é folga para dois jogos novos com nome
 * comprido sem ser folga para nada mais.
 */
export const MAX_GAME_LENGTH = 24;

/**
 * O identificador do jogo, reduzido ao que ele pode ser.
 *
 * `name` já era limpo aqui e `game` não era, e os dois chegam pelo mesmo caminho
 * e saem pela mesma porta: `/rooms`, aberta, sem autenticação. Um socket qualquer
 * mandava um `game` de trinta e dois mil caracteres — o teto de `maxPayload` — e
 * o processo o guardava na sala e o repetia a todo mundo que pedisse a lista. Com
 * quarenta salas assim, cada chamada a `/rooms` devolvia mais de um megabyte.
 *
 * Alfabeto estreito de propósito: um identificador é uma chave que o cliente
 * compara, não um texto que alguém lê. O que não for `[a-z0-9_-]` some, e uma
 * string que ficar vazia é uma sala sem jogo declarado — que é como todas as
 * salas de um cliente antigo já eram.
 */
export function cleanGame(value: unknown): string {
  if (typeof value !== 'string') return '';
  let clean = '';
  for (const character of value.toLowerCase()) {
    if (/[a-z0-9_-]/.test(character)) clean += character;
    if (clean.length >= MAX_GAME_LENGTH) break;
  }
  return clean;
}

/**
 * O índice do ritmo, reduzido a um inteiro são.
 *
 * Ele é repassado cru para a lista pública, e `tc` vinha como `number` sem mais
 * nada: `NaN` e `Infinity` viram `null` no JSON da lista, e o cliente que espera
 * um índice recebe um buraco. Um número fora da faixa não é uma escolha — é um
 * cliente adulterado ou um bug —, e zero é o ritmo padrão.
 */
export function cleanTimeControl(value: unknown): number {
  if (typeof value !== 'number' || !Number.isInteger(value)) return 0;
  return value >= 0 && value <= 63 ? value : 0;
}

/**
 * Um frame que chegou pela rede não é `ClientMessage` só porque o TypeScript
 * gostaria que fosse. Esta é a única fronteira do processo, e é onde a validação
 * acontece.
 */
export function parseClientMessage(raw: string): ClientMessage | null {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return null;
  }
  if (typeof parsed !== 'object' || parsed === null) return null;

  const record = parsed as Record<string, unknown>;
  switch (record.t) {
    case 'host':
      // `listed` é opcional e o padrão é **falso**: uma sala só aparece na lista
      // pública quando quem a abriu pediu isso. Um cliente antigo, que não
      // conhece o campo, abre partida privada — que é o comportamento que ele
      // já esperava.
      //
      // `seats` ausente é dois pelo mesmo raciocínio: é o que todo cliente
      // escrito antes do Ludo quis dizer, e o que ele continua querendo dizer.
      return typeof record.room === 'string'
        ? {
            t: 'host',
            room: record.room,
            // Limpos já na fronteira, pelo mesmo motivo de `name`: assim não há
            // nenhum ponto do processo em que o valor sujo está guardado.
            game: cleanGame(record.game),
            listed: record.listed === true,
            tc: cleanTimeControl(record.tc),
            seats: typeof record.seats === 'number' ? record.seats : MIN_SEATS,
            // Limpo já na fronteira, e não na hora de listar: assim não existe
            // nenhum ponto do processo em que o nome sujo está guardado. Um
            // cliente antigo não manda o campo, e a sala dele fica sem apelido —
            // que é como todas as salas eram até aqui.
            name: cleanName(record.name),
            token: cleanToken(record.token),
            key: typeof record.key === 'string' ? record.key : '',
          }
        : null;
    case 'join':
      return typeof record.room === 'string'
        ? {
            t: 'join',
            room: record.room,
            key: typeof record.key === 'string' ? record.key : '',
            token: cleanToken(record.token),
          }
        : null;
    case 'watch':
      return typeof record.room === 'string' ? { t: 'watch', room: record.room } : null;
    case 'queue':
      return {
        t: 'queue',
        on: record.on !== false,
        name: cleanName(record.name),
        token: cleanToken(record.token),
      };
    case 'yield':
      return { t: 'yield' };
    case 'msg':
      return { t: 'msg', d: record.d };
    case 'ping':
      return { t: 'ping' };
    case 'leave':
      return { t: 'leave' };
    case 'result': {
      const report = parseReport(record);
      return report === null ? null : { t: 'result', ...report };
    }
    case 'presence': {
      const token = cleanToken(record.token);
      return token === '' ? null : { t: 'presence', token, friends: cleanIds(record.friends) };
    }
    case 'who':
      return { t: 'who', friends: cleanIds(record.friends) };
    case 'invite':
      return typeof record.to === 'string' &&
        ID_PATTERN.test(record.to) &&
        typeof record.room === 'string' &&
        isValidRoomCode(record.room.toUpperCase())
        ? { t: 'invite', to: record.to, game: cleanGame(record.game), room: record.room.toUpperCase() }
        : null;
    default:
      return null;
  }
}
