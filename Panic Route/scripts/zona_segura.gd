extends Area3D


func _ready():
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D):
	var gm = get_tree().get_first_node_in_group("game_manager")
	if body.is_in_group("civiles") and body.has_method("evacuar"):
		if body.evacuar():
			if gm != null:
				gm.registrar_rescate()
	elif body.is_in_group("jugador"):
		if gm != null and gm.has_method("set_jugador_en_salida"):
			gm.set_jugador_en_salida(true)


func _on_body_exited(body: Node3D):
	if body.is_in_group("jugador"):
		var gm = get_tree().get_first_node_in_group("game_manager")
		if gm != null and gm.has_method("set_jugador_en_salida"):
			gm.set_jugador_en_salida(false)
