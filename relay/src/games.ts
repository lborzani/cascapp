import { cut } from './protocol.js';

/**
 * Os jogos desligados no painel de administração, lidos do PocketBase
 * (`GET /api/cascapp/games`, em `pocketbase/pb_hooks/jogos.pb.js`).
 *
 * O app também pergunta e nem oferece o jogo. O relay confere de novo porque
 * uma versão antiga do app não sabe perguntar.
 *
 * Servidor fora do ar, resposta estranha ou demora: vale a última lista lida, e
 * sem nenhuma todo jogo está no ar. Um PocketBase reiniciando não pode derrubar
 * as partidas.
 */
export interface GameSwitch {
  /** O recado do jogo desligado (`''` sem recado), ou `null` se ele está no ar. */
  notice(game: string): string | null;
  refresh(): Promise<void>;
  stop(): void;
}

export interface GameSwitchOptions {
  timeoutMs?: number;
  intervalMs?: number;
  fetchImpl?: typeof fetch;
}

/** O teto do campo `message` na coleção `games`. */
const NOTICE_MAX = 140;

/** `null` quando a resposta não é a da rota. */
export function parseOff(body: unknown): Map<string, string> | null {
  const off = (body as { off?: unknown } | null)?.off;
  if (typeof off !== 'object' || off === null || Array.isArray(off)) return null;
  return new Map(
    Object.entries(off).map(([game, notice]) => [game, typeof notice === 'string' ? cut(notice, NOTICE_MAX) : ''])
  );
}

export function createGameSwitch(baseUrl: string, options: GameSwitchOptions = {}): GameSwitch {
  const fetchImpl = options.fetchImpl ?? fetch;
  const url = `${baseUrl.replace(/\/+$/, '')}/api/cascapp/games`;
  let off = new Map<string, string>();

  async function refresh(): Promise<void> {
    try {
      const response = await fetchImpl(url, { signal: AbortSignal.timeout(options.timeoutMs ?? 5_000) });
      if (response.ok) off = parseOff(await response.json()) ?? off;
    } catch {
      // Fica a última lista.
    }
  }

  void refresh();
  const timer = setInterval(() => void refresh(), options.intervalMs ?? 30_000);
  timer.unref();
  return {
    notice: (game) => off.get(game) ?? null,
    refresh,
    stop: () => clearInterval(timer),
  };
}
