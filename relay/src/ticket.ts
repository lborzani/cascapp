import { createHmac } from 'node:crypto';

import type { Seat } from './protocol.js';

/**
 * O bilhete que abre o canal UDP (`live/`, em Go, em outro servidor).
 *
 * O servidor UDP não fala com este processo: confere a assinatura com o mesmo
 * segredo e acredita no que está escrito. O assento de cada pacote sai daqui, e
 * nunca do pacote.
 *
 * O formato é lido em `live/ticket.go`. Os dois testes usam os mesmos exemplos
 * (`live/testdata/tickets.json`): mudou aqui, muda lá.
 *
 *   versão 1 | sala 8 | assento 1 | ocupação 4 | validade 4 | HMAC-SHA256 16
 */
export interface Ticket {
  /** Sorteado por sala, e não o código: o código é o segredo de quem entra, e se repete. */
  room: Buffer;
  /** Ou `AUDIENCE_SEAT`, para quem assiste: recebe e não fala. */
  seat: Seat;
  /**
   * Cresce a cada bilhete da sala. O mesmo assento com um número maior derruba
   * quem estava nele: é quem caiu e voltou, ou quem perdeu o lugar na fila.
   */
  epoch: number;
  /** Segundos desde 1970. */
  expires: number;
}

export const AUDIENCE_SEAT = 255;
const VERSION = 1;
const BODY_BYTES = 18;
const MAC_BYTES = 16;

export function signTicket(ticket: Ticket, secret: string): string {
  const body = Buffer.alloc(BODY_BYTES);
  body.writeUInt8(VERSION, 0);
  ticket.room.copy(body, 1, 0, 8);
  body.writeUInt8(ticket.seat, 9);
  body.writeUInt32BE(ticket.epoch, 10);
  body.writeUInt32BE(ticket.expires, 14);
  const mac = createHmac('sha256', secret).update(body).digest().subarray(0, MAC_BYTES);
  return Buffer.concat([body, mac]).toString('base64url');
}
