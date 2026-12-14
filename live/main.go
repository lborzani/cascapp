// Servidor do canal UDP do Cascapp: repassa, dentro de uma sala, o que se
// substitui sozinho (a pose dos pinos, a posição do kart).
//
// Não conhece jogo nem conta, e não fala com o relay. O que precisa chegar (lance,
// largada, resultado) continua no relay (`relay/`), que assina o bilhete de cada
// aparelho. Se este processo cair, as partidas seguem por lá.
package main

import (
	"log"
	"net"
	"os"
	"strconv"
)

func main() {
	port, err := strconv.Atoi(env("PORT", "7777"))
	if err != nil {
		log.Fatal("PORT inválida: ", err)
	}
	secret := os.Getenv("CASCAPP_UDP_SECRET")
	if len(secret) < 32 {
		log.Fatal("CASCAPP_UDP_SECRET ausente ou com menos de 32 caracteres")
	}
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{Port: port})
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("canal UDP ouvindo em %s", conn.LocalAddr())
	log.Fatal(serve(conn, secret))
}

func env(name, fallback string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return fallback
}
