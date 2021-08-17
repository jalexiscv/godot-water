class_name PlayerController
extends CharacterBody3D

## Controlador en primera persona.
## Soporta caminar, correr, saltar, nadar en superficie, bucear 3D, oxigeno/respirador y pilotar la balsa.

## Se emite al entrar al agua con velocidad vertical mayor de 2.2 m/s.
## [param intensity] va de 0.7 a 2.0.
signal splash_triggered(world_pos: Vector3, intensity: float)

## Estado de movimiento. Salvo RAFTING, se recalcula en cada paso de fisica segun la
## posicion del cuerpo respecto al agua.
enum MoveState {
	## En tierra, o en agua que no llega a la cintura.
	WALKING,
	## Nadando en la superficie; el cuerpo sigue las olas.
	SWIMMING,
	## Buceo libre en 3D en la direccion de la camara.
	DIVING,
	## Pilotando la balsa, fijo al asiento del timonel.
	RAFTING,
}

## Velocidad a pie en m/s.
@export var walk_speed: float = 5.2
## Velocidad corriendo (Shift) en m/s.
@export var sprint_speed: float = 8.4
## Velocidad nadando en superficie en m/s.
@export var swim_speed: float = 3.8
## Velocidad nadando rapido (Shift) en m/s.
@export var swim_sprint_speed: float = 6.2
## Velocidad buceando en m/s. Con Shift se multiplica por 1.3.
@export var dive_speed: float = 5.4
## Velocidad vertical inicial del salto en m/s.
@export var jump_velocity: float = 5.4
## Radianes de giro por pixel de movimiento del raton.
@export var mouse_sensitivity: float = 0.0022

# Parametros de oxigeno
## Segundos de aire en los pulmones.
@export var max_lung_air: float = 25.0
## Segundos de carga del respirador. No se recarga.
@export var max_rebreather_air: float = 600.0
## Fraccion de pantalla sumergida a partir de la cual la cabeza se considera bajo el agua.
@export var air_coverage_threshold: float = 0.5

var water_manager: WaterManager
var raft: RaftController
var underwater_controller: UnderwaterController

var head: Node3D
var camera: Camera3D

## Estado de movimiento actual.
var move_state: MoveState = MoveState.WALKING
## Nombre del cuerpo de agua si los pies estan dentro; "Tierra" si no.
var current_water_name: String = "Tierra"
## Altura del agua en la posicion del jugador.
var current_water_level: float = 0.0
## Profundidad de la camara bajo la superficie en metros (0 si esta fuera).
var current_depth: float = 0.0
## True si la cintura (0.92 m sobre los pies) esta bajo el agua.
var is_in_water: bool = false

## Vida de 0 a 100. Baja al ahogarse y se recupera fuera del agua.
var health: float = 100.0
## Segundos de aire que quedan en los pulmones.
var lung_air: float = 25.0
## Segundos de carga que quedan en el respirador.
var rebreather_air: float = 600.0
## True si el respirador esta activado (tecla T).
var use_rebreather: bool = false
## True mientras los pulmones estan vacios bajo el agua.
var is_drowning: bool = false
## True si esta pilotando o lo bastante cerca de la balsa para abordar.
var can_interact_raft: bool = false

var _gravity: float = 9.8
var _yaw: float = 0.0
var _pitch: float = 0.0
var _was_in_water: bool = false
var _drown_tick: float = 0.0
var _head_bob_time: float = 0.0

func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	collision_layer = 2
	collision_mask = 1 | 4
	floor_max_angle = deg_to_rad(50.0)
	_build_player_rig()

## Conecta al jugador con el agua, la balsa y el controlador submarino. Llamar despues
## de add_child(). [param target_raft] y [param uw] pueden ser null.
func setup(manager: WaterManager, target_raft: RaftController, uw: UnderwaterController) -> void:
	water_manager = manager
	raft = target_raft
	underwater_controller = uw

func _build_player_rig() -> void:
	var col := CollisionShape3D.new()
	col.name = "BodyCollision"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.75
	col.shape = cap
	col.position = Vector3(0.0, 0.875, 0.0)
	add_child(col)

	head = Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, 1.58, 0.0)
	add_child(head)

	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.fov = 75.0
	camera.near = 0.08
	camera.far = 900.0
	camera.current = true
	head.add_child(camera)

	# Luz frontal sutil de respirador al bucear profundo
	var dive_light := SpotLight3D.new()
	dive_light.name = "DiveLight"
	dive_light.light_color = Color(0.65, 0.92, 1.0)
	dive_light.light_energy = 1.8
	dive_light.spot_range = 24.0
	dive_light.spot_angle = 48.0
	dive_light.visible = false
	camera.add_child(dive_light)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, deg_to_rad(-82.0), deg_to_rad(82.0))
		if move_state != MoveState.RAFTING:
			rotation.y = _yaw
		else:
			head.rotation.y = _yaw
		camera.rotation.x = _pitch

	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			else:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		elif event.keycode == KEY_E:
			_toggle_raft()
		elif event.keycode == KEY_T:
			use_rebreather = not use_rebreather

## Mueve al jugador a [param pos] mirando hacia el rumbo [param look_yaw_deg] (grados
## alrededor de Y). Si esta en la balsa, primero se baja.
func teleport_to(pos: Vector3, look_yaw_deg: float = 0.0) -> void:
	if move_state == MoveState.RAFTING:
		_exit_raft()
	global_position = pos
	velocity = Vector3.ZERO
	_yaw = deg_to_rad(look_yaw_deg)
	_pitch = -0.1
	rotation.y = _yaw
	head.rotation.y = 0.0
	camera.rotation.x = _pitch

func _toggle_raft() -> void:
	if raft == null:
		return
	if move_state == MoveState.RAFTING:
		_exit_raft()
	elif raft.can_board(global_position):
		_enter_raft()

func _enter_raft() -> void:
	move_state = MoveState.RAFTING
	raft.is_piloted = true
	velocity = Vector3.ZERO
	_yaw = 0.0
	head.rotation.y = 0.0
	set_collision_layer_value(2, false)
	set_collision_mask_value(3, false)

func _exit_raft() -> void:
	if raft:
		raft.is_piloted = false
		raft.set_pilot_input(0.0, 0.0)
	move_state = MoveState.WALKING
	global_position += Vector3(0.0, 0.45, 0.0)
	_yaw = rotation.y + head.rotation.y
	rotation.y = _yaw
	head.rotation.y = 0.0
	set_collision_layer_value(2, true)
	set_collision_mask_value(3, true)

func _physics_process(delta: float) -> void:
	_update_water_status()
	_update_oxygen_and_lights(delta)

	can_interact_raft = raft != null and (move_state == MoveState.RAFTING or raft.can_board(global_position))

	if move_state == MoveState.RAFTING:
		_process_rafting()
		return

	var input_vec := _get_move_input()
	var sprinting := Input.is_key_pressed(KEY_SHIFT)

	if move_state == MoveState.DIVING:
		_process_diving(delta, input_vec, sprinting)
	elif move_state == MoveState.SWIMMING:
		_process_swimming(delta, input_vec, sprinting)
	else:
		_process_walking(delta, input_vec, sprinting)

	move_and_slide()

	# Salpicadura al caer en el agua con velocidad
	if is_in_water and not _was_in_water and absf(velocity.y) > 2.2:
		splash_triggered.emit(Vector3(global_position.x, current_water_level, global_position.z), clampf(absf(velocity.y) / 4.5, 0.7, 2.0))
	_was_in_water = is_in_water

## Consulta el agua y decide el estado: WALKING si la cintura esta fuera; DIVING si pulsa
## Ctrl/C, avanza mirando hacia abajo o la camara esta a mas de 0.55 m de profundidad;
## SWIMMING en el resto de casos.
func _update_water_status() -> void:
	if water_manager == null:
		return
	var info := water_manager.get_water_info(global_position)
	current_water_level = float(info["height"])
	var waist_y := global_position.y + 0.92
	var cam_y := camera.global_position.y if camera else (global_position.y + 1.58)
	current_depth = maxf(0.0, current_water_level - cam_y)

	var feet_in_water := global_position.y < current_water_level - 0.1
	is_in_water = waist_y < current_water_level
	current_water_name = str(info["name"]) if feet_in_water else "Tierra"

	if move_state == MoveState.RAFTING:
		return

	if is_in_water:
		var wants_dive_down := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C)
		var looking_down_forward := _pitch < -0.45 and Input.is_key_pressed(KEY_W)
		var deep_under := cam_y < current_water_level - 0.55

		if wants_dive_down or looking_down_forward or deep_under:
			move_state = MoveState.DIVING
		else:
			move_state = MoveState.SWIMMING
	else:
		move_state = MoveState.WALKING

func _process_walking(delta: float, input_vec: Vector2, sprinting: bool) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_key_pressed(KEY_SPACE):
		velocity.y = jump_velocity

	var speed := sprint_speed if sprinting else walk_speed
	# Caminar en agua poco profunda reduce ligeramente la velocidad
	if global_position.y < current_water_level - 0.2:
		speed *= 0.78

	var dir := (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	if dir.length_squared() > 0.001:
		velocity.x = lerpf(velocity.x, dir.x * speed, clampf(delta * 10.0, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, dir.z * speed, clampf(delta * 10.0, 0.0, 1.0))
		if is_on_floor():
			_head_bob_time += delta * (10.0 if sprinting else 7.0)
			head.position.y = 1.58 + sin(_head_bob_time) * 0.04
	else:
		velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		head.position.y = lerpf(head.position.y, 1.58, delta * 8.0)

func _process_swimming(delta: float, input_vec: Vector2, sprinting: bool) -> void:
	var speed := swim_sprint_speed if sprinting else swim_speed
	var dir := (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	velocity.x = lerpf(velocity.x, dir.x * speed, clampf(delta * 4.5, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * speed, clampf(delta * 4.5, 0.0, 1.0))

	# Flotabilidad de superficie: mantiene la cabeza sobre la ola
	var target_y := current_water_level - 1.18
	var y_err := target_y - global_position.y
	velocity.y = lerpf(velocity.y, clampf(y_err * 4.8, -3.5, 4.0), clampf(delta * 6.0, 0.0, 1.0))

	if Input.is_key_pressed(KEY_SPACE):
		if is_on_wall() or is_on_floor():
			velocity.y = jump_velocity * 0.9
		else:
			velocity.y = maxf(velocity.y, 2.2)

	head.position.y = lerpf(head.position.y, 1.58, delta * 6.0)

func _process_diving(delta: float, input_vec: Vector2, sprinting: bool) -> void:
	var speed := (dive_speed * 1.3) if sprinting else dive_speed
	var cam_basis := camera.global_transform.basis
	var move_dir := (cam_basis.x * input_vec.x + cam_basis.z * input_vec.y)
	if Input.is_key_pressed(KEY_SPACE):
		move_dir.y += 1.0
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C):
		move_dir.y -= 1.0
	if move_dir.length_squared() > 0.001:
		move_dir = move_dir.normalized()

	var target_vel := move_dir * speed
	velocity = velocity.lerp(target_vel, clampf(delta * 3.8, 0.0, 1.0))

	# Si el jugador intenta subir por encima de la superficie, transiciona suavemente a natacion
	if global_position.y + 1.25 > current_water_level and velocity.y > 0.2:
		move_state = MoveState.SWIMMING

func _process_rafting() -> void:
	if raft == null or raft.driver_seat == null:
		_exit_raft()
		return
	global_position = raft.driver_seat.global_position
	rotation.y = raft.global_rotation.y

	var forward := 0.0
	if Input.is_key_pressed(KEY_W):
		forward += 1.0
	if Input.is_key_pressed(KEY_S):
		forward -= 1.0
	var turn := 0.0
	if Input.is_key_pressed(KEY_D):
		turn += 1.0
	if Input.is_key_pressed(KEY_A):
		turn -= 1.0
	raft.set_pilot_input(forward, turn)

## Gestiona pulmones, respirador, ahogamiento, reaparicion y la luz de buceo.
func _update_oxygen_and_lights(delta: float) -> void:
	var coverage := underwater_controller.screen_coverage if underwater_controller else (1.0 if current_depth > 0.1 else 0.0)
	var submerged_head := coverage > air_coverage_threshold

	# Luz de buceo automatica al bajar de 2.5 metros o con respirador activo bajo agua
	var dive_light := camera.get_node_or_null("DiveLight") as SpotLight3D
	if dive_light:
		dive_light.visible = submerged_head and (use_rebreather or current_depth > 2.5)

	is_drowning = false
	if submerged_head:
		if use_rebreather and rebreather_air > 0.0:
			rebreather_air = maxf(0.0, rebreather_air - delta)
			lung_air = minf(max_lung_air, lung_air + delta * 4.0)
		else:
			lung_air = maxf(0.0, lung_air - delta)
			if lung_air <= 0.0:
				is_drowning = true
				_drown_tick += delta
				if _drown_tick >= 0.75:
					_drown_tick = 0.0
					health = maxf(0.0, health - 10.0)
					if health <= 0.0:
						health = 100.0
						lung_air = max_lung_air
						teleport_to(Vector3(0.0, 4.2, 16.0), 180.0)
	else:
		lung_air = minf(max_lung_air, lung_air + delta * 8.0)
		health = minf(100.0, health + delta * 3.0)
		_drown_tick = 0.0

func _get_move_input() -> Vector2:
	var x := 0.0
	var y := 0.0
	if Input.is_key_pressed(KEY_A):
		x -= 1.0
	if Input.is_key_pressed(KEY_D):
		x += 1.0
	if Input.is_key_pressed(KEY_W):
		y -= 1.0
	if Input.is_key_pressed(KEY_S):
		y += 1.0
	return Vector2(x, y)

## Nombre legible del estado actual, para el HUD.
func get_state_name() -> String:
	match move_state:
		MoveState.WALKING:
			return "Caminando"
		MoveState.SWIMMING:
			return "Nadando"
		MoveState.DIVING:
			return "Buceando"
		MoveState.RAFTING:
			return "En Balsa"
	return ""
