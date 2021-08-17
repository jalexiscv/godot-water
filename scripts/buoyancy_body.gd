class_name BuoyancyBody
extends RigidBody3D

## Fisica de flotabilidad multipunto (empuje de Arquimedes por sondas)
## combinada con muestreo directo de la altura de las olas.

## Se emite al pasar de seco a mojado a mas de 2.2 m/s. [param impact_pos] esta sobre la
## superficie del agua; [param impact_speed] es la velocidad lineal del cuerpo en m/s.
signal entered_water(impact_pos: Vector3, impact_speed: float)

## Densidad del agua en kg/m3.
const WATER_DENSITY := 1000.0

## Densidad del cuerpo en kg/m3. Por debajo de 1000 flota; cuanto menor, mas alto.
@export var body_density: float = 480.0
## Radio en metros de cada sonda. Define lo gradual que es la entrada y salida del agua.
@export var probe_radius: float = 0.45
## Freno lineal dentro del agua. Subirlo si el cuerpo rebota sin estabilizarse.
@export var water_drag: float = 0.45
## Freno de la rotacion dentro del agua. Subirlo si el cuerpo gira o vuelca.
@export var water_angular_drag: float = 0.85
## Empuje horizontal segun la pendiente de la ola (el cuerpo desliza cuesta abajo).
@export var wave_slope_push: float = 1.6
## Posiciones locales de las sondas. Asignar antes de add_child(): se leen en _ready().
## Se ignora si el cuerpo tiene hijos Marker3D cuyo nombre empiece por "Probe". Vacio,
## se usan 8 sondas en las esquinas de una caja de 0.9 x 0.7 x 0.9 m.
@export var probe_offsets: Array[Vector3] = []

var water_manager: WaterManager
## True si alguna sonda esta sumergida. Se actualiza en cada paso de fisica.
var in_water: bool = false
## Fraccion sumergida media de todas las sondas, de 0 a 1.
var submerged_ratio: float = 0.0
## Altura media del agua bajo las sondas sumergidas.
var last_water_level: float = 0.0

var _probes: Array[Marker3D] = []
var _was_in_water: bool = false
var _gravity: float = 9.8

func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	_collect_or_create_probes()

## Entrega el gestor de agua. Sin esta llamada el cuerpo no recibe fuerzas de flotacion.
func setup(manager: WaterManager) -> void:
	water_manager = manager

## Resuelve las sondas: hijos Marker3D "Probe*"; si no hay, probe_offsets; si esta vacio,
## 8 sondas por defecto.
func _collect_or_create_probes() -> void:
	_probes.clear()
	for child in get_children():
		if child is Marker3D and child.name.begins_with("Probe"):
			_probes.append(child)

	if _probes.is_empty():
		if probe_offsets.is_empty():
			# 8 puntos por defecto en caja unitaria (similar a SliceIntoVoxels)
			for sx in [-0.45, 0.45]:
				for sy in [-0.35, 0.35]:
					for sz in [-0.45, 0.45]:
						probe_offsets.append(Vector3(sx, sy, sz))
		for i in range(probe_offsets.size()):
			var m := Marker3D.new()
			m.name = "Probe_%d" % i
			m.position = probe_offsets[i]
			add_child(m)
			_probes.append(m)

func _physics_process(_delta: float) -> void:
	if water_manager == null or _probes.is_empty():
		return

	var probe_count := _probes.size()
	# Empuje de Arquimedes total: F = rho_agua * g * V, donde V = masa / rho_objeto
	var volume := mass / maxf(body_density, 50.0)
	var archimedes_per_probe := (WATER_DENSITY * _gravity * volume) / float(probe_count)

	var submerged_sum := 0.0
	var any_submerged := false
	var avg_water_y := 0.0
	var submerged_hits := 0
	var impact_point := global_position

	for probe in _probes:
		var world_p := probe.global_position
		var info := water_manager.get_water_info(world_p)
		var water_y: float = float(info["height"])

		if world_p.y - probe_radius < water_y:
			any_submerged = true
			submerged_hits += 1
			avg_water_y += water_y
			impact_point = world_p

			var frac := clampf((water_y - world_p.y) / (2.0 * probe_radius) + 0.5, 0.0, 1.0)
			submerged_sum += frac

			var offset := world_p - global_position
			var up_force := Vector3.UP * (archimedes_per_probe * sqrt(frac))

			# Velocidad real en el punto del voxel (v + w x r) para amortiguacion hidrodinamica
			var point_vel := linear_velocity + angular_velocity.cross(offset)
			var drag_force := -point_vel * (water_drag * mass / float(probe_count)) * (0.4 + 0.6 * frac)

			# Empuje lateral sutil segun la pendiente de la ola
			var water_n: Vector3 = info["normal"]
			var slope_force := Vector3(water_n.x, 0.0, water_n.z) * (wave_slope_push * mass / float(probe_count)) * frac

			apply_force(up_force + drag_force + slope_force, offset)

	submerged_ratio = submerged_sum / float(probe_count)
	in_water = any_submerged
	if submerged_hits > 0:
		last_water_level = avg_water_y / float(submerged_hits)
		apply_torque(-angular_velocity * water_angular_drag * mass * submerged_ratio)

	if in_water and not _was_in_water:
		var speed := linear_velocity.length()
		if speed > 2.2:
			entered_water.emit(Vector3(impact_point.x, last_water_level, impact_point.z), speed)

	_was_in_water = in_water
