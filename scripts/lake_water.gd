class_name LakeWater
extends Node3D

## Lago elevado de montana.
## Se registra en WaterManager para que flotabilidad, natacion y postproceso submarino
## cambien automaticamente entre Oceano y Lago al entrar en sus limites.

## Nombre que muestra el HUD cuando el jugador esta dentro.
@export var lake_name: String = "Lago de Montaña"
## Radio en metros del volumen jugable (cilindro centrado en el nodo).
@export var radius: float = 17.5
## Amplitud del oleaje en metros. Se lee en _ready() y se envia al shader.
@export var wave_amp: float = 0.04
## Tinte del postproceso submarino cerca de la superficie.
@export var underwater_tint: Color = Color(0.14, 0.42, 0.34)
## Tinte del postproceso submarino en profundidad.
@export var underwater_deep_tint: Color = Color(0.03, 0.16, 0.13)

var water_manager: WaterManager
## Material del lago, para ajustar los uniforms de apariencia de lake.gdshader.
var lake_material: ShaderMaterial

func _ready() -> void:
	_build_lake_mesh()
	_build_lake_trigger()

## Registra el lago en el gestor. Llamar despues de add_child(). El nivel del agua es la
## coordenada Y del nodo.
func setup(manager: WaterManager) -> void:
	water_manager = manager
	if water_manager:
		water_manager.register_lake(self)

func _exit_tree() -> void:
	if water_manager:
		water_manager.unregister_lake(self)

## True si el punto esta dentro del cilindro del lago: a menos de [member radius] en
## horizontal y entre 10 m por debajo y 4 m por encima del nivel.
func is_in_bounds(world_pos: Vector3) -> bool:
	var dx := world_pos.x - global_position.x
	var dz := world_pos.z - global_position.z
	if dx * dx + dz * dz > radius * radius:
		return false
	return world_pos.y <= global_position.y + 4.0 and world_pos.y >= global_position.y - 10.0

## Altura Y de la superficie. Usa la misma ondulacion que el vertex() de lake.gdshader.
func get_water_height(world_pos: Vector3) -> float:
	var t := water_manager.water_time if water_manager else 0.0
	var h := sin(world_pos.x * 0.7 + t * 1.4) * cos(world_pos.z * 0.65 - t * 1.1) * wave_amp
	return global_position.y + h

## Normal de la superficie por diferencias finitas.
func get_water_normal(world_pos: Vector3) -> Vector3:
	var eps := 0.25
	var hl := get_water_height(world_pos + Vector3(-eps, 0.0, 0.0))
	var hr := get_water_height(world_pos + Vector3(eps, 0.0, 0.0))
	var hd := get_water_height(world_pos + Vector3(0.0, 0.0, -eps))
	var hu := get_water_height(world_pos + Vector3(0.0, 0.0, eps))
	return Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()

func _build_lake_mesh() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(radius * 2.1, radius * 2.1)
	plane.subdivide_width = 48
	plane.subdivide_depth = 48

	var shader := load("res://shaders/lake.gdshader") as Shader
	lake_material = ShaderMaterial.new()
	lake_material.shader = shader
	lake_material.set_shader_parameter("wave_amp", wave_amp)

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "LakeMesh"
	mesh_inst.mesh = plane
	mesh_inst.material_override = lake_material
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_inst)

func _build_lake_trigger() -> void:
	var area := Area3D.new()
	area.name = "LakeVolume"
	area.collision_layer = 8
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta("is_ocean", false)

	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = 10.0
	shape.shape = cyl
	shape.position = Vector3(0.0, -4.5, 0.0)
	area.add_child(shape)
	add_child(area)
