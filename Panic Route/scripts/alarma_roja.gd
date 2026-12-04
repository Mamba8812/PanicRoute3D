extends Node3D

@onready var malla: MeshInstance3D = $MeshInstance3D
@onready var luz: OmniLight3D = $OmniLight3D

var _t: float = 0.0
var _fase: float = 0.0
var _mat: StandardMaterial3D = null
var _fuego_mgr: Node = null
var _orig_color: Color = Color(1.0, 0.15, 0.18, 1.0)
var _orig_energy: float = 1.35
var _orig_range: float = 4.5
var _orig_emision_energy: float = 2.2


func _ready():
	_fase = global_position.x * 0.35 + global_position.z * 0.25
	_orig_color = luz.light_color
	_orig_energy = luz.light_energy
	_orig_range = luz.omni_range
	var mat_orig = malla.get_surface_override_material(0)
	if mat_orig is StandardMaterial3D:
		_mat = mat_orig.duplicate()
		_orig_emision_energy = _mat.emission_energy_multiplier
		malla.set_surface_override_material(0, _mat)
	var escena := get_tree().current_scene
	if escena != null:
		_fuego_mgr = escena.get_node_or_null("FuegoManager")


func _process(delta: float):
	var progreso := 0.0
	if is_instance_valid(_fuego_mgr) and "progreso_atmosfera" in _fuego_mgr:
		progreso = float(_fuego_mgr.progreso_atmosfera)

	_t += delta * lerpf(2.5, 5.6, progreso)
	var pulso := 0.5 + 0.5 * sin(_t + _fase)
	var intensidad := pow(pulso, 1.6)

	var energia_pulso := lerpf(0.25, 2.45, intensidad)
	luz.light_energy = lerpf(_orig_energy, energia_pulso, progreso)
	luz.omni_range = lerpf(_orig_range, 6.5, progreso)
	luz.light_color = _orig_color.lerp(Color(1.0, 0.14, 0.14, 1.0), progreso)

	if _mat != null:
		var emision_pulso := lerpf(0.5, 3.2, intensidad)
		_mat.emission_energy_multiplier = lerpf(_orig_emision_energy, emision_pulso, progreso)
