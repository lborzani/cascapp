class_name GameLock
extends Node

## Trava o botão que começa partida de um jogo fora do ar (`Game.is_off`): o
## "Jogar de novo" do fim da partida e o treino de uma abertura.
##
## A partida em andamento termina, e a seguinte já não começa. A resposta do
## servidor costuma chegar com o fim da partida na tela (`Game.record_result`
## pergunta), então o botão escuta em vez de só olhar ao aparecer.
##
## Filho do botão de propósito: sai da árvore com ele, e leva a ligação junto.

var game_id: StringName = &""


static func guard(button: Button, id: StringName) -> void:
	var lock := GameLock.new()
	lock.game_id = id
	button.add_child(lock)


## Para quem reescreve o botão a cada estado (a revanche): chamar por último.
static func apply(button: Button, id: StringName) -> void:
	if Game.is_off(id):
		button.disabled = true
		button.text = "Em manutenção"


func _ready() -> void:
	Account.games_changed.connect(_check)
	_check()


func _check() -> void:
	apply(get_parent(), game_id)
