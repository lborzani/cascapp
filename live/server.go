package main

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"net"
	"net/netip"
	"time"
)

// Os pacotes. O primeiro byte é o tipo, os números são big-endian.
//
//	aparelho -> servidor
//	  hello  1 | bilhete 34
//	  ping   3 | sessão 8 | prova 8 | relógio 4
//	  data   5 | sessão 8 | o que o jogo quiser
//
//	servidor -> aparelho
//	  welcome 2 | sessão 8 | prova 8
//	  pong    4 | prova 8 | relógio 4 | assentos no canal (bits) 1 | espectadores 1
//	  data    5 | assento de quem mandou 1 | o que o jogo mandou
//
// A resposta nunca é maior que o pedido, e um endereço só recebe os dados da sala
// depois de devolver a prova mandada para ele. Sem isso, quem forja o endereço de
// origem usaria este servidor para inundar outra pessoa.
const (
	typeHello   = 1
	typeWelcome = 2
	typePing    = 3
	typePong    = 4
	typeData    = 5

	sessionHeader = 9
	pingBytes     = sessionHeader + 8 + 4

	maxPacket = 1200
	// 15 quadros por segundo é o boliche; 30 mais os pings é o teto previsto.
	maxRate      = 60
	maxSessions  = 2000
	maxAudience  = 16
	idleAfter    = 15 * time.Second
	presentAfter = 3 * time.Second
	sweepEvery   = time.Second
)

type session struct {
	room *room
	seat byte
	// Cresce a cada bilhete da sala; o maior do assento é o dono dele.
	epoch   uint32
	expires time.Time
	// Para onde vão os dados. Vazio até a primeira prova.
	addr     netip.AddrPort
	seen     time.Time
	rateFrom time.Time
	rate     int
}

type room struct {
	id       [8]byte
	sessions map[uint64]*session
	// O maior número de ocupação visto em cada assento: bilhete mais velho é recusado.
	epochs [maxSeats]uint32
}

// server roda num laço só: um pacote por vez, sem trava nenhuma.
//
// ponytail: um núcleo. Dá para dezenas de milhares de pacotes por segundo, e mil
// salas de boliche são 15 mil; acima disso, um laço por sala.
type server struct {
	secret   []byte
	proofKey []byte
	sessions map[uint64]*session
	rooms    map[[8]byte]*room
	send     func([]byte, netip.AddrPort)
	out      [maxPacket]byte
}

func newServer(secret string, send func([]byte, netip.AddrPort)) *server {
	key := make([]byte, 32)
	rand.Read(key)
	return &server{
		secret:   []byte(secret),
		proofKey: key,
		sessions: map[uint64]*session{},
		rooms:    map[[8]byte]*room{},
		send:     send,
	}
}

func serve(conn *net.UDPConn, secret string) error {
	s := newServer(secret, func(packet []byte, to netip.AddrPort) {
		conn.WriteToUDPAddrPort(packet, to)
	})
	var in [maxPacket + 1]byte
	swept := time.Now()
	for {
		conn.SetReadDeadline(swept.Add(sweepEvery))
		n, from, err := conn.ReadFromUDPAddrPort(in[:])
		if errors.Is(err, net.ErrClosed) {
			return err
		}
		now := time.Now()
		// Os outros erros são de um pacote só (destino que sumiu, pacote grande
		// demais no Windows): o próximo ainda vale.
		if err == nil && n <= maxPacket {
			s.handle(in[:n], from, now)
		}
		if now.Sub(swept) >= sweepEvery {
			s.sweep(now)
			swept = now
		}
	}
}

func (s *server) handle(packet []byte, from netip.AddrPort, now time.Time) {
	if len(packet) == 0 {
		return
	}
	if packet[0] == typeHello {
		s.hello(packet[1:], from, now)
		return
	}
	if len(packet) < sessionHeader {
		return
	}
	id := binary.BigEndian.Uint64(packet[1:])
	who := s.sessions[id]
	if who == nil || !now.Before(who.expires) || !who.allow(now) {
		return
	}
	switch packet[0] {
	case typePing:
		if len(packet) == pingBytes {
			who.seen = now
			s.ping(id, who, packet[sessionHeader:], from, now)
		}
	case typeData:
		if who.seat != audienceSeat {
			who.seen = now
			s.forward(who, packet[sessionHeader:])
		}
	}
}

// hello abre a sessão do bilhete. O mesmo bilhete de novo devolve a mesma sessão:
// a resposta se perdeu, e o aparelho está repetindo o pedido.
func (s *server) hello(raw []byte, from netip.AddrPort, now time.Time) {
	t, ok := readTicket(raw, s.secret, now)
	if !ok {
		return
	}
	r := s.rooms[t.room]
	if r != nil {
		for id, who := range r.sessions {
			if who.seat == t.seat && who.epoch == t.epoch {
				s.welcome(id, from)
				return
			}
		}
		if t.seat != audienceSeat && t.epoch < r.epochs[t.seat] {
			return
		}
	}
	if len(s.sessions) >= maxSessions {
		return
	}
	if r == nil {
		r = &room{id: t.room, sessions: map[uint64]*session{}}
		s.rooms[t.room] = r
	}
	if t.seat == audienceSeat {
		if _, audience := r.present(time.Time{}); audience >= maxAudience {
			return
		}
	} else {
		for id, who := range r.sessions {
			if who.seat == t.seat {
				s.drop(id, who)
			}
		}
		// `drop` apaga a sala que ficou vazia.
		s.rooms[t.room] = r
		r.epochs[t.seat] = t.epoch
	}
	var raw8 [8]byte
	rand.Read(raw8[:])
	id := binary.BigEndian.Uint64(raw8[:])
	who := &session{room: r, seat: t.seat, epoch: t.epoch, expires: t.expires, seen: now}
	s.sessions[id] = who
	r.sessions[id] = who
	s.welcome(id, from)
}

func (s *server) welcome(id uint64, to netip.AddrPort) {
	out := append(s.out[:0], typeWelcome)
	out = binary.BigEndian.AppendUint64(out, id)
	out = append(out, s.proof(id, to)...)
	s.send(out, to)
}

// ping mantém a sessão viva e é onde o endereço muda: do Wi-Fi para o 4G, o
// primeiro ping do endereço novo recebe a prova dele, e o segundo a devolve.
func (s *server) ping(id uint64, who *session, body []byte, from netip.AddrPort, now time.Time) {
	proof := s.proof(id, from)
	if hmac.Equal(body[:8], proof) {
		who.addr = from
	}
	seats, audience := who.room.present(now.Add(-presentAfter))
	out := append(s.out[:0], typePong)
	out = append(out, proof...)
	out = append(out, body[8:12]...)
	out = append(out, seats, audience)
	s.send(out, from)
}

func (s *server) forward(who *session, payload []byte) {
	out := append(s.out[:0], typeData, who.seat)
	out = append(out, payload...)
	for _, other := range who.room.sessions {
		if other != who && other.addr.IsValid() {
			s.send(out, other.addr)
		}
	}
}

// present diz quem está no canal de verdade: com o endereço provado e visto desde
// `since`. Quem manda usa isto para saber se alguém ainda depende do relay.
// Com `since` zero, conta todos os espectadores, provados ou não.
func (r *room) present(since time.Time) (seats, audience byte) {
	for _, who := range r.sessions {
		if !since.IsZero() && (!who.addr.IsValid() || who.seen.Before(since)) {
			continue
		}
		if who.seat == audienceSeat {
			audience++
		} else {
			seats |= 1 << who.seat
		}
	}
	return seats, audience
}

// proof é a prova de um endereço: só quem recebe pacotes nele a conhece.
func (s *server) proof(id uint64, addr netip.AddrPort) []byte {
	mac := hmac.New(sha256.New, s.proofKey)
	mac.Write(binary.BigEndian.AppendUint64(nil, id))
	text, _ := addr.MarshalBinary()
	mac.Write(text)
	return mac.Sum(nil)[:8]
}

func (w *session) allow(now time.Time) bool {
	if now.Sub(w.rateFrom) >= time.Second {
		w.rateFrom = now
		w.rate = 0
	}
	w.rate++
	return w.rate <= maxRate
}

func (s *server) sweep(now time.Time) {
	for id, who := range s.sessions {
		if now.Sub(who.seen) > idleAfter || !now.Before(who.expires) {
			s.drop(id, who)
		}
	}
}

func (s *server) drop(id uint64, who *session) {
	delete(s.sessions, id)
	delete(who.room.sessions, id)
	if len(who.room.sessions) == 0 {
		delete(s.rooms, who.room.id)
	}
}
