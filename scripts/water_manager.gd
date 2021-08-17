class_name WaterManager
extends Node

## Gestor central de cuerpos de agua.
## Permite consultar altura, normal y tipo de cuerpo de agua (oceano o lago) en cualquier punto del mundo.

## Oceano registrado, o null si aun no se ha llamado a register_ocean().
var ocean: OceanSystem = null
## Lagos registrados. Tienen prioridad sobre el oceano y se prueban en este orden.
var lakes: Array[LakeWater] = []
## Segundos transcurridos desde el arranque. Es el reloj comun de las olas: lo usan las
## consultas en CPU y, como global de shader "water_time", los shaders.
var water_time: float = 0.0

func _process(delta: float) -> void:
	water_time += delta
	RenderingServer.global_shader_parameter_set("water_time", water_time)

## Registra el oceano y publica su nivel en el global de shader "water_ocean_level".
## OceanSystem.setup() lo llama automaticamente.
func register_ocean(o: OceanSystem) -> void:
	ocean = o
	if ocean:
		RenderingServer.global_shader_parameter_set("water_ocean_level", ocean.sea_level)

## Registra un lago. LakeWater.setup() lo llama automaticamente.
func register_lake(lake: LakeWater) -> void:
	if not lakes.has(lake):
		lakes.append(lake)

## Quita un lago del registro. LakeWater lo llama al salir del arbol.
func unregister_lake(lake: LakeWater) -> void:
	lakes.erase(lake)

## Cuerpo de agua (oceano o lago) en la vertical de la posicion:
## Si la posicion cae dentro de un lago registrado, devuelve el lago; si no, el oceano.
## [br][br]Claves del Dictionary devuelto:
## [br]- [code]height[/code] (float): altura Y de la superficie en la vertical del punto.
## [br]- [code]normal[/code] (Vector3): normal de la superficie.
## [br]- [code]is_ocean[/code] (bool): true si responde el oceano.
## [br]- [code]name[/code] (String): nombre del cuerpo de agua, o "Ninguno".
## [br]- [code]tint[/code], [code]deep_tint[/code] (Color): tintes del postproceso submarino.
## [br]- [code]body[/code]: el OceanSystem o LakeWater que responde, o null.
## [br][br]Sin oceano ni lago, height vale -1000 para que nada se considere sumergido.
func get_water_info(world_pos: Vector3) -> Dictionary:
	for lake in lakes:
		if is_instance_valid(lake) and lake.is_in_bounds(world_pos):
			return {
				"is_ocean": false,
				"name": lake.lake_name,
				"height": lake.get_water_height(world_pos),
				"normal": lake.get_water_normal(world_pos),
				"tint": lake.underwater_tint,
				"deep_tint": lake.underwater_deep_tint,
				"body": lake,
			}

	if is_instance_valid(ocean):
		return {
			"is_ocean": true,
			"name": "Océano",
			"height": ocean.get_water_height(world_pos),
			"normal": ocean.get_water_normal(world_pos),
			"tint": Color(0.12, 0.48, 0.60),
			"deep_tint": Color(0.02, 0.14, 0.24),
			"body": ocean,
		}

	return {
		"is_ocean": true,
		"name": "Ninguno",
		"height": -1000.0,
		"normal": Vector3.UP,
		"tint": Color(0.12, 0.48, 0.60),
		"deep_tint": Color(0.02, 0.14, 0.24),
		"body": null,
	}

## Atajo de get_water_info(): solo la altura. Tiene el mismo coste que la consulta completa.
func get_water_height(world_pos: Vector3) -> float:
	return float(get_water_info(world_pos)["height"])

## Atajo de get_water_info(): solo la normal. Tiene el mismo coste que la consulta completa.
func get_water_normal(world_pos: Vector3) -> Vector3:
	return Vector3(get_water_info(world_pos)["normal"])
