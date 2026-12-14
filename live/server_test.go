package main

import (
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net"
	"net/netip"
	"os"
	"testing"
	"time"
)

const testSecret = "segredo-so-de-teste-com-mais-de-32-caracteres"

var start = time.Unix(1_800_000_000, 0)

type sent struct {
	packet []byte
	to     netip.AddrPort
}

// bench é o servidor sem rede: o relógio anda na mão, e o que ele mandaria fica
// em `sent`.
type bench struct {
	t    *testing.T
	s    *server
	now  time.Time
	sent []sent
}

func newBench(t *testing.T) *bench {
	b := &bench{t: t, now: start}
	b.s = newServer(testSecret, func(packet []byte, to netip.AddrPort) {
		b.sent = append(b.sent, sent{append([]byte(nil), packet...), to})
	})
	return b
}

func (b *bench) put(packet []byte, from netip.AddrPort) []sent {
	b.sent = nil
	b.s.handle(packet, from, b.now)
	for _, out := range b.sent {
		if len(out.packet) > len(packet) {
			b.t.Fatalf("resposta de %d bytes para um pedido de %d", len(out.packet), len(packet))
		}
	}
	return b.sent
}

func at(port uint16) netip.AddrPort {
	return netip.AddrPortFrom(netip.MustParseAddr("192.0.2.1"), port)
}

func signed(roomID, seat byte, epoch uint32, expires time.Time) []byte {
	raw := []byte{ticketVersion, roomID, 0, 0, 0, 0, 0, 0, 0, seat}
	raw = binary.BigEndian.AppendUint32(raw, epoch)
	raw = binary.BigEndian.AppendUint32(raw, uint32(expires.Unix()))
	return append(raw, sign(raw, []byte(testSecret))...)
}

func helloOf(roomID, seat byte, epoch uint32) []byte {
	return append([]byte{typeHello}, signed(roomID, seat, epoch, start.Add(time.Hour))...)
}

func ping(welcomeOrID, proof []byte) []byte {
	packet := append([]byte{typePing}, welcomeOrID...)
	packet = append(packet, proof...)
	return append(packet, 1, 2, 3, 4)
}

func data(id []byte, text string) []byte {
	return append(append([]byte{typeData}, id...), text...)
}

// join faz a entrada inteira: bilhete, prova do endereço e primeiro pong.
func (b *bench) join(roomID, seat byte, epoch uint32, from netip.AddrPort) []byte {
	b.t.Helper()
	got := b.put(helloOf(roomID, seat, epoch), from)
	if len(got) != 1 || got[0].packet[0] != typeWelcome || got[0].to != from {
		b.t.Fatalf("sem welcome: %v", got)
	}
	id, proof := got[0].packet[1:9], got[0].packet[9:17]
	if got = b.put(ping(id, proof), from); len(got) != 1 || got[0].packet[0] != typePong {
		b.t.Fatalf("sem pong: %v", got)
	}
	return id
}

func (b *bench) reach(id []byte, from netip.AddrPort, want ...netip.AddrPort) {
	b.t.Helper()
	got := b.put(data(id, "pose"), from)
	missing := map[netip.AddrPort]bool{}
	for _, addr := range want {
		missing[addr] = true
	}
	for _, out := range got {
		if !missing[out.to] {
			b.t.Fatalf("chegou a %v, fora de %v", out.to, want)
		}
		delete(missing, out.to)
	}
	if len(missing) > 0 {
		b.t.Fatalf("não chegou a %v", missing)
	}
}

func TestTicketsFromRelay(t *testing.T) {
	text, err := os.ReadFile("testdata/tickets.json")
	if err != nil {
		t.Fatal(err)
	}
	var file struct {
		Secret  string
		Tickets []struct {
			Name, Room, Ticket string
			Seat               byte
			Epoch              uint32
			Expires            int64
		}
	}
	if err := json.Unmarshal(text, &file); err != nil || len(file.Tickets) == 0 {
		t.Fatal("exemplos ilegíveis: ", err)
	}
	for _, want := range file.Tickets {
		raw, err := base64.RawURLEncoding.DecodeString(want.Ticket)
		if err != nil {
			t.Fatal(err)
		}
		got, ok := readTicket(raw, []byte(file.Secret), start)
		if hex.EncodeToString(got.room[:]) != want.Room || got.seat != want.Seat ||
			got.epoch != want.Epoch || got.expires.Unix() != want.Expires {
			t.Errorf("%s: lido %+v", want.Name, got)
		}
		if ok != (want.Expires > start.Unix()) {
			t.Errorf("%s: aceito = %v", want.Name, ok)
		}
		// Um bit trocado em qualquer lugar derruba a assinatura.
		for i := range raw {
			raw[i] ^= 1
			if _, ok := readTicket(raw, []byte(file.Secret), start); ok {
				t.Errorf("%s: aceito com o byte %d trocado", want.Name, i)
			}
			raw[i] ^= 1
		}
	}
}

func TestBadHello(t *testing.T) {
	b := newBench(t)
	late := append([]byte{typeHello}, signed(1, 0, 1, start)...)
	seat := append([]byte{typeHello}, signed(1, maxSeats, 1, start.Add(time.Hour))...)
	for name, packet := range map[string][]byte{
		"vazio": {}, "só o tipo": {typeHello}, "vencido": late, "assento que não existe": seat,
		"cortado": helloOf(1, 0, 1)[:30], "lixo": []byte("GET / HTTP/1.1\r\n\r\n"),
		"sessão inventada": data([]byte("12345678"), "x"), "ping curto": {typePing, 1, 2},
	} {
		if got := b.put(packet, at(1)); len(got) != 0 || len(b.s.sessions) != 0 {
			t.Errorf("%s: respondeu %v", name, got)
		}
	}
}

func TestRoomsAndAudience(t *testing.T) {
	b := newBench(t)
	zero := b.join(1, 0, 1, at(10))
	b.join(1, 1, 2, at(11))
	viewer := b.join(1, audienceSeat, 3, at(12))
	other := b.join(2, 0, 1, at(20))

	got := b.put(data(zero, "pose"), at(10))
	if len(got) != 2 || string(got[0].packet) != "\x05\x00pose" {
		t.Fatalf("repasse errado: %v", got)
	}
	b.reach(zero, at(10), at(11), at(12))
	b.reach(viewer, at(12))
	b.reach(other, at(20))
}

func TestAddressNeedsProof(t *testing.T) {
	b := newBench(t)
	zero := b.join(1, 0, 1, at(10))
	one := b.put(helloOf(1, 1, 2), at(11))[0].packet
	id, proof := one[1:9], one[9:17]

	// Entrou mas não provou o endereço: nada vai para ele.
	b.reach(zero, at(10))
	b.put(ping(id, make([]byte, 8)), at(11))
	b.reach(zero, at(10))
	b.put(ping(id, proof), at(11))
	b.reach(zero, at(10), at(11))

	// Do Wi-Fi para o 4G: a prova velha não vale no endereço novo, a nova sim.
	pong := b.put(ping(id, proof), at(99))[0]
	if pong.to != at(99) {
		t.Fatalf("pong foi para %v", pong.to)
	}
	b.reach(zero, at(10), at(11))
	b.put(ping(id, pong.packet[1:9]), at(99))
	b.reach(zero, at(10), at(99))
	b.reach(id, at(99), at(10))
}

func TestSeatChangesHands(t *testing.T) {
	b := newBench(t)
	zero := b.join(1, 0, 1, at(10))
	old := b.join(1, 1, 2, at(11))

	// O mesmo bilhete de novo é a resposta que se perdeu, e não outra sessão.
	if again := b.put(helloOf(1, 1, 2), at(11)); string(again[0].packet[1:9]) != string(old) {
		t.Fatal("o mesmo bilhete abriu outra sessão")
	}
	fresh := b.join(1, 1, 5, at(12))
	b.reach(old, at(11))
	b.reach(fresh, at(12), at(10))
	b.reach(zero, at(10), at(12))
	if got := b.put(helloOf(1, 1, 2), at(11)); len(got) != 0 {
		t.Fatal("o bilhete velho voltou ao assento")
	}

	// Sozinho na sala, a troca não pode perdê-la.
	b.join(3, 0, 1, at(30))
	alone := b.join(3, 0, 2, at(31))
	b.join(3, 1, 3, at(32))
	b.reach(alone, at(31), at(32))
}

func TestPresence(t *testing.T) {
	b := newBench(t)
	zero := b.join(1, 0, 1, at(10))
	b.join(1, 2, 2, at(12))
	b.join(1, audienceSeat, 3, at(13))
	b.put(helloOf(1, 4, 4), at(14)) // sem provar o endereço
	see := func() (byte, byte) {
		pong := b.put(ping(zero, make([]byte, 8)), at(10))[0].packet
		if string(pong[9:13]) != "\x01\x02\x03\x04" {
			t.Fatalf("o relógio voltou trocado: %v", pong)
		}
		return pong[13], pong[14]
	}
	if seats, audience := see(); seats != 0b101 || audience != 1 {
		t.Fatalf("presentes: %b e %d", seats, audience)
	}
	b.now = b.now.Add(presentAfter + time.Millisecond)
	if seats, audience := see(); seats != 0b001 || audience != 0 {
		t.Fatalf("calados há mais de %v: %b e %d", presentAfter, seats, audience)
	}
	b.now = b.now.Add(idleAfter - time.Second)
	b.s.sweep(b.now)
	if len(b.s.sessions) != 1 || len(b.s.rooms) != 1 {
		t.Fatalf("sobraram %d sessões", len(b.s.sessions))
	}
	b.now = b.now.Add(idleAfter + time.Second)
	b.s.sweep(b.now)
	if len(b.s.sessions) != 0 || len(b.s.rooms) != 0 {
		t.Fatal("sala esquecida na memória")
	}
}

func TestLimits(t *testing.T) {
	b := newBench(t)
	zero := b.join(1, 0, 1, at(10))
	b.join(1, 1, 2, at(11))
	b.now = b.now.Add(time.Second)
	through := 0
	for range 3 * maxRate {
		through += len(b.put(data(zero, "x"), at(10)))
	}
	if through != maxRate {
		t.Fatalf("passaram %d de %d por segundo", through, maxRate)
	}
	b.now = b.now.Add(time.Second)
	b.reach(zero, at(10), at(11))

	for i := range uint32(maxAudience + 5) {
		b.put(helloOf(1, audienceSeat, 10+i), at(100))
	}
	if n := len(b.s.sessions); n != 2+maxAudience {
		t.Fatalf("%d sessões", n)
	}

	// O bilhete vence com a sessão aberta.
	b.now = start.Add(time.Hour)
	if got := b.put(data(zero, "x"), at(10)); len(got) != 0 {
		t.Fatal("falou com o bilhete vencido")
	}
}

// O mesmo caminho por sockets de verdade, com um pacote grande demais no meio.
func TestOverTheNetwork(t *testing.T) {
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	done := make(chan error)
	go func() { done <- serve(conn, testSecret) }()

	open := func(seat byte) (*net.UDPConn, []byte) {
		phone, err := net.DialUDP("udp4", nil, conn.LocalAddr().(*net.UDPAddr))
		if err != nil {
			t.Fatal(err)
		}
		phone.SetDeadline(time.Now().Add(5 * time.Second))
		raw := signed(9, seat, uint32(seat)+1, time.Now().Add(time.Hour))
		phone.Write(append([]byte{typeHello}, raw...))
		welcome := receive(t, phone)
		phone.Write(ping(welcome[1:9], welcome[9:17]))
		if pong := receive(t, phone); pong[0] != typePong {
			t.Fatalf("esperava pong: %v", pong)
		}
		return phone, welcome[1:9]
	}
	a, id := open(0)
	b, _ := open(1)
	a.Write(data(id, string(make([]byte, 2*maxPacket))))
	a.Write(data(id, string(make([]byte, maxPacket-sessionHeader))))
	if got := receive(t, b); len(got) != maxPacket-sessionHeader+2 || got[0] != typeData {
		t.Fatalf("chegaram %d bytes", len(got))
	}
	conn.Close()
	if err := <-done; !errors.Is(err, net.ErrClosed) {
		t.Fatal(err)
	}
}

func receive(t *testing.T, conn *net.UDPConn) []byte {
	t.Helper()
	buffer := make([]byte, 4096)
	n, err := conn.Read(buffer)
	if err != nil {
		t.Fatal(err)
	}
	return buffer[:n]
}
