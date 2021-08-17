extends Node3D

## Escena principal de muestra: ensambla isla, oceano, lago de montana, balsa,
## objetos flotantes, jugador, postproceso submarino, clima/charcos y HUD.

var water_manager: WaterManager
var terrain: IslandTerrain
var ocean: OceanSystem
var lake: LakeWater
var raft: RaftController
var player: PlayerController
var underwater: UnderwaterController
var weather: WeatherController
var hud: HudController
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment

var _spawned_crates: Array[BuoyancyBody] = []

func _ready() -> void:
	_setup_environment()
	_setup_world()
	_setup_floating_props()
	_setup_player_and_fx()

	if DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

## Paso 1: sol, cielo procedural, niebla y SSR.
func _setup_environment() -> void:
	sun_light = DirectionalLight3D.new()
	sun_light.name = "Sun"
	sun_light.light_color = Color(1.0, 0.96, 0.88)
	sun_light.light_energy = 1.05
	sun_light.shadow_enabled = true
	sun_light.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
	add_child(sun_light)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.18, 0.44, 0.78)
	sky_mat.sky_horizon_color = Color(0.62, 0.78, 0.92)
	sky_mat.ground_bottom_color = Color(0.08, 0.16, 0.24)
	sky_mat.ground_horizon_color = Color(0.45, 0.62, 0.76)

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.48
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.80, 0.90)
	env.fog_density = 0.0018

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

## Paso 2: gestor de agua, terreno, oceano, lago y balsa. El oceano recibe su setup() en
## _setup_player_and_fx(), porque necesita la camara del jugador.
func _setup_world() -> void:
	water_manager = WaterManager.new()
	water_manager.name = "WaterManager"
	add_child(water_manager)

	terrain = IslandTerrain.new()
	terrain.name = "IslandTerrain"
	add_child(terrain)

	ocean = OceanSystem.new()
	ocean.name = "OceanSystem"
	ocean.sea_level = 0.0
	ocean.wind_speed = 1.0
	add_child(ocean)

	lake = LakeWater.new()
	lake.name = "MountainLake"
	lake.position = Vector3(terrain.lake_center.x, terrain.lake_level, terrain.lake_center.y)
	add_child(lake)
	lake.setup(water_manager)

	raft = RaftController.new()
	raft.name = "WoodenRaft"
	raft.position = Vector3(-2.5, 0.7, 34.5)
	raft.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	add_child(raft)
	raft.setup(water_manager)
	raft.entered_water.connect(_on_body_splash)

## Paso 3: cajas, troncos y boyas flotantes.
func _setup_floating_props() -> void:
	# Cajas flotantes en la bahia
	_create_floating_crate(Vector3(5.0, 0.4, 35.0), 1.1)
	_create_floating_crate(Vector3(8.5, 0.6, 39.5), 1.3)
	_create_floating_crate(Vector3(-13.5, 0.5, 38.5), 1.15)

	# Troncos flotando cerca de la orilla
	_create_floating_log(Vector3(10.5, 0.4, 31.5), 25.0)
	_create_floating_log(Vector3(-14.5, 0.5, 34.0), -35.0)

	# Boyas de navegacion mar adentro para apreciar amplitud de olas
	_create_buoy(Vector3(0.0, 0.8, 52.0))
	_create_buoy(Vector3(16.0, 0.8, 58.0))

	# Caja flotando en el lago elevado de montana
	_create_floating_crate(Vector3(terrain.lake_center.x + 2.5, terrain.lake_level + 0.5, terrain.lake_center.y + 1.5), 1.0)

## Paso 4: jugador, controlador submarino, clima y HUD.
func _setup_player_and_fx() -> void:
	player = PlayerController.new()
	player.name = "Player"
	add_child(player)

	underwater = UnderwaterController.new()
	underwater.name = "UnderwaterController"
	add_child(underwater)
	underwater.setup(water_manager, player.camera)

	ocean.setup(water_manager, terrain, player.camera)
	player.setup(water_manager, raft, underwater)
	player.splash_triggered.connect(_on_body_splash)

	# Posicion inicial en la playa mirando hacia el muelle, la balsa y el oceano (+Z)
	var start_x := 0.0
	var start_z := 18.5
	var start_y := terrain.sample_height(start_x, start_z) + 0.35
	player.teleport_to(Vector3(start_x, start_y, start_z), 180.0)

	weather = WeatherController.new()
	weather.name = "WeatherController"
	add_child(weather)
	weather.setup(player, sun_light, world_env, underwater)

	hud = HudController.new()
	hud.name = "HudController"
	add_child(hud)
	hud.setup(player, ocean, weather, underwater)

## Teclas globales de la muestra: Q calidad, R clima, [ ] viento, B caja, 1-4 teletransporte.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return

	match event.keycode:
		KEY_Q:
			ocean.cycle_quality()
		KEY_R:
			weather.cycle_weather()
		KEY_BRACKETLEFT:
			ocean.set_wind_speed(ocean.wind_speed - 0.2)
		KEY_BRACKETRIGHT:
			ocean.set_wind_speed(ocean.wind_speed + 0.2)
		KEY_B:
			_spawn_crate_in_front_of_player()
		KEY_1:
			var y := terrain.sample_height(0.0, 18.5) + 0.35
			player.teleport_to(Vector3(0.0, y, 18.5), 180.0)
		KEY_2:
			player.teleport_to(Vector3(-7.5, 1.55, 31.2), 145.0)
		KEY_3:
			var ly := terrain.sample_height(0.0, -35.0) + 0.5
			player.teleport_to(Vector3(0.0, ly, -35.0), 0.0)
		KEY_4:
			player.teleport_to(Vector3(-6.0, -3.5, 48.0), 180.0)

func _spawn_crate_in_front_of_player() -> void:
	if player == null or player.camera == null:
		return
	var forward := -player.camera.global_transform.basis.z
	var spawn_pos := player.camera.global_position + forward * 5.0 + Vector3(0.0, 2.5, 0.0)
	var crate := _create_floating_crate(spawn_pos, 1.05)
	crate.linear_velocity = forward * 3.5
	_spawned_crates.append(crate)
	if _spawned_crates.size() > 16:
		var oldest: BuoyancyBody = _spawned_crates.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()

## Crea una salpicadura. [param speed] se interpreta como velocidad de impacto en m/s.
func _on_body_splash(world_pos: Vector3, speed: float) -> void:
	SplashFX.spawn_splash(self, world_pos, clampf(speed / 5.0, 0.6, 2.2))

## Crea una caja flotante cubica de lado [param side] con 8 sondas en las esquinas.
func _create_floating_crate(pos: Vector3, side: float) -> BuoyancyBody:
	var body := BuoyancyBody.new()
	body.name = "FloatingCrate"
	body.position = pos
	body.mass = 45.0 * side
	body.body_density = 580.0
	body.probe_radius = side * 0.35
	body.water_drag = 0.55
	var h := side * 0.42
	body.probe_offsets = [
		Vector3(-h, -h, -h), Vector3(h, -h, -h),
		Vector3(-h, -h, h), Vector3(h, -h, h),
		Vector3(-h, h, -h), Vector3(h, h, -h),
		Vector3(-h, h, h), Vector3(h, h, h),
	]

	var mesh := BoxMesh.new()
	mesh.size = Vector3(side, side, side)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.68, 0.46, 0.24)
	mat.roughness = 0.82
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = mesh.size
	col.shape = shape
	body.add_child(col)

	add_child(body)
	body.setup(water_manager)
	body.entered_water.connect(_on_body_splash)
	return body

## Crea un tronco flotante de 4 m con 3 sondas a lo largo del eje.
func _create_floating_log(pos: Vector3, yaw_deg: float) -> BuoyancyBody:
	var body := BuoyancyBody.new()
	body.name = "FloatingLog"
	body.position = pos
	body.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	body.mass = 55.0
	body.body_density = 520.0
	body.probe_radius = 0.28
	body.probe_offsets = [
		Vector3(0.0, 0.0, -1.6),
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.6),
	]

	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.24
	mesh.bottom_radius = 0.27
	mesh.height = 4.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.23, 0.12)
	mat.roughness = 0.9
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.rotation_degrees.x = 90.0
	body.add_child(mi)

	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.26
	shape.height = 4.0
	col.shape = shape
	col.rotation_degrees.x = 90.0
	body.add_child(col)

	add_child(body)
	body.setup(water_manager)
	body.entered_water.connect(_on_body_splash)
	return body

## Crea una boya con el centro de masa bajo para que se mantenga vertical.
func _create_buoy(pos: Vector3) -> BuoyancyBody:
	var body := BuoyancyBody.new()
	body.name = "SeaBuoy"
	body.position = pos
	body.mass = 70.0
	body.body_density = 340.0
	body.probe_radius = 0.55
	body.water_drag = 0.6
	body.water_angular_drag = 1.6
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0.0, -0.55, 0.0)
	body.probe_offsets = [
		Vector3(-0.45, -0.2, -0.45),
		Vector3(0.45, -0.2, -0.45),
		Vector3(-0.45, -0.2, 0.45),
		Vector3(0.45, -0.2, 0.45),
	]

	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.65
	base_mesh.bottom_radius = 0.55
	base_mesh.height = 0.9
	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color(0.86, 0.18, 0.14)
	red_mat.roughness = 0.45
	var base_mi := MeshInstance3D.new()
	base_mi.mesh = base_mesh
	base_mi.material_override = red_mat
	body.add_child(base_mi)

	var tower_mesh := CylinderMesh.new()
	tower_mesh.top_radius = 0.16
	tower_mesh.bottom_radius = 0.38
	tower_mesh.height = 1.5
	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.95, 0.95, 0.95)
	white_mat.roughness = 0.4
	var tower_mi := MeshInstance3D.new()
	tower_mi.mesh = tower_mesh
	tower_mi.material_override = white_mat
	tower_mi.position.y = 1.1
	body.add_child(tower_mi)

	var beacon_mesh := SphereMesh.new()
	beacon_mesh.radius = 0.18
	beacon_mesh.height = 0.36
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(1.0, 0.85, 0.25)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.72, 0.15)
	glow_mat.emission_energy_multiplier = 2.4
	var beacon_mi := MeshInstance3D.new()
	beacon_mi.mesh = beacon_mesh
	beacon_mi.material_override = glow_mat
	beacon_mi.position.y = 1.95
	body.add_child(beacon_mi)

	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.65
	shape.height = 1.6
	col.shape = shape
	col.position.y = 0.25
	body.add_child(col)

	add_child(body)
	body.setup(water_manager)
	return body
