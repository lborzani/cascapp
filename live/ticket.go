package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/binary"
	"time"
)

const (
	ticketVersion = 1
	ticketBody    = 18
	ticketBytes   = ticketBody + 16

	// Assento de quem assiste: recebe e não fala.
	audienceSeat = 255
	maxSeats     = 6
)

// ticket é o que o relay assina para cada aparelho que senta ou assiste.
// O formato é escrito em `relay/src/ticket.ts`: mudou aqui, muda lá.
type ticket struct {
	room    [8]byte
	seat    byte
	epoch   uint32
	expires time.Time
}

func readTicket(raw, secret []byte, now time.Time) (ticket, bool) {
	var t ticket
	if len(raw) != ticketBytes || raw[0] != ticketVersion {
		return t, false
	}
	if !hmac.Equal(sign(raw[:ticketBody], secret), raw[ticketBody:]) {
		return t, false
	}
	copy(t.room[:], raw[1:9])
	t.seat = raw[9]
	t.epoch = binary.BigEndian.Uint32(raw[10:])
	t.expires = time.Unix(int64(binary.BigEndian.Uint32(raw[14:])), 0)
	if t.seat >= maxSeats && t.seat != audienceSeat {
		return t, false
	}
	return t, now.Before(t.expires)
}

func sign(body, secret []byte) []byte {
	mac := hmac.New(sha256.New, secret)
	mac.Write(body)
	return mac.Sum(nil)[:ticketBytes-ticketBody]
}
