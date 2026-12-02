extends Area3D

@export var cargas: int = 3

var _y_base := 0.0
var _recogido := false


func _ready():
	add_to_group("extintores")
	_y_base = position.y
	body_entered.connect(_on_body_entered)


func _process(_delta: float):
	var t := Time.get_ticks_msec() * 0.004
	if has_node("Visual"):
		$Visual.position.y = sin(t) * 0.1
		$Visual.rotation.y += 0.015
	if has_node("Etiqueta"):
		$Etiqueta.position.y = 1.65 + sin(t * 1.4) * 0.12


func _on_body_entered(body: Node3D):
	if _recogido:
		return
	if body.is_in_group("jugador") and body.has_method("recoger_extintor"):
		_recogido = true
		body.recoger_extintor(cargas)
		queue_free()
