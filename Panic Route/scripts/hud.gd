extends CanvasLayer

@onready var lbl_rescatados: Label = $TopBar/PillCiviles/Margin/HBox/VBox/Rescatados
@onready var lbl_tiempo: Label = $TopBar/PillTiempo/Margin/HBox/VBox/Tiempo
@onready var lbl_porcentaje_fuego: Label = $TopBar/PillFuego/Margin/HBox/VBox/HBoxBarra/PorcentajeFuego
@onready var bar_fuego: ProgressBar = $TopBar/PillFuego/Margin/HBox/VBox/HBoxBarra/BarFuego
@onready var btn_pausa_top: Button = $TopBar/BtnPausaTop
@onready var pill_extintor: PanelContainer = $TopBar/PillExtintor
@onready var lbl_cargas_extintor: Label = $TopBar/PillExtintor/Margin/HBox/VBox/CargasExtintor
@onready var fila_extintor: HBoxContainer = $WrapControles/PanelControles/Margin/VBox/FilaExtintor

@onready var minimapa_canvas: Control = $WrapDerecha/WrapMinimapa/PanelMinimapa/Margin/MinimapaCanvas
@onready var lbl_icono_alerta: Label = $WrapDerecha/PanelAlerta/Margin/HBox/IconoAlerta
@onready var lbl_texto_alerta: Label = $WrapDerecha/PanelAlerta/Margin/HBox/TextoAlerta

@onready var lbl_salud: Label = $PanelSaludBottom/Margin/HBox/Salud
@onready var lbl_bajas: Label = $PanelSaludBottom/Margin/HBox/Bajas

@onready var panel_overlay: PanelContainer = $PanelOverlay
@onready var lbl_titulo: Label = $PanelOverlay/Margin/VBox/Titulo
@onready var lbl_detalle: Label = $PanelOverlay/Margin/VBox/Detalle
@onready var box_opciones_pausa: Control = $PanelOverlay/Margin/VBox/BoxOpcionesPausa
@onready var chk_saltar_paneos: CheckButton = $PanelOverlay/Margin/VBox/BoxOpcionesPausa/ChkSaltarPaneos
@onready var btn_continuar: Button = $PanelOverlay/Margin/VBox/Botones/BtnContinuar
@onready var btn_siguiente_nivel: Button = $PanelOverlay/Margin/VBox/Botones/BtnSiguienteNivel
@onready var btn_reiniciar: Button = $PanelOverlay/Margin/VBox/Botones/BtnReiniciar
@onready var panel_saltar_paneo: PanelContainer = $PanelSaltarPaneo
@onready var btn_saltar_paneo: Button = $PanelSaltarPaneo/Margin/HBox/BtnSaltarPaneo
@onready var chk_omitir_siempre: CheckButton = $PanelSaltarPaneo/Margin/HBox/ChkOmitirSiempre
@onready var panel_dialogo_salida: PanelContainer = $PanelDialogoSalida
@onready var lbl_titulo_salida: Label = $PanelDialogoSalida/Margin/VBox/TituloSalida
@onready var lbl_mensaje_salida: Label = $PanelDialogoSalida/Margin/VBox/MensajeSalida
@onready var lbl_teclas_salida: Label = $PanelDialogoSalida/Margin/VBox/PromptTeclas/LblTeclas
@onready var fade_overlay: ColorRect = $FadeOverlay
@onready var lbl_transicion: Label = $FadeOverlay/LblTransicion

var _gm: Node = null
var _fuego_mgr: Node = null
var _paredes_minimapa: Array[Rect2] = []
var _ultimo_focos_activos := 1
var _ultimo_rescatados := 0
var _ultima_salud := 3
var _mapa_tamano := Vector2(40.0, 28.0)


func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel_overlay.visible = false
	panel_dialogo_salida.visible = false
	panel_saltar_paneo.visible = false
	btn_siguiente_nivel.visible = false
	btn_continuar.pressed.connect(_on_continuar)
	btn_siguiente_nivel.pressed.connect(_on_siguiente_nivel)
	btn_reiniciar.pressed.connect(_on_reiniciar)
	btn_pausa_top.pressed.connect(_on_continuar)
	btn_saltar_paneo.pressed.connect(_on_saltar_paneo)
	chk_saltar_paneos.toggled.connect(_on_toggle_saltar_paneos)
	chk_omitir_siempre.toggled.connect(_on_toggle_omitir_siempre)
	var cfg = _obtener_config()
	if cfg != null and cfg.has_signal("config_cambiada"):
		cfg.config_cambiada.connect(_sincronizar_opcion_paneo)
	_sincronizar_opcion_paneo()
	minimapa_canvas.draw.connect(_dibujar_minimapa)

	# Fade-in suave desde negro al entrar al nivel
	fade_overlay.visible = true
	fade_overlay.modulate = Color(1, 1, 1, 1)
	lbl_transicion.text = ""
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(fade_overlay, "modulate:a", 0.0, 0.85)
	tw.tween_callback(func(): fade_overlay.visible = false)

	await get_tree().process_frame
	_gm = get_tree().get_first_node_in_group("game_manager")
	if _gm != null:
		if "mapa_tamano" in _gm:
			_mapa_tamano = _gm.mapa_tamano
		_gm.estado_actualizado.connect(_on_estado_actualizado)
		_gm.pausa_cambiada.connect(_on_pausa_cambiada)
		_gm.partida_terminada.connect(_on_partida_terminada)
		if _gm.has_signal("paneo_paso_cambiado"):
			_gm.paneo_paso_cambiado.connect(_on_paneo_paso_cambiado)
		if _gm.has_signal("paneo_terminado"):
			_gm.paneo_terminado.connect(_on_paneo_terminado)
		if _gm.has_signal("jugador_en_salida_cambiado"):
			_gm.jugador_en_salida_cambiado.connect(_on_jugador_en_salida_cambiado)
		if _gm.has_signal("alerta_salida_insuficiente"):
			_gm.alerta_salida_insuficiente.connect(_on_alerta_salida_insuficiente)
		if _gm.has_signal("solicitar_confirmacion_salida"):
			_gm.solicitar_confirmacion_salida.connect(_on_solicitar_confirmacion_salida)
		if _gm.has_signal("cerrar_dialogo_salida"):
			_gm.cerrar_dialogo_salida.connect(_on_cerrar_dialogo_salida)
		if _gm.has_signal("transicion_siguiente_nivel"):
			_gm.transicion_siguiente_nivel.connect(_on_transicion_siguiente_nivel)
		if _gm.has_signal("extintor_actualizado"):
			_gm.extintor_actualizado.connect(_on_extintor_actualizado)
		if _gm.has_signal("alerta_personalizada"):
			_gm.alerta_personalizada.connect(_mostrar_alerta)

	if get_tree().current_scene != null:
		_fuego_mgr = get_tree().current_scene.get_node_or_null("FuegoManager")
		_cachear_paredes_minimapa()

	# Mostrar indicador del extintor automáticamente si el nivel contiene extintores
	var tiene_extintores := not get_tree().get_nodes_in_group("extintores").is_empty()
	pill_extintor.visible = tiene_extintores
	fila_extintor.visible = tiene_extintores

	var cam_activa := get_viewport().get_camera_3d()
	var salto_escena := cam_activa != null and bool(cam_activa.get("saltar_paneo_inicial"))
	panel_saltar_paneo.visible = _gm != null and bool(_gm.get("en_paneo")) and not _debe_saltar_paneos() and not salto_escena


func _cachear_paredes_minimapa():
	_paredes_minimapa.clear()
	var escena = get_tree().current_scene
	if escena == null:
		return
	var paredes_nodo = escena.get_node_or_null("NavigationRegion3D/Paredes")
	if paredes_nodo == null:
		return
	for hijo in paredes_nodo.get_children():
		if hijo is CSGBox3D:
			var c: Vector3 = hijo.global_position
			var s: Vector3 = hijo.size
			_paredes_minimapa.append(Rect2(c.x - s.x * 0.5, c.z - s.z * 0.5, s.x, s.z))


func _process(_delta: float):
	_actualizar_fuego()
	minimapa_canvas.queue_redraw()


func _actualizar_fuego():
	if _fuego_mgr != null:
		var total_puntos := 0
		for c in _fuego_mgr.get_children():
			if c is Marker3D:
				total_puntos += 1
		var activos := 0
		if "_encendidos" in _fuego_mgr:
			activos = _fuego_mgr._encendidos.size()
		if total_puntos > 0:
			var pct := int(round((float(activos) / float(total_puntos)) * 100.0))
			lbl_porcentaje_fuego.text = "%d%%" % pct
			bar_fuego.value = pct
			if activos > _ultimo_focos_activos:
				_ultimo_focos_activos = activos
				_mostrar_alerta("⚠", "¡El fuego se está expandiendo! (%d%%)" % pct, Color(1.0, 0.76, 0.18))
			elif activos < _ultimo_focos_activos:
				_ultimo_focos_activos = activos


func _mostrar_alerta(icono: String, texto: String, color_icono: Color):
	lbl_icono_alerta.text = icono
	lbl_icono_alerta.add_theme_color_override("font_color", color_icono)
	lbl_texto_alerta.text = texto


func _on_extintor_actualizado(cargas: int, _recogido: bool):
	pill_extintor.visible = true
	fila_extintor.visible = true
	lbl_cargas_extintor.text = "%d uso%s" % [cargas, "" if cargas == 1 else "s"]
	if cargas > 0:
		lbl_cargas_extintor.add_theme_color_override("font_color", Color(0.28, 0.96, 1.0))
	else:
		lbl_cargas_extintor.add_theme_color_override("font_color", Color(0.65, 0.72, 0.8))


func _mundo_a_minimapa(pos3d: Vector3, pad: Vector2, area: Vector2) -> Vector2:
	var half_w := _mapa_tamano.x * 0.5
	var half_h := _mapa_tamano.y * 0.5
	return Vector2(
		pad.x + clampf((pos3d.x + half_w) / _mapa_tamano.x, 0.0, 1.0) * area.x,
		pad.y + clampf((pos3d.z + half_h) / _mapa_tamano.y, 0.0, 1.0) * area.y
	)


func _dibujar_minimapa():
	var rect_size := minimapa_canvas.size
	if rect_size.x <= 10.0 or rect_size.y <= 10.0:
		return

	# Fondo del radar
	minimapa_canvas.draw_rect(Rect2(Vector2.ZERO, rect_size), Color(0.03, 0.08, 0.16, 0.95), true)

	var pad := Vector2(10.0, 10.0)
	var area := rect_size - pad * 2.0
	var half_w := _mapa_tamano.x * 0.5
	var half_h := _mapa_tamano.y * 0.5

	# Silueta del edificio
	minimapa_canvas.draw_rect(Rect2(pad, area), Color(0.14, 0.28, 0.46, 0.65), true)
	minimapa_canvas.draw_rect(Rect2(pad, area), Color(0.32, 0.62, 0.88, 0.85), false, 1.5)

	# Paredes reales del nivel proyectadas dinámicamente al minimapa
	var col_pared := Color(0.32, 0.6, 0.85, 0.78)
	for r in _paredes_minimapa:
		var x1 := pad.x + clampf((r.position.x + half_w) / _mapa_tamano.x, 0.0, 1.0) * area.x
		var y1 := pad.y + clampf((r.position.y + half_h) / _mapa_tamano.y, 0.0, 1.0) * area.y
		var x2 := pad.x + clampf((r.end.x + half_w) / _mapa_tamano.x, 0.0, 1.0) * area.x
		var y2 := pad.y + clampf((r.end.y + half_h) / _mapa_tamano.y, 0.0, 1.0) * area.y
		minimapa_canvas.draw_rect(Rect2(Vector2(x1, y1), Vector2(maxf(1.4, x2 - x1), maxf(1.4, y2 - y1))), col_pared, true)

	# Zona Segura (EXIT) dinámica
	var escena = get_tree().current_scene
	if escena != null:
		var zs = escena.get_node_or_null("ZonaSegura")
		if is_instance_valid(zs) and zs is Node3D:
			var exit_pos := _mundo_a_minimapa(zs.global_position, pad, area)
			minimapa_canvas.draw_rect(Rect2(exit_pos - Vector2(8, 6), Vector2(16, 12)), Color(0.1, 0.88, 0.42, 0.92), true)

	# Extintores disponibles en el mapa (rombo/círculo cian brillante)
	for ext in get_tree().get_nodes_in_group("extintores"):
		if is_instance_valid(ext) and ext is Node3D:
			var ep := _mundo_a_minimapa(ext.global_position, pad, area)
			minimapa_canvas.draw_circle(ep, 4.5, Color(0.15, 0.85, 1.0, 0.45))
			minimapa_canvas.draw_circle(ep, 2.8, Color(0.35, 0.96, 1.0, 1.0))

	# Focos de fuego activos
	if _fuego_mgr != null and "_encendidos" in _fuego_mgr:
		for punto in _fuego_mgr._encendidos:
			if is_instance_valid(punto) and punto is Node3D:
				var fp := _mundo_a_minimapa(punto.global_position, pad, area)
				minimapa_canvas.draw_circle(fp, 5.5, Color(1.0, 0.25, 0.1, 0.45))
				minimapa_canvas.draw_circle(fp, 3.3, Color(1.0, 0.55, 0.1, 0.95))

	# Civiles en el minimapa
	for c in get_tree().get_nodes_in_group("civiles"):
		if not is_instance_valid(c):
			continue
		var est: int = c.get("estado") if "estado" in c else 0
		if est == 2:
			continue
		var cp := _mundo_a_minimapa(c.global_position, pad, area)
		var col_c := Color(0.2, 0.95, 0.45) if est != 3 else Color(0.95, 0.2, 0.2)
		minimapa_canvas.draw_circle(cp, 3.0, col_c)

	# Jugador en el minimapa
	var jugador = get_tree().get_first_node_in_group("jugador")
	if is_instance_valid(jugador):
		var jp := _mundo_a_minimapa(jugador.global_position, pad, area)
		minimapa_canvas.draw_circle(jp, 5.0, Color(0.2, 0.85, 1.0, 0.45))
		minimapa_canvas.draw_circle(jp, 3.4, Color(0.9, 0.98, 1.0, 1.0))


func _on_estado_actualizado(rescatados: int, eliminados: int, total: int, salud: int, tiempo: float):
	var vivos := maxi(0, total - eliminados)
	lbl_rescatados.text = "%d / %d" % [vivos, total]
	lbl_bajas.text = "Evacuados: %d/%d" % [rescatados, total]

	if rescatados > _ultimo_rescatados:
		_ultimo_rescatados = rescatados
		_mostrar_alerta("✔", "¡Civil puesto a salvo! (%d/%d evacuados)" % [rescatados, total], Color(0.25, 0.95, 0.55))

	if salud < _ultima_salud:
		_ultima_salud = salud
		_mostrar_alerta("🔥", "¡Cuidado! El fuego te está quemando", Color(1.0, 0.35, 0.2))
	else:
		_ultima_salud = salud

	var corazones = ""
	for i in range(salud):
		corazones += "♥ "
	lbl_salud.text = "Salud: " + (corazones.strip_edges() if salud > 0 else "0")

	var mins = int(tiempo) / 60
	var segs = int(tiempo) % 60
	lbl_tiempo.text = "%02d:%02d" % [mins, segs]


func _on_paneo_paso_cambiado(icono: String, texto: String, color_icono: Color):
	panel_saltar_paneo.visible = true
	_mostrar_alerta(icono, texto, color_icono)


func _on_paneo_terminado():
	panel_saltar_paneo.visible = false
	var min_req := int(_gm.get("min_rescatados")) if _gm != null else 5
	var tot := int(_gm.get("total_civiles")) if _gm != null else 7
	var nom: String = str(_gm.get("nombre_nivel")) if _gm != null else "Piso 1"
	_mostrar_alerta("⚠", "¡%s iniciado! Rescata al menos %d/%d civiles." % [nom, min_req, tot], Color(1.0, 0.76, 0.18))


func _on_jugador_en_salida_cambiado(en_salida: bool, rescatados: int, minimo: int, total: int):
	if en_salida:
		var hay_siguiente: bool = _gm != null and str(_gm.get("siguiente_nivel")) != ""
		if rescatados >= minimo:
			if hay_siguiente:
				_mostrar_alerta("🏃", "Salida (%d/%d). Presiona SPACE para subir al siguiente piso." % [rescatados, total], Color(0.2, 0.95, 0.55))
			else:
				_mostrar_alerta("🏃", "Estás en la salida (%d/%d). Presiona SPACE para terminar partida." % [rescatados, total], Color(0.2, 0.95, 0.55))
		else:
			_mostrar_alerta("⚠", "Punto de salida: necesitas %d/%d civiles para avanzar (llevas %d/%d)." % [minimo, total, rescatados, total], Color(1.0, 0.76, 0.18))


func _on_alerta_salida_insuficiente(rescatados: int, minimo: int, faltantes_min: int, total: int):
	panel_dialogo_salida.visible = true
	lbl_titulo_salida.text = "¡AÚN NO PUEDES TERMINAR EL PISO!"
	lbl_titulo_salida.add_theme_color_override("font_color", Color(1.0, 0.75, 0.2))
	lbl_mensaje_salida.text = "Aún te faltan varios civiles por rescatar.\nHas evacuado %d / %d empleados (mínimo requerido: %d / %d).\nTe falta rescatar al menos %d civil(es) más." % [rescatados, total, minimo, total, faltantes_min]
	lbl_teclas_salida.text = "Presiona [ SPACE ] o [ X ] para seguir rescatando"
	_mostrar_alerta("⚠", "¡Aún no puedes salir! Te faltan civiles (%d/%d)." % [rescatados, minimo], Color(1.0, 0.4, 0.2))


func _on_solicitar_confirmacion_salida(civiles_esperando: int, rescatados: int, total: int, tiene_siguiente_piso: bool):
	panel_dialogo_salida.visible = true
	lbl_titulo_salida.text = "¿PASAR AL SIGUIENTE PISO?" if tiene_siguiente_piso else "¿TERMINAR PARTIDA EN SALIDA?"
	lbl_titulo_salida.add_theme_color_override("font_color", Color(0.16, 0.92, 0.66))
	var accion_txt := "pasar al siguiente piso" if tiene_siguiente_piso else "terminar la partida"
	if civiles_esperando > 0:
		lbl_mensaje_salida.text = "Has rescatado %d / %d civiles.\nAún quedan %d civil(es) esperando ser rescatados en este piso.\n\n¿Quieres %s sin salvar a los ciudadanos faltantes?" % [rescatados, total, civiles_esperando, accion_txt]
	else:
		lbl_mensaje_salida.text = "Has rescatado %d / %d civiles y no quedan más ciudadanos esperando.\n\n¿Deseas %s ahora?" % [rescatados, total, accion_txt]
	lbl_teclas_salida.text = "Presiona [ O ] para SÍ   |   Presiona [ X ] para NO"


func _on_cerrar_dialogo_salida():
	panel_dialogo_salida.visible = false


func _on_transicion_siguiente_nivel(ruta_escena: String, titulo: String):
	panel_overlay.visible = false
	panel_dialogo_salida.visible = false
	fade_overlay.visible = true
	fade_overlay.modulate = Color(1, 1, 1, 0)
	lbl_transicion.text = titulo
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(fade_overlay, "modulate:a", 1.0, 1.05)
	tw.tween_interval(0.55)
	tw.tween_callback(func():
		get_tree().paused = false
		get_tree().change_scene_to_file(ruta_escena)
	)


func _on_pausa_cambiada(en_pausa: bool):
	panel_overlay.visible = en_pausa
	box_opciones_pausa.visible = true
	_sincronizar_opcion_paneo()
	btn_continuar.visible = true
	btn_siguiente_nivel.visible = false
	lbl_titulo.text = "PAUSA TÁCTICA"
	lbl_detalle.text = "Presiona ESPACIO o Continuar para seguir evacuando."


func _on_partida_terminada(victoria: bool, motivo: String, rescatados: int, eliminados: int, total: int, tiempo: float):
	panel_overlay.visible = true
	panel_saltar_paneo.visible = false
	box_opciones_pausa.visible = false
	btn_continuar.visible = false
	var hay_siguiente: bool = victoria and _gm != null and str(_gm.get("siguiente_nivel")) != ""
	btn_siguiente_nivel.visible = hay_siguiente
	if victoria:
		lbl_titulo.text = "¡PISO COMPLETADO!" if hay_siguiente else "¡VICTORIA!"
	else:
		lbl_titulo.text = "DERROTA"
	var mins = int(tiempo) / 60
	var segs = int(tiempo) % 60
	lbl_detalle.text = "%s\n\nRescatados: %d / %d\nBajas: %d\nTiempo: %02d:%02d" % [motivo, rescatados, total, eliminados, mins, segs]


func _on_continuar():
	if _gm != null:
		_gm.alternar_pausa()


func _on_siguiente_nivel():
	if _gm != null and _gm.has_method("ir_a_siguiente_nivel"):
		_gm.ir_a_siguiente_nivel()


func _on_reiniciar():
	get_tree().paused = false
	get_tree().reload_current_scene()


func _obtener_config() -> Node:
	return get_node_or_null("/root/ConfigJuego")


func _debe_saltar_paneos() -> bool:
	var cfg := _obtener_config()
	return cfg != null and bool(cfg.get("saltar_paneos"))


func _sincronizar_opcion_paneo():
	var valor := _debe_saltar_paneos()
	chk_saltar_paneos.set_pressed_no_signal(valor)
	chk_omitir_siempre.set_pressed_no_signal(valor)


func _on_saltar_paneo():
	if _gm != null and _gm.has_method("saltar_paneo_actual"):
		_gm.saltar_paneo_actual()
		return
	var cam = get_viewport().get_camera_3d()
	if cam != null and cam.has_method("saltar_paneo"):
		cam.saltar_paneo()


func _on_toggle_saltar_paneos(activado: bool):
	var cfg := _obtener_config()
	if cfg != null and cfg.has_method("set_saltar_paneos"):
		cfg.set_saltar_paneos(activado)


func _on_toggle_omitir_siempre(activado: bool):
	_on_toggle_saltar_paneos(activado)
	if activado:
		_on_saltar_paneo()
