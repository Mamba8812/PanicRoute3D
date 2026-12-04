extends Node

signal estado_actualizado(rescatados: int, eliminados: int, total: int, salud: int, tiempo: float)
signal partida_terminada(victoria: bool, motivo: String, rescatados: int, eliminados: int, total: int, tiempo: float)
signal pausa_cambiada(en_pausa: bool)
signal paneo_paso_cambiado(icono: String, texto: String, color: Color)
signal paneo_terminado()
signal jugador_en_salida_cambiado(en_salida: bool, rescatados: int, minimo: int, total: int)
signal alerta_salida_insuficiente(rescatados: int, minimo: int, faltantes_para_minimo: int, total: int)
signal solicitar_confirmacion_salida(civiles_esperando: int, rescatados: int, total: int, tiene_siguiente_piso: bool)
signal cerrar_dialogo_salida()
signal transicion_siguiente_nivel(ruta_escena: String, titulo: String)
signal extintor_actualizado(cargas: int, recogido: bool)
signal alerta_personalizada(icono: String, texto: String, color: Color)

@export_group("Configuración del Nivel")
@export var nombre_nivel: String = "Piso 1"
@export var min_rescatados: int = 5
@export var siguiente_nivel: String = ""
@export var texto_transicion: String = "SUBIENDO AL PISO 2..."
@export var mapa_tamano: Vector2 = Vector2(40.0, 28.0)

var total_civiles = 0
var rescatados = 0
var eliminados = 0
var salud_jugador = 3
var tiempo = 0.0
var juego_terminado = false
var en_paneo = true
var jugador_en_salida = false
var confirmando_salida = false
var mostrando_alerta_insuficiente = false
var en_transicion = false
var _ignorar_pausa_frame: int = -1


func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("game_manager")
	# Esperar un frame para asegurar que todos los civiles de la escena están listos
	await get_tree().process_frame
	total_civiles = get_tree().get_nodes_in_group("civiles").size()
	get_tree().paused = false
	_emitir_estado()


func _process(delta):
	if juego_terminado or en_transicion:
		return

	if en_paneo:
		if Input.is_action_just_pressed("pausa"):
			saltar_paneo_actual()
		return

	if confirmando_salida:
		if Input.is_key_pressed(KEY_O):
			confirmar_salida_manual()
		elif Input.is_key_pressed(KEY_X):
			rechazar_salida_manual()
		return

	if mostrando_alerta_insuficiente:
		if Input.is_action_just_pressed("pausa") or Input.is_key_pressed(KEY_X) or Input.is_key_pressed(KEY_O):
			cerrar_alerta_insuficiente()
		return

	if Input.is_action_just_pressed("pausa") and Engine.get_process_frames() != _ignorar_pausa_frame:
		if jugador_en_salida:
			intentar_terminar_en_salida()
		else:
			alternar_pausa()
		return

	if not get_tree().paused:
		tiempo += delta
		_emitir_estado()


func notificar_paso_paneo(icono: String, texto: String, color: Color):
	paneo_paso_cambiado.emit(icono, texto, color)


func saltar_paneo_actual():
	if not en_paneo:
		return
	var cam = get_viewport().get_camera_3d()
	if cam != null and cam.has_method("saltar_paneo"):
		cam.saltar_paneo()
	else:
		terminar_paneo()


func terminar_paneo():
	if not en_paneo:
		return
	en_paneo = false
	_ignorar_pausa_frame = Engine.get_process_frames()
	get_tree().paused = false
	paneo_terminado.emit()


func actualizar_extintor(cargas: int, recogido: bool):
	extintor_actualizado.emit(cargas, recogido)
	if recogido:
		alerta_personalizada.emit("🧯", "¡Extintor recogido! Presiona [F] cerca del fuego (%d cargas)." % cargas, Color(0.25, 0.94, 1.0))


func mostrar_alerta_custom(icono: String, texto: String, color: Color):
	alerta_personalizada.emit(icono, texto, color)


func set_jugador_en_salida(en_salida: bool):
	if juego_terminado or en_transicion:
		return
	jugador_en_salida = en_salida
	var minimo_req := mini(min_rescatados, total_civiles)
	jugador_en_salida_cambiado.emit(jugador_en_salida, rescatados, minimo_req, total_civiles)


func intentar_terminar_en_salida():
	if juego_terminado or en_paneo or en_transicion:
		return
	var minimo_req := mini(min_rescatados, total_civiles)
	if rescatados < minimo_req:
		mostrando_alerta_insuficiente = true
		get_tree().paused = true
		alerta_salida_insuficiente.emit(rescatados, minimo_req, minimo_req - rescatados, total_civiles)
	else:
		confirmando_salida = true
		get_tree().paused = true
		var esperando := maxi(0, total_civiles - rescatados - eliminados)
		solicitar_confirmacion_salida.emit(esperando, rescatados, total_civiles, siguiente_nivel != "")


func confirmar_salida_manual():
	if not confirmando_salida or juego_terminado or en_transicion:
		return
	confirmando_salida = false
	cerrar_dialogo_salida.emit()
	if siguiente_nivel != "":
		ir_a_siguiente_nivel()
		return
	var esperando := maxi(0, total_civiles - rescatados - eliminados)
	if esperando > 0:
		_terminar(true, "¡Evacuación completada en %s! Saliste por la zona segura con %d/%d civiles (%d quedaron sin evacuar)." % [nombre_nivel, rescatados, total_civiles, esperando])
	else:
		_terminar(true, "¡Evacuación completada con éxito en %s!" % nombre_nivel)


func ir_a_siguiente_nivel():
	if en_transicion or siguiente_nivel == "":
		return
	en_transicion = true
	juego_terminado = true
	confirmando_salida = false
	mostrando_alerta_insuficiente = false
	get_tree().paused = true
	transicion_siguiente_nivel.emit(siguiente_nivel, texto_transicion)


func rechazar_salida_manual():
	if not confirmando_salida:
		return
	confirmando_salida = false
	get_tree().paused = false
	cerrar_dialogo_salida.emit()


func cerrar_alerta_insuficiente():
	if not mostrando_alerta_insuficiente:
		return
	mostrando_alerta_insuficiente = false
	get_tree().paused = false
	cerrar_dialogo_salida.emit()


func alternar_pausa():
	if juego_terminado or en_paneo or confirmando_salida or mostrando_alerta_insuficiente or en_transicion:
		return
	get_tree().paused = not get_tree().paused
	pausa_cambiada.emit(get_tree().paused)


func registrar_rescate():
	if juego_terminado or en_transicion:
		return
	rescatados += 1
	_emitir_estado()
	if jugador_en_salida:
		var minimo_req := mini(min_rescatados, total_civiles)
		jugador_en_salida_cambiado.emit(true, rescatados, minimo_req, total_civiles)
	_verificar_fin()


func registrar_baja():
	if juego_terminado or en_transicion:
		return
	eliminados += 1
	_emitir_estado()
	_verificar_fin()


func actualizar_salud(nueva_salud: int):
	if juego_terminado or en_transicion:
		return
	salud_jugador = max(0, nueva_salud)
	_emitir_estado()
	if salud_jugador <= 0:
		_terminar(false, "El fuego alcanzó al rescatista.")


func _verificar_fin():
	if total_civiles <= 0:
		return
	var minimo_req := mini(min_rescatados, total_civiles)
	if (total_civiles - eliminados) < minimo_req:
		_terminar(false, "Demasiados civiles fueron alcanzados por el fuego (mínimo requerido: %d/%d)." % [minimo_req, total_civiles])
		return
	if rescatados >= total_civiles:
		if siguiente_nivel != "":
			_terminar(true, "¡%s completado! Rescataste a todos los empleados. Pasa al siguiente piso." % nombre_nivel)
		else:
			_terminar(true, "¡Evacuación perfecta! Completaste todos los pisos y salvaste a todos los civiles.")


func _terminar(victoria: bool, motivo: String):
	juego_terminado = true
	confirmando_salida = false
	mostrando_alerta_insuficiente = false
	get_tree().paused = true
	partida_terminada.emit(victoria, motivo, rescatados, eliminados, total_civiles, tiempo)


func _emitir_estado():
	estado_actualizado.emit(rescatados, eliminados, total_civiles, salud_jugador, tiempo)
