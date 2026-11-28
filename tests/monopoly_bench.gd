extends Node

## Quanto a maquete de cidade custa para desenhar o tabuleiro do Metrópole.
##
##   godot --path . res://tests/monopoly_bench.tscn
##
## Mede o tempo de GPU e de CPU de render da janela 3D do tabuleiro, quadro a
## quadro, com a cidade ligada e desligada na mesma cena. Sem trava de FPS, numa
## janela do tamanho de um celular deitado (2400x1080). O número absoluto é do PC;
## o que vale é a diferença entre as duas rodadas.
##
## Três janelas de medida (com, sem, com) para a deriva da placa (aquecimento,
## relógio) aparecer e não ser lida como custo da cidade.

const Stage := preload("res://tests/shot_stage.gd")
const MATCH_SCENE := "res://scenes/monopoly_match.tscn"
const WARMUP := 1.5
const WINDOW := 3.0
const PLAN := [true, false, true, false]

var _root: Control = null
var _board: MonopolyBoard3D = null
var _rid := RID()
var _phase := -1
var _clock := 0.0
var _gpu := PackedFloat32Array()
var _cpu := PackedFloat32Array()
var _frames := 0


func _ready() -> void:
	var stage := Stage.make(self, Vector2i(2400, 1080))
	Engine.max_fps = 0
	Game.start_hotseat(Game.MONOPOLY)
	Game.table_size = 4
	_root = load(MATCH_SCENE).instantiate()
	stage.add_child(_root)
	_board = _root._board
	var state: MatchState = _root._state
	# Construção em vários grupos, para as torres do miolo existirem.
	for tile in [1, 3, 6, 8, 9, 16, 18, 19, 31, 32, 34]:
		state.meta[MonopolyRules.OWNER][tile] = 0
		state.meta[MonopolyRules.HOUSES][tile] = 3
	_root._refresh()
	_rid = _board.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_rid, true)


func _process(delta: float) -> void:
	_clock += delta
	if _phase < 0:
		if _clock >= WARMUP:
			_start(0)
		return
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(_rid))
	_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(_rid))
	_frames += 1
	if _clock < WINDOW:
		return
	print("cidade=%s  quadros=%d  gpu=%.3f ms (mediana %.3f)  cpu=%.3f ms  fps=%.0f" % [
		"sim" if PLAN[_phase] else "não", _frames, _mean(_gpu), _median(_gpu), _mean(_cpu),
		_frames / _clock,
	])
	if _phase + 1 >= PLAN.size():
		get_tree().quit()
		return
	_start(_phase + 1)


func _start(phase: int) -> void:
	_phase = phase
	_board._city.visible = PLAN[phase]
	_clock = 0.0
	_frames = 0
	_gpu.clear()
	_cpu.clear()


static func _mean(values: PackedFloat32Array) -> float:
	var total := 0.0
	for value in values:
		total += value
	return total / maxf(1.0, values.size())


static func _median(values: PackedFloat32Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2] if not sorted.is_empty() else 0.0
