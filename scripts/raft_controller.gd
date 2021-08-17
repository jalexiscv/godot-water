class_name RaftController
extends BuoyancyBody

## Balsa de madera navegable.
## Hereda flotabilidad multipunto (6 flotadores en esquinas y centro), permite embarcar con E,
## remar adelante/atras (W/S), girar con torque (A/D) y genera estela de espuma atras.

## Fuerza de remo en newtons, aplicada a lo largo de la proa (-Z).
@export var paddle_force: float = 1350.0
## Par de giro alrededor del eje vertical.
@export var turn_torque: float = 950.0
## Velocidad horizontal maxima en m/s. Solo se limita mientras se pilota en el agua.
@export var max_speed: float = 8.5

## Punto donde se coloca el jugador mientras pilota.
var driver_seat: Marker3D
var oar_pivot: Node3D
var wake_particles: GPUParticles3D
## True mientras el jugador pilota. Lo activa y desactiva PlayerController.
var is_piloted: bool = false

var _oar_anim_time: float = 0.0
var _paddle_input: float = 0.0
var _turn_input: float = 0.0

func _ready() -> void:
	mass = 180.0
	body_density = 520.0
	probe_radius = 0.44
	water_drag = 0.65
	water_angular_drag = 1.45
	wave_slope_push = 1.1
	# Centro de masa ligeramente bajo para estabilidad realista en olas fuertes
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.35, 0.0)

	probe_offsets = [
		Vector3(-1.35, -0.15, -2.0),
		Vector3(1.35, -0.15, -2.0),
		Vector3(-1.35, -0.15, 0.0),
		Vector3(1.35, -0.15, 0.0),
		Vector3(-1.35, -0.15, 2.0),
		Vector3(1.35, -0.15, 2.0),
	]

	_build_raft_geometry()
	super._ready()

## Entrada del piloto, ambos valores de -1 a 1. [param forward] positivo rema hacia la
## proa; [param turn] positivo gira a la derecha.
func set_pilot_input(forward: float, turn: float) -> void:
	_paddle_input = clampf(forward, -1.0, 1.0)
	_turn_input = clampf(turn, -1.0, 1.0)

## True si [param player_pos] esta a menos de 4.5 m del centro de la balsa.
func can_board(player_pos: Vector3) -> bool:
	return global_position.distance_to(player_pos) < 4.5

func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	if is_piloted and in_water:
		# Empuje horizontal alineado con la proa de la balsa (-Z)
		var forward_dir := -global_transform.basis.z
		forward_dir.y = 0.0
		if forward_dir.length_squared() > 0.001:
			forward_dir = forward_dir.normalized()

		if absf(_paddle_input) > 0.05:
			apply_central_force(forward_dir * (_paddle_input * paddle_force))

		if absf(_turn_input) > 0.05:
			apply_torque(Vector3.UP * (-_turn_input * turn_torque))

		# Limite de velocidad horizontal
		var horiz := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		if horiz.length() > max_speed:
			horiz = horiz.normalized() * max_speed
			linear_velocity.x = horiz.x
			linear_velocity.z = horiz.z

	# Animacion del remo y estela de espuma
	var speed_h := Vector2(linear_velocity.x, linear_velocity.z).length()
	if oar_pivot:
		if is_piloted and (absf(_paddle_input) > 0.05 or absf(_turn_input) > 0.05):
			_oar_anim_time += delta * 5.0
			oar_pivot.rotation.x = sin(_oar_anim_time) * 0.42
			oar_pivot.rotation.y = -_turn_input * 0.35 + cos(_oar_anim_time) * 0.16
		else:
			oar_pivot.rotation.x = lerpf(oar_pivot.rotation.x, 0.15, delta * 5.0)
			oar_pivot.rotation.y = lerpf(oar_pivot.rotation.y, 0.0, delta * 5.0)

	if wake_particles:
		wake_particles.emitting = in_water and speed_h > 1.2

func _build_raft_geometry() -> void:
	var log_mat := StandardMaterial3D.new()
	log_mat.albedo_color = Color(0.41, 0.27, 0.15)
	log_mat.roughness = 0.88

	var plank_mat := StandardMaterial3D.new()
	plank_mat.albedo_color = Color(0.55, 0.39, 0.22)
	plank_mat.roughness = 0.85

	var flag_mat := StandardMaterial3D.new()
	flag_mat.albedo_color = Color(0.86, 0.26, 0.18)
	flag_mat.roughness = 0.7

	# 7 troncos longitudinales
	var log_mesh := CylinderMesh.new()
	log_mesh.top_radius = 0.22
	log_mesh.bottom_radius = 0.22
	log_mesh.height = 4.6

	for i in range(-3, 4):
		var log_node := MeshInstance3D.new()
		log_node.mesh = log_mesh
		log_node.material_override = log_mat
		log_node.rotation_degrees.x = 90.0
		log_node.position = Vector3(float(i) * 0.44, -0.05, 0.0)
		add_child(log_node)

	# Cubierta de tablones transversales
	var deck_mesh := BoxMesh.new()
	deck_mesh.size = Vector3(3.05, 0.12, 3.6)
	var deck := MeshInstance3D.new()
	deck.mesh = deck_mesh
	deck.material_override = plank_mat
	deck.position = Vector3(0.0, 0.18, 0.0)
	add_child(deck)

	# Mastil pequeno en proa con banderin rojo para orientacion clara
	var mast_mesh := CylinderMesh.new()
	mast_mesh.top_radius = 0.05
	mast_mesh.bottom_radius = 0.07
	mast_mesh.height = 2.6
	var mast := MeshInstance3D.new()
	mast.mesh = mast_mesh
	mast.material_override = log_mat
	mast.position = Vector3(0.0, 1.45, -1.55)
	add_child(mast)

	var flag_mesh := BoxMesh.new()
	flag_mesh.size = Vector3(0.04, 0.42, 0.85)
	var flag := MeshInstance3D.new()
	flag.mesh = flag_mesh
	flag.material_override = flag_mat
	flag.position = Vector3(0.0, 2.45, -1.1)
	add_child(flag)

	# Pivote del remo en popa (+Z)
	oar_pivot = Node3D.new()
	oar_pivot.name = "OarPivot"
	oar_pivot.position = Vector3(0.0, 0.45, 1.85)
	add_child(oar_pivot)

	var handle_mesh := CylinderMesh.new()
	handle_mesh.top_radius = 0.04
	handle_mesh.bottom_radius = 0.04
	handle_mesh.height = 2.2
	var handle := MeshInstance3D.new()
	handle.mesh = handle_mesh
	handle.material_override = plank_mat
	handle.rotation_degrees.x = 55.0
	handle.position = Vector3(0.0, -0.35, 0.55)
	oar_pivot.add_child(handle)

	var blade_mesh := BoxMesh.new()
	blade_mesh.size = Vector3(0.28, 0.05, 0.72)
	var blade := MeshInstance3D.new()
	blade.mesh = blade_mesh
	blade.material_override = log_mat
	blade.rotation_degrees.x = 55.0
	blade.position = Vector3(0.0, -0.95, 1.38)
	oar_pivot.add_child(blade)

	# Asiento del timonel
	driver_seat = Marker3D.new()
	driver_seat.name = "DriverSeat"
	driver_seat.position = Vector3(0.0, 0.30, 1.15)
	add_child(driver_seat)

	# Estela de espuma trasera
	wake_particles = GPUParticles3D.new()
	wake_particles.name = "FoamWake"
	wake_particles.amount = 36
	wake_particles.lifetime = 1.6
	wake_particles.emitting = false
	wake_particles.position = Vector3(0.0, 0.05, 2.25)

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(1.1, 0.05, 0.15)
	pmat.direction = Vector3(0.0, 0.05, 1.0)
	pmat.spread = 22.0
	pmat.initial_velocity_min = 0.4
	pmat.initial_velocity_max = 1.1
	pmat.gravity = Vector3.ZERO
	pmat.scale_min = 0.35
	pmat.scale_max = 0.95
	pmat.color = Color(0.92, 0.98, 1.0, 0.55)
	wake_particles.process_material = pmat

	var quad := PlaneMesh.new()
	quad.size = Vector2(0.85, 0.85)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(0.92, 0.98, 1.0, 0.55)
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = qmat
	wake_particles.draw_pass_1 = quad
	add_child(wake_particles)

	# Colisionador principal de la balsa
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.15, 0.48, 4.55)
	col.shape = box
	col.position = Vector3(0.0, 0.02, 0.0)
	add_child(col)
