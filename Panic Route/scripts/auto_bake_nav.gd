extends NavigationRegion3D


func _ready():
	# Hornea automáticamente la malla de navegación del Piso 2 al cargar la escena
	if navigation_mesh != null:
		call_deferred("bake_navigation_mesh", false)
