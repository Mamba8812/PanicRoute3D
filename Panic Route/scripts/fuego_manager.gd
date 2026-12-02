extends Node

@export_group("Balanceo del Fuego")
## Segundos antes de que aparezca el primer foco en la cocina.
@export var retraso_inicial = 0.0
## Segundos entre cada avance del fuego una vez terminado el paneo.
@export var intervalo_propagacion = 7.8
## Probabilidad de doble ruta (0.0 = avanza estrictamente de 1 en 1 para no inundar el mapa).
@export_range(0.0, 1.0, 0.05) var probabilidad_doble_ruta = 0.0
## Cuántos turnos resiste una puerta cerrada antes de que el fuego la abra y cruce.
@export var resistencia_puerta_cerrada = 1
## Segundos durante los cuales el fuego prioriza quemar oficinas antes de cerrar el Corredor Sur.
@export var tiempo_proteger_corredor_sur = 45.0

@export_group("Referencias")
@export var escena_fuego: PackedScene
@export var punto_inicial: Node3D

var _encendidos: Array[Node3D] = []
var _presion_puertas: Dictionary = {}
var _enfriamiento_puntos: Dictionary = {}
var _tiempo = 0.0
var _tiempo_partida = 0.0
var _iniciado = false
var _puede_propagar = false


func _ready():
	if escena_fuego == null:
		escena_fuego = load("res://escenas/foco_fuego.tscn")
	# Encender solo el foco inicial dentro de la cocina; la propagación queda pausada hasta terminar el paneo
	if punto_inicial != null and not _iniciado:
		_iniciado = true
		_encender_punto(punto_inicial, 0.0)


func iniciar_propagacion():
	_puede_propagar = true
	_tiempo = 0.0
	_tiempo_partida = 0.0


func _process(delta):
	if not _puede_propagar:
		return

	var cam = get_viewport().get_camera_3d()
	if cam != null and cam.get("_en_paneo") == true:
		return

	var gm = get_tree().get_first_node_in_group("game_manager")
	if gm != null and gm.get("en_paneo") == true:
		return

	_tiempo += delta
	_tiempo_partida += delta

	# Reducir enfriamiento de puntos recién apagados con extintor
	if not _enfriamiento_puntos.is_empty():
		var expirados: Array = []
		for p in _enfriamiento_puntos.keys():
			_enfriamiento_puntos[p] = float(_enfriamiento_puntos[p]) - delta
			if float(_enfriamiento_puntos[p]) <= 0.0:
				expirados.append(p)
		for p in expirados:
			_enfriamiento_puntos.erase(p)

	if _encendidos.is_empty():
		if _tiempo >= intervalo_propagacion and punto_inicial != null and not _enfriamiento_puntos.has(punto_inicial):
			_tiempo = 0.0
			_encender_punto(punto_inicial, 3.0)
		return

	if _tiempo >= intervalo_propagacion:
		_tiempo = 0.0
		var cantidad = 2 if randf() < probabilidad_doble_ruta else 1
		for i in range(cantidad):
			_propagar_siguiente()


func registrar_extincion(punto: Node3D):
	if punto == null:
		return
	_encendidos.erase(punto)
	# Mantener despejada esta zona durante 22 segundos para que el jugador pueda escapar
	_enfriamiento_puntos[punto] = 22.0


func _propagar_siguiente():
	var opciones_libres: Array[Dictionary] = []
	var opciones_puerta: Array[Dictionary] = []

	for origen in _encendidos:
		if not is_instance_valid(origen) or not ("vecinos" in origen):
			continue
		for v_path in origen.vecinos:
			var destino: Node3D = origen.get_node_or_null(v_path)
			if destino == null or _encendidos.has(destino) or _enfriamiento_puntos.has(destino):
				continue
			if _ya_en_lista(opciones_libres, destino) or _ya_en_lista(opciones_puerta, destino):
				continue

			var puerta_cerrada = _buscar_puerta_cerrada_entre(origen, destino)
			if puerta_cerrada == null:
				opciones_libres.append({"origen": origen, "destino": destino})
			else:
				opciones_puerta.append({"origen": origen, "destino": destino, "puerta": puerta_cerrada})

	# Filtrar Corredor Sur durante el tiempo de protección si hay otras rutas disponibles
	if _tiempo_partida < tiempo_proteger_corredor_sur:
		var sin_sur = opciones_libres.filter(func(d): return not d["destino"].get("es_corredor_sur"))
		if not sin_sur.is_empty():
			opciones_libres = sin_sur

	# Retrasar la entrada del fuego a la oficina del primer civil (Punto_OfficeNC) durante los primeros 25s
	if _tiempo_partida < 25.0:
		var sin_office_nc = opciones_libres.filter(func(d): return d["destino"].name != "Punto_OfficeNC")
		if not sin_office_nc.is_empty():
			opciones_libres = sin_office_nc

	# 1. Priorizar caminos libres (un solo foco nuevo por turno)
	if not opciones_libres.is_empty():
		var elegida = opciones_libres[randi() % opciones_libres.size()]
		var dest_node: Node3D = elegida["destino"]
		var preaviso_foco := 2.8
		# Hacer que el fuego que sale al lado de la cocina y hacia el primer civil se genere mucho más lento
		if dest_node.name == "Punto_CorredorN1" or dest_node.name == "Punto_OfficeNC":
			preaviso_foco = 8.5
		_encender_punto(dest_node, preaviso_foco)
		return

	# 2. Si los caminos están frenados por puertas cerradas, presionar/abrir la puerta y avanzar
	if not opciones_puerta.is_empty():
		var op = opciones_puerta[0]
		var puerta = op["puerta"]
		var id_p = puerta.get_instance_id()
		var golpes = _presion_puertas.get(id_p, 0) + 1
		_presion_puertas[id_p] = golpes
		if golpes >= resistencia_puerta_cerrada:
			if puerta.has_method("alternar") and not puerta.get("abierta"):
				puerta.alternar()
			var dest_p: Node3D = op["destino"]
			var preaviso_p := 8.5 if (dest_p.name == "Punto_CorredorN1" or dest_p.name == "Punto_OfficeNC") else 2.8
			_encender_punto(dest_p, preaviso_p)
		return

	# 3. Respaldo anti-bloqueo SOLO cuando ya se propagó por casi todo el mapa (>= 12 focos)
	if _encendidos.size() >= 12:
		_consumir_civil_aislado_si_existe()


func _ya_en_lista(lista: Array[Dictionary], destino: Node3D) -> bool:
	for item in lista:
		if item["destino"] == destino:
			return true
	return false


func _buscar_puerta_cerrada_entre(a: Node3D, b: Node3D) -> Node3D:
	var p1 = Vector2(a.global_position.x, a.global_position.z)
	var p2 = Vector2(b.global_position.x, b.global_position.z)
	for puerta in get_tree().get_nodes_in_group("puertas"):
		if not is_instance_valid(puerta) or puerta.get("abierta"):
			continue
		var centro3d = puerta.to_global(Vector3(0, 0, 0.85)) if puerta is Node3D else puerta.global_position
		var cp = Vector2(centro3d.x, centro3d.z)
		var punto_cercano = Geometry2D.get_closest_point_to_segment(cp, p1, p2)
		if cp.distance_to(punto_cercano) <= 1.8:
			return puerta
	return null


func _consumir_civil_aislado_si_existe():
	for c in get_tree().get_nodes_in_group("civiles"):
		if is_instance_valid(c) and c.get("estado") == 0:
			var marcador = Marker3D.new()
			add_child(marcador)
			marcador.global_position = Vector3(c.global_position.x, 0.0, c.global_position.z)
			_encender_punto(marcador, 3.5)
			return


func _encender_punto(punto: Node3D, preaviso: float):
	_encendidos.append(punto)
	var fuego = escena_fuego.instantiate()
	fuego.tiempo_preaviso = preaviso
	punto.add_child(fuego)
	fuego.position = Vector3.ZERO
