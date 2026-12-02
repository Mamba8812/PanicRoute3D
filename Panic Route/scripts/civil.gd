extends CharacterBody3D

enum Estado { ESPERANDO, SIGUIENDO, EVACUADO, ELIMINADO }

@export var objetivo: Node3D
@export var rapidez = 3.85
@export var distancia_parada = 1.15
@export var radio_separacion = 0.7

@onready var anim = $Modelo/AnimationPlayer
@onready var nav_agent: NavigationAgent3D = get_node_or_null("NavigationAgent3D")
@onready var zona_recogida: Area3D = get_node_or_null("ZonaRecogida")
@onready var icono_alerta: Node3D = get_node_or_null("IconoAlerta")

var estado = Estado.ESPERANDO
var rastro: Array[Vector3] = []
var _tiempo_atascado = 0.0
var _tiempo_desatasco = 0.0
var _pos_anterior = Vector3.ZERO


func _ready():
	_pos_anterior = global_position
	rastro.append(global_position)
	if zona_recogida != null:
		zona_recogida.body_entered.connect(_on_zona_recogida_body_entered)


func _on_zona_recogida_body_entered(body: Node3D):
	if estado == Estado.ESPERANDO and body.is_in_group("jugador"):
		recoger(body)


func recoger(jugador: Node3D):
	if estado != Estado.ESPERANDO:
		return
	if jugador.has_method("obtener_ultimo_en_fila"):
		objetivo = jugador.obtener_ultimo_en_fila(self)
	else:
		objetivo = jugador
	estado = Estado.SIGUIENDO
	if icono_alerta != null:
		icono_alerta.visible = false


func evacuar() -> bool:
	if estado == Estado.EVACUADO or estado == Estado.ELIMINADO:
		return false
	estado = Estado.EVACUADO
	_desvincular_fila()
	queue_free()
	return true


func eliminar_por_fuego() -> bool:
	if estado == Estado.EVACUADO or estado == Estado.ELIMINADO:
		return false
	estado = Estado.ELIMINADO
	_desvincular_fila()
	queue_free()
	return true


func _desvincular_fila():
	var jugador = get_tree().get_first_node_in_group("jugador")
	if jugador != null and jugador.has_method("salir_de_fila"):
		jugador.salir_de_fila(self)


func _physics_process(delta):
	if _tiempo_desatasco > 0.0:
		_tiempo_desatasco -= delta
		collision_mask = 0
		global_position.y = 0.1
		velocity.y = 0.0
	else:
		collision_mask = 1
		velocity += get_gravity() * delta

	match estado:
		Estado.ESPERANDO:
			velocity.x = 0.0
			velocity.z = 0.0
			anim.play("idle")
			if icono_alerta != null and icono_alerta.visible:
				var t_anim := Time.get_ticks_msec() * 0.006
				icono_alerta.position.y = 2.65 + sin(t_anim) * 0.2
				var s := 1.0 + sin(t_anim * 1.3) * 0.12
				icono_alerta.scale = Vector3(s, s, s)

		Estado.SIGUIENDO:
			if not is_instance_valid(objetivo):
				objetivo = get_tree().get_first_node_in_group("jugador")
			if not is_instance_valid(objetivo):
				velocity.x = 0.0
				velocity.z = 0.0
				anim.play("idle")
				move_and_slide()
				return

			var distancia = _distancia_plana(global_position, objetivo.global_position)
			var linea_libre := _tiene_linea_de_vista(objetivo.global_position)

			if distancia <= distancia_parada and linea_libre:
				_tiempo_atascado = 0.0
				var sep = _fuerza_separacion()
				velocity.x = sep.x
				velocity.z = sep.z
				if sep.length() > 0.1:
					anim.play("walk")
				else:
					anim.play("idle")
			else:
				var destino := _calcular_destino_seguimiento(linea_libre)
				var rapidez_actual = rapidez * (1.35 if distancia > 3.0 or _tiempo_desatasco > 0.0 else 1.0)
				_ir_a(destino, rapidez_actual)

				# Detección de atasco contra paredes, marcos de puertas o muebles
				var avance = _distancia_plana(global_position, _pos_anterior)
				if avance < rapidez_actual * delta * 0.35 or is_on_wall():
					_tiempo_atascado += delta
					if is_on_wall() and _tiempo_desatasco <= 0.0:
						_deslizar_obstaculo(destino, rapidez_actual)
					if _tiempo_atascado > 0.35:
						_tiempo_desatasco = 0.85
						_tiempo_atascado = 0.0
				else:
					_tiempo_atascado = max(0.0, _tiempo_atascado - delta * 2.0)

	_pos_anterior = global_position
	move_and_slide()

	if rastro.is_empty() or _distancia_plana(global_position, rastro[-1]) >= 0.45:
		rastro.append(global_position)
		if rastro.size() > 45:
			rastro.pop_front()


func _calcular_destino_seguimiento(linea_libre: bool) -> Vector3:
	if linea_libre or _tiempo_desatasco > 0.0:
		if _tiempo_desatasco > 0.0 and "rastro" in objetivo and not objetivo.rastro.is_empty():
			for i in range(objetivo.rastro.size() - 1, -1, -1):
				var p: Vector3 = objetivo.rastro[i]
				if _distancia_plana(global_position, p) > 0.6:
					return p
		return objetivo.global_position

	if "rastro" in objetivo and not objetivo.rastro.is_empty():
		for i in range(objetivo.rastro.size() - 1, -1, -1):
			var p_rastro: Vector3 = objetivo.rastro[i]
			if _distancia_plana(global_position, p_rastro) > 0.45 and _tiene_linea_de_vista(p_rastro):
				return p_rastro

	if nav_agent != null and NavigationServer3D.map_get_iteration_id(nav_agent.get_navigation_map()) > 0:
		nav_agent.target_position = objetivo.global_position
		if not nav_agent.is_navigation_finished():
			return nav_agent.get_next_path_position()

	return objetivo.global_position


func _tiene_linea_de_vista(meta: Vector3) -> bool:
	var space = get_world_3d().direct_space_state
	if space == null:
		return true
	var origen_ray := global_position + Vector3(0, 0.85, 0)
	var destino_ray := meta + Vector3(0, 0.85, 0)
	var query := PhysicsRayQueryParameters3D.create(origen_ray, destino_ray, 1)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty()


func _deslizar_obstaculo(meta: Vector3, vel: float):
	var normal = get_wall_normal()
	normal.y = 0.0
	if normal.length() < 0.01:
		return
	normal = normal.normalized()
	var hacia = (meta - global_position)
	hacia.y = 0.0
	if hacia.length() < 0.01:
		return
	var dir_deslizar = (hacia.normalized() - normal * hacia.normalized().dot(normal)) + normal * 0.35
	if dir_deslizar.length() > 0.01:
		dir_deslizar = dir_deslizar.normalized()
		velocity.x = dir_deslizar.x * vel
		velocity.z = dir_deslizar.z * vel


func _fuerza_separacion() -> Vector3:
	var empuje = Vector3.ZERO
	for otro in get_tree().get_nodes_in_group("civiles"):
		if otro == self or not is_instance_valid(otro):
			continue
		var diff = global_position - otro.global_position
		diff.y = 0.0
		var d = diff.length()
		if d > 0.001 and d < radio_separacion:
			empuje += diff.normalized() * ((radio_separacion - d) / radio_separacion) * 2.0
	return empuje


func _distancia_plana(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


func _ir_a(p: Vector3, vel: float):
	var hacia = p - global_position
	hacia.y = 0.0
	if hacia.length() < 0.05:
		velocity.x = 0.0
		velocity.z = 0.0
		anim.play("idle")
		return
	var dir = hacia.normalized()
	velocity.x = dir.x * vel
	velocity.z = dir.z * vel
	basis = Basis.looking_at(dir)
	anim.play("walk")
