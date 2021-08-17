class_name OceanSystem
extends Node3D

## Sistema de oceano con ondas Gerstner:
## - 6 ondas Gerstner sincronizadas exactamente entre CPU (fisica) y GPU (shader).
## - Malla LOD tipo clipmap que sigue a la camara con snapping para eliminar vibracion.
## - Modos de calidad intercambiables en vivo (HIGH / LOW / FLAT).
## - Calma progresiva de olas cerca de la costa usando el heightmap/shore mask del terreno.

## Niveles de calidad. Cada uno usa su propia malla y un numero distinto de ondas,
## tanto en el shader como en la consulta de altura en CPU.
enum OceanQuality {
	## 6 ondas y malla densa (celda interior de 0.75 m).
	WAVE_DISPLACEMENT_HIGH,
	## 3 ondas y malla media (celda interior de 1.5 m).
	WAVE_DISPLACEMENT_LOW,
	## Sin olas: superficie plana y malla minima.
	FLAT,
}

## Altura (Y mundial) del mar en reposo.
@export var sea_level: float = 0.0
## Multiplicador del tamano de las olas (0.15 a 1.85). En ejecucion, cambiarlo con
## set_wind_speed() para que llegue tambien al shader.
@export var wind_speed: float = 1.0
## Multiplicador del tiempo de las olas. Solo se envia al shader al arrancar: cambiarlo
## despues desincroniza la fisica de la imagen.
@export var wave_speed: float = 1.0
## Rotacion en grados aplicada a las 6 ondas base. Solo se lee en _ready().
@export var wind_direction_deg: float = 15.0
## Calidad inicial. En ejecucion, cambiarla con set_quality() o cycle_quality().
@export var quality: OceanQuality = OceanQuality.WAVE_DISPLACEMENT_HIGH

var water_manager: WaterManager
var terrain: IslandTerrain
var follow_camera: Camera3D

var ocean_mesh_instance: MeshInstance3D
## Material del oceano. Permite ajustar los uniforms de apariencia de ocean.gdshader
## con set_shader_parameter().
var ocean_material: ShaderMaterial
## Volumen de agua en la capa de fisica 4 ("Water"). Ningun script lo consulta todavia.
var ocean_area: Area3D

var _mesh_high: ArrayMesh
var _mesh_low: ArrayMesh
var _mesh_flat: ArrayMesh
var _snap_step: float = 0.75

# Base de 6 ondas direccionales: xy = direccion base, z = steepness, w = longitud de onda
var _base_waves: Array[Vector4] = [
	Vector4(0.97, 0.24, 0.22, 34.0),
	Vector4(0.85, -0.52, 0.18, 22.0),
	Vector4(0.45, 0.89, 0.15, 13.5),
	Vector4(-0.35, 0.93, 0.12, 8.5),
	Vector4(0.92, 0.39, 0.09, 5.2),
	Vector4(-0.72, -0.69, 0.07, 3.4),
]
var _rotated_waves: Array[Vector4] = []

func _ready() -> void:
	position.y = sea_level
	_build_meshes()
	_setup_material()
	_setup_water_trigger()
	_update_rotated_waves()
	set_quality(quality)

## Conecta el oceano con el resto de sistemas. Llamar despues de add_child().
## [param manager]: gestor donde se registra y del que lee el tiempo.
## [param island]: terreno del que sale la calma de costa; puede ser null (mar abierto).
## [param cam]: camara a la que sigue la malla.
func setup(manager: WaterManager, island: IslandTerrain, cam: Camera3D) -> void:
	water_manager = manager
	terrain = island
	follow_camera = cam
	if water_manager:
		water_manager.register_ocean(self)
	if terrain and ocean_material:
		ocean_material.set_shader_parameter("shore_mask", terrain.shore_mask_texture)
		var half := terrain.terrain_size * 0.5
		ocean_material.set_shader_parameter("terrain_origin", Vector2(-half, -half))
		ocean_material.set_shader_parameter("terrain_size", terrain.terrain_size)

func _process(_delta: float) -> void:
	if follow_camera and ocean_mesh_instance:
		var cam_pos := follow_camera.global_position
		# Snapping al paso de celda interior para evitar "swimming" de vertices en las olas
		var sx := roundf(cam_pos.x / _snap_step) * _snap_step
		var sz := roundf(cam_pos.z / _snap_step) * _snap_step
		ocean_mesh_instance.global_position = Vector3(sx, sea_level, sz)

## Cambia la calidad en vivo: malla, paso de snapping y numero de ondas activas.
func set_quality(new_quality: OceanQuality) -> void:
	quality = new_quality
	if not ocean_mesh_instance or not ocean_material:
		return
	match quality:
		OceanQuality.WAVE_DISPLACEMENT_HIGH:
			ocean_mesh_instance.mesh = _mesh_high
			_snap_step = 0.75
			ocean_material.set_shader_parameter("active_waves", 6)
			ocean_material.set_shader_parameter("wave_scale", wind_speed)
		OceanQuality.WAVE_DISPLACEMENT_LOW:
			ocean_mesh_instance.mesh = _mesh_low
			_snap_step = 1.5
			ocean_material.set_shader_parameter("active_waves", 3)
			ocean_material.set_shader_parameter("wave_scale", wind_speed * 0.85)
		OceanQuality.FLAT:
			ocean_mesh_instance.mesh = _mesh_flat
			_snap_step = 8.0
			ocean_material.set_shader_parameter("active_waves", 0)
			ocean_material.set_shader_parameter("wave_scale", 0.0)

## Pasa a la siguiente calidad (Alta -> Baja -> Plano -> Alta) y la devuelve.
func cycle_quality() -> OceanQuality:
	var next := (int(quality) + 1) % 3
	set_quality(next as OceanQuality)
	return quality

## Nombre legible de la calidad actual, para el HUD.
func get_quality_name() -> String:
	match quality:
		OceanQuality.WAVE_DISPLACEMENT_HIGH:
			return "Olas 3D Alta (6 octavas)"
		OceanQuality.WAVE_DISPLACEMENT_LOW:
			return "Olas 3D Baja (3 octavas)"
		OceanQuality.FLAT:
			return "Plano (Flat)"
	return "Desconocido"

## Cambia el viento (limitado a 0.15-1.85) y actualiza la escala de olas del shader.
func set_wind_speed(speed: float) -> void:
	wind_speed = clampf(speed, 0.15, 1.85)
	if quality == OceanQuality.WAVE_DISPLACEMENT_HIGH:
		ocean_material.set_shader_parameter("wave_scale", wind_speed)
	elif quality == OceanQuality.WAVE_DISPLACEMENT_LOW:
		ocean_material.set_shader_parameter("wave_scale", wind_speed * 0.85)

## Numero de ondas que se suman con la calidad actual: 6, 3 o 0.
func get_effective_wave_count() -> int:
	match quality:
		OceanQuality.WAVE_DISPLACEMENT_HIGH:
			return 6
		OceanQuality.WAVE_DISPLACEMENT_LOW:
			return 3
		OceanQuality.FLAT:
			return 0
	return 6

## Escala de pendiente de las olas en un punto: viento x factor de calidad x calma de costa.
## No incluye la atenuacion por distancia a la camara, que solo aplica el shader.
func get_effective_scale(world_x: float, world_z: float) -> float:
	if quality == OceanQuality.FLAT:
		return 0.0
	var base_scale := wind_speed if quality == OceanQuality.WAVE_DISPLACEMENT_HIGH else wind_speed * 0.85
	var shore_calm := 1.0
	if terrain:
		shore_calm = lerpf(0.12, 1.0, terrain.get_shore_calm(world_x, world_z))
	return base_scale * shore_calm

## Consulta iterativa de desplazamiento de las ondas:
## Compensa el desplazamiento horizontal (X, Z) de las ondas Gerstner en 2 iteraciones.
## Devuelve la altura Y de la superficie en la vertical de [param world_pos].
func get_water_height(world_pos: Vector3) -> float:
	var count := get_effective_wave_count()
	if count == 0:
		return sea_level
	var t := (water_manager.water_time if water_manager else 0.0) * wave_speed
	var eff_scale := get_effective_scale(world_pos.x, world_pos.z)
	if eff_scale <= 0.0001:
		return sea_level

	var query_xz := Vector2(world_pos.x, world_pos.z)
	var est_xz := query_xz
	var disp := Vector3.ZERO
	for _iter in range(2):
		disp = _sum_gerstner_displacement(est_xz, t, eff_scale, count)
		est_xz = query_xz - Vector2(disp.x, disp.z)
	disp = _sum_gerstner_displacement(est_xz, t, eff_scale, count)
	return sea_level + disp.y

## Normal de la superficie por diferencias finitas (4 consultas de altura a 0.35 m).
func get_water_normal(world_pos: Vector3) -> Vector3:
	if quality == OceanQuality.FLAT:
		return Vector3.UP
	var eps := 0.35
	var hl := get_water_height(world_pos + Vector3(-eps, 0.0, 0.0))
	var hr := get_water_height(world_pos + Vector3(eps, 0.0, 0.0))
	var hd := get_water_height(world_pos + Vector3(0.0, 0.0, -eps))
	var hu := get_water_height(world_pos + Vector3(0.0, 0.0, eps))
	return Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()

## Suma el desplazamiento de las primeras [param count] ondas en la posicion de rejilla
## [param xz]. Debe mantenerse identica a eval_gerstner() de ocean.gdshader.
func _sum_gerstner_displacement(xz: Vector2, t: float, scale: float, count: int) -> Vector3:
	var total := Vector3.ZERO
	for i in range(mini(count, _rotated_waves.size())):
		var w := _rotated_waves[i]
		var steep := w.z * scale
		if steep <= 0.0001 or w.w <= 0.01:
			continue
		var k := TAU / w.w
		var c := sqrt(9.8 / k)
		var d := Vector2(w.x, w.y).normalized()
		var f := k * (d.dot(xz) - c * t)
		var a := steep / k
		var cf := cos(f)
		var sf := sin(f)
		total.x += d.x * (a * cf)
		total.y += a * sf
		total.z += d.y * (a * cf)
	return total

## Rota las ondas base segun wind_direction_deg y las envia al shader (wave_0..wave_5).
func _update_rotated_waves() -> void:
	_rotated_waves.clear()
	var rad := deg_to_rad(wind_direction_deg)
	var cs := cos(rad)
	var sn := sin(rad)
	for i in range(_base_waves.size()):
		var w := _base_waves[i]
		var dir := Vector2(w.x, w.y).normalized()
		var rdir := Vector2(dir.x * cs - dir.y * sn, dir.x * sn + dir.y * cs)
		var rw := Vector4(rdir.x, rdir.y, w.z, w.w)
		_rotated_waves.append(rw)
		if ocean_material:
			ocean_material.set_shader_parameter("wave_%d" % i, rw)

func _build_meshes() -> void:
	_mesh_high = _create_clipmap_grid(52, 24, 0.75, 1.15)
	_mesh_low = _create_clipmap_grid(28, 18, 1.5, 1.20)
	_mesh_flat = _create_clipmap_grid(12, 8, 8.0, 1.32)

	ocean_mesh_instance = MeshInstance3D.new()
	ocean_mesh_instance.name = "OceanClipmapMesh"
	ocean_mesh_instance.mesh = _mesh_high
	ocean_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Evita frustum culling prematuro cuando las olas desplazan los vertices
	ocean_mesh_instance.extra_cull_margin = 16.0
	add_child(ocean_mesh_instance)

## Crea una malla uniforme en el centro (alrededor del jugador) que se expande
## geometricamente hacia el horizonte sin grietas ni T-junctions.
func _create_clipmap_grid(inner_half: int, outer_rings: int, inner_step: float, growth: float) -> ArrayMesh:
	var coords := PackedFloat32Array()
	var total_half := inner_half + outer_rings
	var count := total_half * 2 + 1
	coords.resize(count)

	# Construye eje 1D simetrico
	var pos_side := PackedFloat32Array()
	pos_side.resize(total_half + 1)
	pos_side[0] = 0.0
	for i in range(1, inner_half + 1):
		pos_side[i] = float(i) * inner_step
	var cur := pos_side[inner_half]
	var stp := inner_step
	for k in range(1, outer_rings + 1):
		stp *= growth
		cur += stp
		pos_side[inner_half + k] = cur

	for i in range(total_half + 1):
		coords[total_half + i] = pos_side[i]
		coords[total_half - i] = -pos_side[i]

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	verts.resize(count * count)
	normals.resize(count * count)

	for iz in range(count):
		var z := coords[iz]
		for ix in range(count):
			var idx := iz * count + ix
			verts[idx] = Vector3(coords[ix], 0.0, z)
			normals[idx] = Vector3.UP

	var quads := (count - 1) * (count - 1)
	indices.resize(quads * 6)
	var ptr := 0
	for iz in range(count - 1):
		for ix in range(count - 1):
			var i00 := iz * count + ix
			var i10 := i00 + 1
			var i01 := i00 + count
			var i11 := i01 + 1
			indices[ptr] = i00; ptr += 1
			indices[ptr] = i10; ptr += 1
			indices[ptr] = i01; ptr += 1
			indices[ptr] = i10; ptr += 1
			indices[ptr] = i11; ptr += 1
			indices[ptr] = i01; ptr += 1

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _setup_material() -> void:
	var shader := load("res://shaders/ocean.gdshader") as Shader
	ocean_material = ShaderMaterial.new()
	ocean_material.shader = shader
	ocean_material.set_shader_parameter("wave_scale", wind_speed)
	ocean_material.set_shader_parameter("wave_speed", wave_speed)
	ocean_mesh_instance.material_override = ocean_material

func _setup_water_trigger() -> void:
	# Volumen de agua en capa 4 ("Water")
	ocean_area = Area3D.new()
	ocean_area.name = "OceanVolume"
	ocean_area.collision_layer = 8
	ocean_area.collision_mask = 0
	ocean_area.monitoring = false
	ocean_area.monitorable = true
	ocean_area.set_meta("is_ocean", true)

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1200.0, 60.0, 1200.0)
	shape.shape = box
	# Margen superior de +4m para cubrir crestas altas de olas
	shape.position = Vector3(0.0, -26.0, 0.0)
	ocean_area.add_child(shape)
	add_child(ocean_area)
