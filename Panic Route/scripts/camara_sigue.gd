extends Camera3D

@export var objetivo: Node3D
@export var distancia = Vector3(0, 14, 5)
@export var distancia_mapa_general = Vector3(0, 31.0, 10.5)
@export var distancia_paneo = Vector3(0, 10.5, 3.8)
@export var suavizado = 4.0
@export var limite_min = Vector2(-18, -12.5)
@export var limite_max = Vector2(18, 12.5)
@export var saltar_paneo_inicial = false

var _en_paneo := true
var _paneo_construido := false
var _paradas_paneo: Array[Dictionary] = []
var _indice_paneo := 0
var _tiempo_parada := 0.0
var _foco_actual := Vector3.ZERO
var _distancia_actual := Vector3(0, 31.0, 10.5)


func _ready():
	top_level = true
	if objetivo == null:
		objetivo = get_tree().get_first_node_in_group("jugador")

	await get_tree().process_frame
	_construir_paneo_inicial()


func _construir_paneo_inicial():
	_paneo_construido = true
	_paradas_paneo.clear()
	if _debe_saltar_paneos():
		_enfocar_objetivo_inmediato()
		_finalizar_paneo()
		return

	var escena = get_tree().current_scene
	if escena == null:
		_finalizar_paneo()
		return

	var gm = get_tree().get_first_node_in_group("game_manager")
	var nom_nivel: String = str(gm.get("nombre_nivel")) if gm != null else "Piso 1"

	# 1. Primero: mostrar el mapa del nivel en general
	_paradas_paneo.append({
		"pos": Vector3(0, 0, 0.5),
		"dist": distancia_mapa_general,
		"sin_clamp": true,
		"duracion": 2.4,
		"icono": "🏢",
		"texto": "1/5 %s — Vista general del edificio (SPACE para omitir)" % nom_nivel,
		"color": Color(0.38, 0.82, 1.0)
	})

	# 2. Segundo: enfocar el punto de origen del fuego dinámicamente desde FuegoManager
	var fm = escena.get_node_or_null("FuegoManager")
	var punto_origen: Node3D = null
	if fm != null and "punto_inicial" in fm and is_instance_valid(fm.punto_inicial):
		punto_origen = fm.punto_inicial
	else:
		punto_origen = escena.get_node_or_null("FuegoManager/Punto_Cocina")
	var pos_fuego := punto_origen.global_position if punto_origen != null else Vector3(2, 0, 0)
	_paradas_paneo.append({
		"pos": pos_fuego,
		"dist": distancia_paneo,
		"duracion": 2.1,
		"icono": "🔥",
		"texto": "2/5 ¡Incendio detectado! Se propagará al iniciar",
		"color": Color(1.0, 0.45, 0.2)
	})

	# 3 y 4. Tercero y Cuarto: enfocar al civil más cercano al fuego y luego a los demás del más cercano al más lejano
	var civiles_nodos = get_tree().get_nodes_in_group("civiles")
	var civiles_validos: Array[Node3D] = []
	for c in civiles_nodos:
		if c is Node3D and is_instance_valid(c):
			civiles_validos.append(c)

	if not civiles_validos.is_empty():
		civiles_validos.sort_custom(func(a: Node3D, b: Node3D):
			return a.global_position.distance_to(pos_fuego) < b.global_position.distance_to(pos_fuego)
		)
		var dur_civil_extra := 0.85 if civiles_validos.size() > 8 else 1.25
		for i in range(civiles_validos.size()):
			var civ: Node3D = civiles_validos[i]
			if i == 0:
				_paradas_paneo.append({
					"nodo": civ,
					"pos": civ.global_position,
					"dist": distancia_paneo,
					"duracion": 1.8,
					"icono": "⚠",
					"texto": "3/5 ¡Prioridad! Civil más cercano al fuego (1/%d)" % civiles_validos.size(),
					"color": Color(1.0, 0.78, 0.18)
				})
			else:
				_paradas_paneo.append({
					"nodo": civ,
					"pos": civ.global_position,
					"dist": distancia_paneo,
					"duracion": dur_civil_extra,
					"icono": "👥",
					"texto": "4/5 Civil por rescatar por cercanía al fuego (%d/%d)" % [i + 1, civiles_validos.size()],
					"color": Color(0.25, 0.88, 1.0)
				})

	# 5. Quinto: enfocar la salida para dejar a los civiles
	var zona_segura: Node3D = escena.get_node_or_null("ZonaSegura")
	var pos_salida := zona_segura.global_position if zona_segura != null else Vector3(17.5, 0, 4)
	_paradas_paneo.append({
		"pos": pos_salida,
		"dist": distancia_paneo,
		"duracion": 2.1,
		"icono": "🏃",
		"texto": "5/5 Llévalos a la Salida de Emergencia (EXIT)",
		"color": Color(0.2, 0.95, 0.55)
	})

	_en_paneo = true
	_indice_paneo = 0
	_tiempo_parada = 0.0
	_foco_actual = Vector3(0, 0, 0.5)
	_distancia_actual = distancia_mapa_general
	look_at_from_position(_foco_actual + _distancia_actual, _foco_actual)
	_notificar_parada_actual()


func _debe_saltar_paneos() -> bool:
	if saltar_paneo_inicial:
		return true
	var cfg = get_node_or_null("/root/ConfigJuego")
	return cfg != null and bool(cfg.get("saltar_paneos"))


func _enfocar_objetivo_inmediato():
	_distancia_actual = distancia
	if objetivo != null and is_instance_valid(objetivo):
		var foco := objetivo.global_position
		foco.x = clamp(foco.x, limite_min.x, limite_max.x)
		foco.z = clamp(foco.z, limite_min.y, limite_max.y)
		_foco_actual = foco
		look_at_from_position(foco + _distancia_actual, foco)
	else:
		global_position = _foco_actual + _distancia_actual


func saltar_paneo():
	if _en_paneo:
		_finalizar_paneo()


func _notificar_parada_actual():
	if _indice_paneo < 0 or _indice_paneo >= _paradas_paneo.size():
		return
	var parada = _paradas_paneo[_indice_paneo]
	var gm = get_tree().get_first_node_in_group("game_manager")
	if gm != null and gm.has_method("notificar_paso_paneo"):
		gm.notificar_paso_paneo(parada["icono"], parada["texto"], parada["color"])


func _finalizar_paneo():
	_en_paneo = false
	var escena = get_tree().current_scene
	if escena != null:
		var fm = escena.get_node_or_null("FuegoManager")
		if fm != null and fm.has_method("iniciar_propagacion"):
			fm.iniciar_propagacion()
	var gm = get_tree().get_first_node_in_group("game_manager")
	if gm != null and gm.has_method("terminar_paneo"):
		gm.terminar_paneo()


func _physics_process(delta):
	if _en_paneo:
		if not _paneo_construido:
			return
		if Input.is_action_just_pressed("pausa"):
			_finalizar_paneo()
			return

		if _indice_paneo >= _paradas_paneo.size():
			_finalizar_paneo()
			return

		var parada = _paradas_paneo[_indice_paneo]
		var pos_objetivo: Vector3 = parada["pos"]
		if parada.has("nodo") and is_instance_valid(parada["nodo"]):
			pos_objetivo = parada["nodo"].global_position

		if not parada.get("sin_clamp", false):
			pos_objetivo.x = clamp(pos_objetivo.x, limite_min.x, limite_max.x)
			pos_objetivo.z = clamp(pos_objetivo.z, limite_min.y, limite_max.y)

		var dist_meta: Vector3 = parada.get("dist", distancia_paneo)
		_foco_actual = _foco_actual.lerp(pos_objetivo, 4.8 * delta)
		_distancia_actual = _distancia_actual.lerp(dist_meta, 4.2 * delta)
		global_position = _foco_actual + _distancia_actual

		_tiempo_parada += delta
		if _tiempo_parada >= float(parada["duracion"]):
			_tiempo_parada = 0.0
			_indice_paneo += 1
			if _indice_paneo < _paradas_paneo.size():
				_notificar_parada_actual()
			else:
				_finalizar_paneo()
		return

	if objetivo == null:
		return
	var foco = objetivo.global_position
	foco.x = clamp(foco.x, limite_min.x, limite_max.x)
	foco.z = clamp(foco.z, limite_min.y, limite_max.y)

	_distancia_actual = _distancia_actual.lerp(distancia, suavizado * delta)
	var destino = foco + _distancia_actual
	global_position = global_position.lerp(destino, suavizado * delta)
