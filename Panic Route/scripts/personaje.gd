extends CharacterBody3D

@export var camara: Camera3D
@export var speed = 3.5
@onready var anim = $Modelo/AnimationPlayer

# Enchufes: otros scripts (las acciones del juego) cambian estas tres variables.
var multiplicador = 1.0     # 1 = rapidez normal, 0.5 = la mitad, 0 = quieto
var empuje = Vector3.ZERO   # velocidad extra en m/s (dash, retroceso)
var accion = ""             # animación de la acción; "" = ninguna

# Fila de rescate: cada civil recogido sigue al último de la fila.
var cola_rescate: Array[Node3D] = []
var rastro: Array[Vector3] = []
var salud = 3
var _invulnerable = 0.0
var cargas_extintor: int = 0
var _cooldown_extintor: float = 0.0
var _tecla_f_antes: bool = false
var _tuvo_extintor: bool = false


func obtener_ultimo_en_fila(civil: Node3D) -> Node3D:
	cola_rescate = cola_rescate.filter(func(n): return is_instance_valid(n))
	var lider: Node3D = self if cola_rescate.is_empty() else cola_rescate[-1]
	if not cola_rescate.has(civil):
		cola_rescate.append(civil)
	return lider


func salir_de_fila(civil: Node3D):
	var idx = cola_rescate.find(civil)
	if idx == -1:
		return
	cola_rescate.remove_at(idx)
	# Re-enlaza al civil que venía detrás con el nuevo líder anterior
	for i in range(cola_rescate.size()):
		var c = cola_rescate[i]
		if is_instance_valid(c):
			c.objetivo = self if i == 0 else cola_rescate[i - 1]


func recibir_dano_fuego(origen_fuego: Vector3):
	if _invulnerable > 0.0 or salud <= 0:
		return
	_invulnerable = 0.55
	salud -= 1
	var dir = (global_position - origen_fuego)
	dir.y = 0.0
	if dir.length() > 0.01:
		empuje = dir.normalized() * 9.5
	else:
		empuje = -global_basis.z * 9.5
	var gm = get_tree().get_first_node_in_group("game_manager")
	if gm != null:
		gm.actualizar_salud(salud)


func recoger_extintor(cantidad: int):
	cargas_extintor += cantidad
	_tuvo_extintor = true
	var gm = get_tree().get_first_node_in_group("game_manager")
	if gm != null and gm.has_method("actualizar_extintor"):
		gm.actualizar_extintor(cargas_extintor, true)


func usar_extintor():
	if _cooldown_extintor > 0.0:
		return
	var gm = get_tree().get_first_node_in_group("game_manager")
	if cargas_extintor <= 0:
		if _tuvo_extintor or not get_tree().get_nodes_in_group("extintores").is_empty():
			if gm != null and gm.has_method("mostrar_alerta_custom"):
				gm.mostrar_alerta_custom("🧯", "¡Sin cargas! Recoge un extintor en el mapa.", Color(1.0, 0.55, 0.2))
		return

	var frente := -global_basis.z
	frente.y = 0.0
	frente = frente.normalized() if frente.length() > 0.01 else Vector3.FORWARD
	var centro_chorro := global_position + frente * 2.2

	var apagados := 0
	for foco in get_tree().get_nodes_in_group("focos_fuego"):
		if not is_instance_valid(foco) or not (foco is Node3D):
			continue
		var d_jugador := Vector2(global_position.x, global_position.z).distance_to(Vector2(foco.global_position.x, foco.global_position.z))
		var d_chorro := Vector2(centro_chorro.x, centro_chorro.z).distance_to(Vector2(foco.global_position.x, foco.global_position.z))
		if d_jugador <= 4.8 or d_chorro <= 4.2:
			if foco.has_method("extinguir") and foco.extinguir():
				apagados += 1

	_crear_espuma_extintor(frente)
	_cooldown_extintor = 0.55

	if apagados > 0:
		cargas_extintor = maxi(0, cargas_extintor - 1)
		if gm != null and gm.has_method("actualizar_extintor"):
			gm.actualizar_extintor(cargas_extintor, false)
		if gm != null and gm.has_method("mostrar_alerta_custom"):
			gm.mostrar_alerta_custom("🧯", "¡Fuego apagado! Te quedan %d carga(s) de extintor." % cargas_extintor, Color(0.25, 0.92, 1.0))
	else:
		if gm != null and gm.has_method("mostrar_alerta_custom"):
			gm.mostrar_alerta_custom("🧯", "Acércate más al fuego para apagarlo con [F].", Color(0.75, 0.9, 1.0))


func _crear_espuma_extintor(direccion: Vector3):
	var escena = get_tree().current_scene
	if escena == null:
		return
	var particulas = CPUParticles3D.new()
	particulas.one_shot = true
	particulas.explosiveness = 0.78
	particulas.amount = 36
	particulas.lifetime = 0.65
	particulas.direction = Vector3(direccion.x, 0.15, direccion.z).normalized()
	particulas.spread = 32.0
	particulas.gravity = Vector3(0, -1.2, 0)
	particulas.initial_velocity_min = 4.5
	particulas.initial_velocity_max = 8.5
	particulas.scale_amount_min = 0.4
	particulas.scale_amount_max = 1.05

	var mat = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.86, 0.97, 1.0, 0.88)

	var esfera = SphereMesh.new()
	esfera.radius = 0.24
	esfera.height = 0.48
	esfera.material = mat
	particulas.mesh = esfera

	escena.add_child(particulas)
	particulas.global_position = global_position + Vector3(0, 1.05, 0) + direccion * 0.55
	particulas.emitting = true
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(particulas):
			particulas.queue_free()
	)


func _ready():
	add_to_group("jugador")
	if camara == null:
		camara = get_viewport().get_camera_3d()


func _physics_process(delta):
	if _invulnerable > 0.0:
		_invulnerable -= delta
		# Parpadeo visual del modelo al quemarse
		$Modelo.visible = int(_invulnerable * 20.0) % 2 == 0
	else:
		$Modelo.visible = true
	empuje = empuje.lerp(Vector3.ZERO, 6.0 * delta)
	velocity += get_gravity() * delta

	var gm = get_tree().get_first_node_in_group("game_manager")
	var cam_activa = get_viewport().get_camera_3d()
	if (gm != null and gm.get("en_paneo") == true) or (cam_activa != null and cam_activa.get("_en_paneo") == true):
		velocity.x = 0.0
		velocity.z = 0.0
		anim.play("idle")
		move_and_slide()
		return

	if _cooldown_extintor > 0.0:
		_cooldown_extintor -= delta
	var f_ahora := Input.is_key_pressed(KEY_F)
	if f_ahora and not _tecla_f_antes:
		usar_extintor()
	_tecla_f_antes = f_ahora

	var input_dir = Input.get_vector("move_left", "move_right",
		"move_up", "move_down")
	var entrada = Vector3(input_dir.x, 0.0, input_dir.y)
	var direction = entrada
	if camara != null:
		direction = camara.global_basis * entrada
	direction.y = 0.0
	direction = direction.normalized()

	velocity.x = direction.x * speed * multiplicador + empuje.x
	velocity.z = direction.z * speed * multiplicador + empuje.z

	if direction.length() > 0:
		basis = Basis.looking_at(direction)
	if accion != "":
		anim.play(accion)
	elif direction.length() > 0:
		anim.play("walk")
	else:
		anim.play("idle")

	move_and_slide()
	if rastro.is_empty() or Vector2(global_position.x, global_position.z).distance_to(Vector2(rastro[-1].x, rastro[-1].z)) >= 0.45:
		rastro.append(global_position)
		if rastro.size() > 45:
			rastro.pop_front()
	_prueba()


# ---------------------------------------------------------------------------
# PRUEBAS AUTOMÁTICAS. En el Inspector del Personaje elijan "Prueba"
# (y, si la prueba usa una acción, escriban su nombre en "Accion Prueba").
# ---------------------------------------------------------------------------
@export_enum("Ninguna", "Avanzar 60 cuadros", "Avanzar 60 y soltar", "Avanzar y la acción desde el cuadro 30", "Mantener la acción 2 s", "Avanzar con la acción 60 cuadros", "Diagonal W+D 60 cuadros") var prueba = 0
@export var accion_prueba = ""
var _cuadro = 0
var _termino = false
var _y_max = 0.0
var _cuadro_max = 0


func _prueba():
	if prueba == 0 or _termino:
		return
	_cuadro += 1
	var avanzar = "move_up"
	var lado = "move_right"
	if _cuadro == 1:
		if prueba <= 3 or prueba == 5:
			_apretar(avanzar)
		if prueba == 4 or prueba == 5:
			_apretar(accion_prueba)
		if prueba == 6:
			_apretar(avanzar)
			_apretar(lado)
		return
	var n = _cuadro - 1
	if prueba == 3 and n == 30:
		_apretar(accion_prueba)
	if prueba == 2 and n == 60:
		Input.action_release(avanzar)
	var marcas = []
	if prueba == 1 or prueba == 5:
		marcas = [1, 2, 3, 5, 10, 15, 20, 30, 60]
	elif prueba == 2:
		marcas = [59, 60, 61, 62, 63, 65, 70, 80, 90]
	elif prueba == 3:
		marcas = [29, 30, 31, 32, 33, 35, 40, 45, 50, 60, 75, 90]
	elif prueba == 6:
		marcas = [1, 30, 60]
	else:
		marcas = [1, 15, 30, 45, 60, 75, 90, 105, 120, 135, 150]
	if n in marcas:
		print("[prueba] cuadro ", n, ": ", _resumen())
	_cambios(n)
	if global_position.y > _y_max + 0.0001:
		_y_max = global_position.y
		_cuadro_max = n
	if n == marcas[-1]:
		Input.action_release(avanzar)
		Input.action_release(lado)
		_soltar(accion_prueba)
		_termino = true
		if _y_max > 0.01:
			print("[prueba] altura máxima ", snappedf(_y_max, 0.01), " en el cuadro ", _cuadro_max)


func _resumen():
	var t = "posición " + str(global_position.snappedf(0.01))
	t += " · rapidez " + str(snappedf(Vector2(velocity.x, velocity.z).length(), 0.01))
	t += " · y " + str(snappedf(global_position.y, 0.01))
	t += " · animación " + str(anim.current_animation)
	for nodo in _con_estado():
		t += " · " + str(nodo.name) + ".estado " + _nombre(nodo)
	return t


var _antes = {}


func _cambios(n):
	for nodo in _con_estado():
		var e = _nombre(nodo)
		if _antes.has(nodo) and _antes[nodo] != e:
			print("[prueba] cuadro ", n, ": ", nodo.name, ".estado cambia a ", e)
		_antes[nodo] = e


func _con_estado():
	var lista = []
	for nodo in [self] + get_children() + get_tree().get_nodes_in_group("probar"):
		if nodo.get_script() != null and "estado" in nodo:
			lista.append(nodo)
	return lista


func _nombre(nodo):
	var nombres = nodo.get_script().get_script_constant_map().get("Estado", {})
	for k in nombres:
		if nombres[k] == nodo.estado:
			return k
	return str(nodo.estado)


func _apretar(a):
	if a == "":
		print("[prueba] escriban el nombre de la acción en 'Accion Prueba'")
	elif not InputMap.has_action(a):
		print("[prueba] falta la acción '", a, "' en el Input Map")
	else:
		Input.action_press(a)


func _soltar(a):
	if a != "" and InputMap.has_action(a):
		Input.action_release(a)
