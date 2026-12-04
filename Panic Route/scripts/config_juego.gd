extends Node

signal config_cambiada()

const RUTA_CONFIG := "user://config_juego.cfg"
const SECCION_JUEGO := "juego"
const CLAVE_SALTAR_PANEOS := "saltar_paneos"

var saltar_paneos: bool = false


func _ready():
	cargar_config()


func cargar_config():
	var cfg := ConfigFile.new()
	if cfg.load(RUTA_CONFIG) == OK:
		saltar_paneos = bool(cfg.get_value(SECCION_JUEGO, CLAVE_SALTAR_PANEOS, false))


func guardar_config():
	var cfg := ConfigFile.new()
	cfg.load(RUTA_CONFIG)
	cfg.set_value(SECCION_JUEGO, CLAVE_SALTAR_PANEOS, saltar_paneos)
	cfg.save(RUTA_CONFIG)


func set_saltar_paneos(valor: bool):
	if saltar_paneos == valor:
		return
	saltar_paneos = valor
	guardar_config()
	config_cambiada.emit()
