class_name IslandTerrain
extends StaticBody3D

## Genera una isla procedural con playa, fondo marino, arrecife, camino hacia la montana
## y una cuenca para el lago elevado. Tambien genera la textura Shore Mask de costa.

## Lado del terreno en metros, centrado en el origen.
@export var terrain_size: float = 240.0
## Numero de celdas por lado de la malla.
@export var grid_resolution: int = 140
## Nivel del mar usado para la mascara de costa y la calma de olas.
@export var sea_level: float = 0.0
## Centro (x, z) de la cuenca del lago.
@export var lake_center: Vector2 = Vector2(0.0, -52.0)
## Altura del agua del lago.
@export var lake_level: float = 7.8
## Radio de la cuenca excavada para el lago.
@export var lake_radius: float = 19.5

## Mascara de costa de 256x256 para el shader del oceano: R = altura normalizada,
## G = calma de olas (0 orilla, 1 mar profundo), B = banda de espuma costera.
var shore_mask_texture: ImageTexture
## Material del terreno (terrain_wet.gdshader).
var terrain_material: ShaderMaterial

func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	_build_terrain_mesh()
	_generate_shore_mask()
	_populate_scenery()

## Funcion analitica determinista usada por la malla, la mascara de costa y los props.
## Devuelve la altura Y del suelo en ([param x], [param z]).
func sample_height(x: float, z: float) -> float:
	# Masa principal de la isla (playa suave hacia +Z)
	var dz_main := z + 18.0
	var island_base := 26.5 * exp(-((x * x) / (62.0 * 62.0) + (dz_main * dz_main) / (62.0 * 62.0))) - 15.5

	# Meseta norte suficientemente alta en 360 grados para cerrar por completo el borde del lago
	var d_lake := Vector2(x - lake_center.x, z - lake_center.y).length()
	var plateau := 14.2 * exp(-(d_lake * d_lake) / (34.0 * 34.0))

	# Cuenca del lago (el borde rodea el lago a ~10-13m y el fondo baja a ~3.5m, con agua a 7.8m)
	var basin_t := clampf(1.0 - d_lake / lake_radius, 0.0, 1.0)
	var basin_smooth := basin_t * basin_t * (3.0 - 2.0 * basin_t)
	var basin := 13.8 * basin_smooth

	# Detalle organico (colinas y arrecife submarino)
	var hills := (
		sin(x * 0.065 + 0.4) * cos(z * 0.06 - 0.2) * 1.9
		+ sin((x + z) * 0.13) * 0.65
		+ cos((x - z * 1.2) * 0.22) * 0.28
	)
	# Suaviza las colinas cerca del borde del lago para asegurar que no haya fugas
	var rim_guard := clampf(absf(d_lake - lake_radius) / 7.0, 0.2, 1.0)
	# Zona relativamente plana cerca de la playa sur para formar charcos visibles con lluvia
	var beach_flat := clampf(Vector2(x, z - 14.0).length() / 16.0, 0.25, 1.0)
	hills *= rim_guard * beach_flat

	# Banco de arena/arrecife ligero bajo el agua hacia el sur (+Z) para buceo interesante
	var d_reef := Vector2(x + 12.0, z - 48.0).length()
	var reef := 2.4 * exp(-(d_reef * d_reef) / (15.0 * 15.0))

	return island_base + plateau - basin + hills + reef

## Normal del suelo por diferencias finitas sobre sample_height().
func sample_normal(x: float, z: float) -> Vector3:
	var eps := 0.5
	var hl := sample_height(x - eps, z)
	var hr := sample_height(x + eps, z)
	var hd := sample_height(x, z - eps)
	var hu := sample_height(x, z + eps)
	return Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()

## Calma de olas en un punto: 0 en la orilla, 1 donde el fondo esta a 4.5 m o mas bajo
## el nivel del mar. Equivale al canal G de la mascara de costa.
func get_shore_calm(world_x: float, world_z: float) -> float:
	var h := sample_height(world_x, world_z)
	return clampf((sea_level - h) / 4.5, 0.0, 1.0)

func _build_terrain_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var half := terrain_size * 0.5
	var step := terrain_size / float(grid_resolution)
	var cols := grid_resolution + 1

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(cols * cols)
	normals.resize(cols * cols)
	uvs.resize(cols * cols)

	for iz in range(cols):
		var z := -half + float(iz) * step
		for ix in range(cols):
			var x := -half + float(ix) * step
			var idx := iz * cols + ix
			var y := sample_height(x, z)
			verts[idx] = Vector3(x, y, z)
			normals[idx] = sample_normal(x, z)
			uvs[idx] = Vector2(float(ix) / float(grid_resolution), float(iz) / float(grid_resolution))

	for iz in range(grid_resolution):
		for ix in range(grid_resolution):
			var i00 := iz * cols + ix
			var i10 := i00 + 1
			var i01 := i00 + cols
			var i11 := i01 + 1

			# Triangulo 1 (winding CW mirando desde +Y en Godot para normal hacia arriba)
			st.set_normal(normals[i00]); st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
			st.set_normal(normals[i10]); st.set_uv(uvs[i10]); st.add_vertex(verts[i10])
			st.set_normal(normals[i01]); st.set_uv(uvs[i01]); st.add_vertex(verts[i01])

			# Triangulo 2
			st.set_normal(normals[i10]); st.set_uv(uvs[i10]); st.add_vertex(verts[i10])
			st.set_normal(normals[i11]); st.set_uv(uvs[i11]); st.add_vertex(verts[i11])
			st.set_normal(normals[i01]); st.set_uv(uvs[i01]); st.add_vertex(verts[i01])

	var mesh := st.commit()

	var shader := load("res://shaders/terrain_wet.gdshader") as Shader
	terrain_material = ShaderMaterial.new()
	terrain_material.shader = shader
	terrain_material.set_shader_parameter("lake_level", lake_level)
	terrain_material.set_shader_parameter("lake_center", lake_center)
	terrain_material.set_shader_parameter("lake_radius", lake_radius)

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "TerrainMesh"
	mesh_inst.mesh = mesh
	mesh_inst.material_override = terrain_material
	add_child(mesh_inst)

	var col_shape := CollisionShape3D.new()
	col_shape.name = "TerrainCollision"
	col_shape.shape = mesh.create_trimesh_shape()
	add_child(col_shape)

func _generate_shore_mask() -> void:
	# Genera la mascara de costa (Shore Mask)
	var res := 256
	var img := Image.create(res, res, false, Image.FORMAT_RGBA8)
	var half := terrain_size * 0.5

	for py in range(res):
		var vz := float(py) / float(res - 1)
		var wz := -half + vz * terrain_size
		for px in range(res):
			var ux := float(px) / float(res - 1)
			var wx := -half + ux * terrain_size
			var h := sample_height(wx, wz)

			var norm_h := clampf((h + 25.0) / 60.0, 0.0, 1.0)
			var calm := clampf((sea_level - h) / 4.5, 0.0, 1.0)
			var foam := clampf(1.0 - absf(h - sea_level) / 1.4, 0.0, 1.0)
			img.set_pixel(px, py, Color(norm_h, calm, foam, 1.0))

	shore_mask_texture = ImageTexture.create_from_image(img)

## Coloca pinos, rocas, algas y el muelle con semilla fija, por lo que la isla es
## identica en cada ejecucion. Solo el muelle tiene colision.
func _populate_scenery() -> void:
	var props := Node3D.new()
	props.name = "Scenery"
	add_child(props)

	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.28, 0.19, 0.12)
	trunk_mat.roughness = 0.92

	var leaves_mat := StandardMaterial3D.new()
	leaves_mat.albedo_color = Color(0.11, 0.29, 0.13)
	leaves_mat.roughness = 0.85

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.36, 0.37, 0.38)
	rock_mat.roughness = 0.88

	var kelp_mat := StandardMaterial3D.new()
	kelp_mat.albedo_color = Color(0.10, 0.35, 0.22)
	kelp_mat.roughness = 0.7

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.32
	trunk_mesh.height = 4.2

	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.08
	crown_mesh.bottom_radius = 2.1
	crown_mesh.height = 5.4

	var rock_mesh := SphereMesh.new()
	rock_mesh.radial_segments = 10
	rock_mesh.rings = 6

	var kelp_mesh := CylinderMesh.new()
	kelp_mesh.top_radius = 0.07
	kelp_mesh.bottom_radius = 0.14
	kelp_mesh.height = 3.2

	# Pinos sobre tierra firme
	for _i in range(65):
		var x := rng.randf_range(-58.0, 58.0)
		var z := rng.randf_range(-78.0, 22.0)
		# Evita bloquear el camino directo de la playa al lago y el punto de inicio
		if absf(x) < 7.0 and z > -36.0 and z < 24.0:
			continue
		if Vector2(x - lake_center.x, z - lake_center.y).length() < lake_radius - 1.0:
			continue
		var y := sample_height(x, z)
		var n := sample_normal(x, z)
		if y > 3.2 and n.y > 0.82:
			var tree := Node3D.new()
			var sc := rng.randf_range(0.85, 1.45)
			tree.position = Vector3(x, y - 0.2, z)
			tree.scale = Vector3.ONE * sc

			var trunk := MeshInstance3D.new()
			trunk.mesh = trunk_mesh
			trunk.material_override = trunk_mat
			trunk.position.y = 2.1
			tree.add_child(trunk)

			var crown1 := MeshInstance3D.new()
			crown1.mesh = crown_mesh
			crown1.material_override = leaves_mat
			crown1.position.y = 5.2
			tree.add_child(crown1)

			var crown2 := MeshInstance3D.new()
			crown2.mesh = crown_mesh
			crown2.material_override = leaves_mat
			crown2.scale = Vector3(0.76, 0.78, 0.76)
			crown2.position.y = 7.4
			tree.add_child(crown2)

			props.add_child(tree)

	# Rocas costeras y submarinas (para apreciar causticas y profundidad)
	for _i in range(55):
		var x := rng.randf_range(-65.0, 65.0)
		var z := rng.randf_range(-68.0, 68.0)
		var y := sample_height(x, z)
		if y > -11.0 and y < 12.0:
			var rock := MeshInstance3D.new()
			rock.mesh = rock_mesh
			rock.material_override = rock_mat
			rock.position = Vector3(x, y - 0.25, z)
			rock.rotation = Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU))
			rock.scale = Vector3(rng.randf_range(0.7, 2.6), rng.randf_range(0.5, 1.5), rng.randf_range(0.7, 2.5))
			props.add_child(rock)

	# Algas/pilares en el arrecife submarino para referencia visual al bucear
	for _i in range(32):
		var x := rng.randf_range(-34.0, 34.0)
		var z := rng.randf_range(34.0, 64.0)
		var y := sample_height(x, z)
		if y < -2.2 and y > -12.0:
			var kelp := MeshInstance3D.new()
			kelp.mesh = kelp_mesh
			kelp.material_override = kelp_mat
			kelp.position = Vector3(x, y + 1.4, z)
			kelp.rotation = Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, TAU), rng.randf_range(-0.15, 0.15))
			props.add_child(kelp)

	# Pequeno muelle de madera en la playa sur junto a la balsa
	_build_wooden_pier(props, trunk_mat)

func _build_wooden_pier(parent: Node3D, wood_mat: Material) -> void:
	var pier := StaticBody3D.new()
	pier.name = "WoodenPier"
	pier.collision_layer = 1
	pier.collision_mask = 0
	var pier_x := -7.5
	var pier_z_start := 22.0
	var pier_z_end := 33.0
	var deck_y := 1.15

	var deck_mesh := BoxMesh.new()
	deck_mesh.size = Vector3(3.0, 0.22, pier_z_end - pier_z_start)
	var deck := MeshInstance3D.new()
	deck.mesh = deck_mesh
	deck.material_override = wood_mat
	deck.position = Vector3(pier_x, deck_y, (pier_z_start + pier_z_end) * 0.5)
	pier.add_child(deck)

	var deck_col := CollisionShape3D.new()
	var col_box := BoxShape3D.new()
	col_box.size = deck_mesh.size
	deck_col.shape = col_box
	deck_col.position = deck.position
	pier.add_child(deck_col)

	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.14
	post_mesh.bottom_radius = 0.16
	post_mesh.height = 5.5
	for pz in [23.0, 27.5, 32.2]:
		for px_off in [-1.25, 1.25]:
			var post := MeshInstance3D.new()
			post.mesh = post_mesh
			post.material_override = wood_mat
			post.position = Vector3(pier_x + px_off, deck_y - 2.3, pz)
			pier.add_child(post)

	parent.add_child(pier)
