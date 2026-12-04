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

var progreso_atmosfera: float = 0.0
var _ultimo_progreso_aplicado: float = -1.0
var _total_puntos_fuego: int = 0
var _atmosfera_lista: bool = false
var _env_copia: Environment = null
var _env_orig_bg: Color = Color.BLACK
var _env_orig_amb_color: Color = Color.WHITE
var _env_orig_amb_energy: float = 0.5
var _sky_mat_copia: ProceduralSkyMaterial = null
var _sky_orig_top: Color = Color.BLACK
var _sky_orig_hor: Color = Color.BLACK
var _sky_orig_gbot: Color = Color.BLACK
var _sky_orig_ghor: Color = Color.BLACK
var _dir_luz: DirectionalLight3D = null
var _dir_orig_color: Color = Color.WHITE
var _dir_orig_energy: float = 0.45
var _luces_mapa: Array[Dictionary] = []
var _materiales_entorno: Array[Dictionary] = []
var _materiales_shader_piso: Array[Dictionary] = []


func _ready():
	if escena_fuego == null:
		escena_fuego = load("res://escenas/foco_fuego.tscn")
	# Encender solo el foco inicial dentro de la cocina; la propagación queda pausada hasta terminar el paneo
	if punto_inicial != null and not _iniciado:
		_iniciado = true
		_encender_punto(punto_inicial, 0.0)
	call_deferred("_preparar_atmosfera")


func iniciar_propagacion():
	_puede_propagar = true
	_tiempo = 0.0
	_tiempo_partida = 0.0


func _process(delta):
	_actualizar_atmosfera(delta)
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


func _preparar_atmosfera():
	_total_puntos_fuego = 0
	for c in get_children():
		if c is Marker3D:
			_total_puntos_fuego += 1

	var escena := get_tree().current_scene
	if escena == null:
		escena = get_parent()
	if escena == null:
		return

	var world_env := escena.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env != null and world_env.environment != null:
		_env_copia = world_env.environment.duplicate()
		world_env.environment = _env_copia
		_env_orig_bg = _env_copia.background_color
		_env_orig_amb_color = _env_copia.ambient_light_color
		_env_orig_amb_energy = _env_copia.ambient_light_energy
		_env_copia.glow_hdr_threshold = 1.0
		if _env_copia.sky != null:
			_env_copia.sky = _env_copia.sky.duplicate()
			if _env_copia.sky.sky_material is ProceduralSkyMaterial:
				_sky_mat_copia = _env_copia.sky.sky_material.duplicate()
				_env_copia.sky.sky_material = _sky_mat_copia
				_sky_orig_top = _sky_mat_copia.sky_top_color
				_sky_orig_hor = _sky_mat_copia.sky_horizon_color
				_sky_orig_gbot = _sky_mat_copia.ground_bottom_color
				_sky_orig_ghor = _sky_mat_copia.ground_horizon_color

	_dir_luz = escena.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if _dir_luz != null:
		_dir_orig_color = _dir_luz.light_color
		_dir_orig_energy = _dir_luz.light_energy

	_luces_mapa.clear()
	var luces_nodo := escena.get_node_or_null("LucesMapa")
	if luces_nodo != null:
		for hijo in luces_nodo.get_children():
			if hijo is OmniLight3D:
				var meta_col := Color(1.0, 0.62, 0.34, 1.0)
				if "Cocina" in hijo.name:
					meta_col = Color(1.0, 0.48, 0.2, 1.0)
				elif "Reception" in hijo.name or "Lobby" in hijo.name or "Sistemas" in hijo.name:
					meta_col = Color(1.0, 0.56, 0.28, 1.0)
				elif "Bano" in hijo.name:
					meta_col = Color(1.0, 0.68, 0.4, 1.0)
				_luces_mapa.append({
					"luz": hijo,
					"orig_color": hijo.light_color,
					"orig_energy": hijo.light_energy,
					"meta_color": meta_col,
					"meta_energy": hijo.light_energy * 0.68
				})

	_materiales_entorno.clear()
	_materiales_shader_piso.clear()
	var cache_mats: Dictionary = {}

	var suelo_mesh := escena.get_node_or_null("NavigationRegion3D/Suelo/MeshInstance3D") as MeshInstance3D
	if suelo_mesh != null:
		var mat_suelo := suelo_mesh.get_surface_override_material(0)
		if mat_suelo is StandardMaterial3D:
			var dup_suelo := _registrar_material_entorno(mat_suelo, cache_mats, Color(0.35, 0.275, 0.25, 1.0), 0.87)
			suelo_mesh.set_surface_override_material(0, dup_suelo)
		elif mat_suelo is ShaderMaterial:
			var dup_suelo_sh := _registrar_shader_piso(mat_suelo, cache_mats, Color(0.34, 0.27, 0.25, 1.0), Color(0.29, 0.23, 0.21, 1.0), Color(0.14, 0.11, 0.1, 1.0), 0.86)
			suelo_mesh.set_surface_override_material(0, dup_suelo_sh)

	var paredes_nodo := escena.get_node_or_null("NavigationRegion3D/Paredes")
	if paredes_nodo != null:
		for hijo in paredes_nodo.get_children():
			if hijo is CSGBox3D and hijo.material is StandardMaterial3D:
				hijo.material = _registrar_material_entorno(hijo.material, cache_mats, Color(0.495, 0.415, 0.385, 1.0), 0.80)

	var muebles_nodo := escena.get_node_or_null("NavigationRegion3D/Muebles")
	if muebles_nodo != null:
		for hijo in muebles_nodo.get_children():
			var mesh_mueble := hijo as MeshInstance3D
			if mesh_mueble != null:
				if mesh_mueble.name.begins_with("Espejo_"):
					var mat_esp: Material = mesh_mueble.get_surface_override_material(1)
					if mat_esp is StandardMaterial3D:
						mesh_mueble.set_surface_override_material(1, _registrar_material_entorno(mat_esp, cache_mats, Color(0.55, 0.44, 0.4, 1.0), mat_esp.roughness))
				elif mesh_mueble.name.begins_with("Lampara_"):
					var mat_lamp: Material = mesh_mueble.get_surface_override_material(0)
					if mat_lamp is StandardMaterial3D:
						var dup_lamp := _registrar_material_entorno(mat_lamp, cache_mats, Color(1.0, 0.78, 0.46, 1.0), mat_lamp.roughness, true, Color(1.0, 0.58, 0.22, 1.0))
						mesh_mueble.set_surface_override_material(0, dup_lamp)
				elif mesh_mueble.name.begins_with("SueloBano"):
					var mat_bano: Material = mesh_mueble.get_surface_override_material(0)
					if mat_bano is StandardMaterial3D:
						mesh_mueble.set_surface_override_material(0, _registrar_material_entorno(mat_bano, cache_mats, Color(0.52, 0.44, 0.4, 1.0), 0.65))
					elif mat_bano is ShaderMaterial:
						mesh_mueble.set_surface_override_material(0, _registrar_shader_piso(mat_bano, cache_mats, Color(0.54, 0.45, 0.41, 1.0), Color(0.49, 0.4, 0.37, 1.0), Color(0.24, 0.19, 0.18, 1.0), 0.7))
				continue
			for sub in hijo.get_children():
				var sub_mesh := sub as MeshInstance3D
				if sub_mesh != null and sub_mesh.name.begins_with("SueloBano"):
					var mat_sub: Material = sub_mesh.get_surface_override_material(0)
					if mat_sub is StandardMaterial3D:
						sub_mesh.set_surface_override_material(0, _registrar_material_entorno(mat_sub, cache_mats, Color(0.52, 0.44, 0.4, 1.0), 0.65))
					elif mat_sub is ShaderMaterial:
						sub_mesh.set_surface_override_material(0, _registrar_shader_piso(mat_sub, cache_mats, Color(0.54, 0.45, 0.41, 1.0), Color(0.49, 0.4, 0.37, 1.0), Color(0.24, 0.19, 0.18, 1.0), 0.7))

	_atmosfera_lista = true
	_aplicar_atmosfera(0.0)


func _registrar_shader_piso(mat: ShaderMaterial, cache: Dictionary, meta_a: Color, meta_b: Color, meta_grout: Color, meta_rough: float) -> ShaderMaterial:
	if cache.has(mat):
		return cache[mat]
	var dup := mat.duplicate() as ShaderMaterial
	cache[mat] = dup
	var orig_a = dup.get_shader_parameter("tile_color_a")
	var orig_b = dup.get_shader_parameter("tile_color_b")
	var orig_g = dup.get_shader_parameter("grout_color")
	var orig_r = dup.get_shader_parameter("tile_roughness")
	_materiales_shader_piso.append({
		"mat": dup,
		"orig_a": orig_a if orig_a is Color else Color(0.53, 0.52, 0.5, 1.0),
		"meta_a": meta_a,
		"orig_b": orig_b if orig_b is Color else Color(0.47, 0.46, 0.44, 1.0),
		"meta_b": meta_b,
		"orig_g": orig_g if orig_g is Color else Color(0.22, 0.21, 0.21, 1.0),
		"meta_g": meta_grout,
		"orig_r": float(orig_r) if orig_r != null else 0.58,
		"meta_r": meta_rough
	})
	return dup


func _registrar_material_entorno(mat: StandardMaterial3D, cache: Dictionary, meta_color: Color, meta_rough: float, cambiar_emision: bool = false, meta_emision: Color = Color.BLACK) -> StandardMaterial3D:
	if cache.has(mat):
		return cache[mat]
	var dup := mat.duplicate() as StandardMaterial3D
	cache[mat] = dup
	_materiales_entorno.append({
		"mat": dup,
		"orig_color": dup.albedo_color,
		"meta_color": meta_color,
		"orig_rough": dup.roughness,
		"meta_rough": meta_rough,
		"cambiar_emision": cambiar_emision,
		"orig_emision": dup.emission,
		"meta_emision": meta_emision
	})
	return dup


func _actualizar_atmosfera(delta: float):
	if not _atmosfera_lista:
		return
	var meta_progreso := 0.0
	if _total_puntos_fuego > 1:
		var activos := _encendidos.size()
		var meta_activos := maxf(2.0, float(_total_puntos_fuego) * 0.65)
		meta_progreso = clampf(float(activos - 1) / (meta_activos - 1.0), 0.0, 1.0)

	progreso_atmosfera = lerpf(progreso_atmosfera, meta_progreso, clampf(delta * 1.35, 0.0, 1.0))
	if absf(progreso_atmosfera - _ultimo_progreso_aplicado) >= 0.0005:
		_aplicar_atmosfera(progreso_atmosfera)


func _aplicar_atmosfera(t: float):
	_ultimo_progreso_aplicado = t

	if _env_copia != null:
		_env_copia.background_color = _env_orig_bg.lerp(Color(0.088, 0.032, 0.023, 1.0), t)
		_env_copia.ambient_light_color = _env_orig_amb_color.lerp(Color(0.57, 0.28, 0.155, 1.0), t)
		_env_copia.ambient_light_energy = lerpf(_env_orig_amb_energy, 0.45, t)
		_env_copia.glow_enabled = t > 0.01
		_env_copia.glow_intensity = lerpf(0.0, 0.55, t)
		_env_copia.glow_bloom = lerpf(0.0, 0.14, t)

	if _sky_mat_copia != null:
		_sky_mat_copia.sky_top_color = _sky_orig_top.lerp(Color(0.075, 0.026, 0.021, 1.0), t)
		_sky_mat_copia.sky_horizon_color = _sky_orig_hor.lerp(Color(0.27, 0.088, 0.032, 1.0), t)
		_sky_mat_copia.ground_bottom_color = _sky_orig_gbot.lerp(Color(0.045, 0.018, 0.014, 1.0), t)
		_sky_mat_copia.ground_horizon_color = _sky_orig_ghor.lerp(Color(0.21, 0.072, 0.028, 1.0), t)

	if _dir_luz != null:
		_dir_luz.light_color = _dir_orig_color.lerp(Color(0.85, 0.41, 0.195, 1.0), t)
		_dir_luz.light_energy = lerpf(_dir_orig_energy, 0.46, t)

	for item in _luces_mapa:
		var luz: OmniLight3D = item["luz"]
		if is_instance_valid(luz):
			luz.light_color = item["orig_color"].lerp(item["meta_color"], t)
			luz.light_energy = lerpf(item["orig_energy"], item["meta_energy"], t)

	for entry in _materiales_entorno:
		var mat: StandardMaterial3D = entry["mat"]
		mat.albedo_color = entry["orig_color"].lerp(entry["meta_color"], t)
		mat.roughness = lerpf(entry["orig_rough"], entry["meta_rough"], t)
		if entry["cambiar_emision"]:
			mat.emission = entry["orig_emision"].lerp(entry["meta_emision"], t)

	for s_entry in _materiales_shader_piso:
		var sh_mat: ShaderMaterial = s_entry["mat"]
		sh_mat.set_shader_parameter("tile_color_a", s_entry["orig_a"].lerp(s_entry["meta_a"], t))
		sh_mat.set_shader_parameter("tile_color_b", s_entry["orig_b"].lerp(s_entry["meta_b"], t))
		sh_mat.set_shader_parameter("grout_color", s_entry["orig_g"].lerp(s_entry["meta_g"], t))
		sh_mat.set_shader_parameter("tile_roughness", lerpf(s_entry["orig_r"], s_entry["meta_r"], t))
