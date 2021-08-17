class_name UnderwaterController
extends CanvasLayer

## Controlador optico y sonoro submarino.
## - Calcula el porcentaje real de pantalla sumergida (screen_coverage) proyectando el near plane.
## - Aplica postproceso de menisco, tinte por profundidad, distorsion y blur.
## - Activa burbujas 3D frente a la camara y modula el filtro LowPass + audio procedural de mar.

## Profundidad en metros a la que el tinte, el desenfoque y el filtro de audio llegan a
## su maximo.
@export var max_depth_for_tint: float = 16.0

var water_manager: WaterManager
var camera: Camera3D

## Fraccion de la pantalla, desde el borde inferior, que queda bajo el agua (0 a 1).
var screen_coverage: float = 0.0
## Profundidad de la camara bajo la superficie en metros.
var depth_under_water: float = 0.0
## True si alguna parte de la pantalla esta bajo el agua (screen_coverage > 0.01).
var is_underwater: bool = false

var _overlay_rect: ColorRect
var _post_material: ShaderMaterial
var _bubbles: GPUParticles3D
var _lowpass_effect: AudioEffectLowPassFilter

# Audio ambiental procedural (olas + murmullo submarino sin archivos externos)
var _audio_player: AudioStreamPlayer
var _audio_playback: AudioStreamGeneratorPlayback
var _audio_phase: float = 0.0
var _lp_state: float = 0.0
var _audio_rng := RandomNumberGenerator.new()

func _ready() -> void:
	layer = 5
	_audio_rng.seed = 9001
	_setup_post_overlay()
	_setup_audio()

func _exit_tree() -> void:
	_audio_playback = null
	if is_instance_valid(_audio_player):
		_audio_player.stop()
		_audio_player.stream = null
	if _lowpass_effect:
		AudioServer.set_bus_effect_enabled(0, 0, false)

## Entrega el gestor de agua y la camara, y crea las burbujas como hijas de la camara.
func setup(manager: WaterManager, cam: Camera3D) -> void:
	water_manager = manager
	camera = cam
	_setup_bubbles()

func _setup_post_overlay() -> void:
	_overlay_rect = ColorRect.new()
	_overlay_rect.name = "UnderwaterPostRect"
	_overlay_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_rect.visible = false

	var shader := load("res://shaders/underwater_post.gdshader") as Shader
	_post_material = ShaderMaterial.new()
	_post_material.shader = shader
	_overlay_rect.material = _post_material
	add_child(_overlay_rect)

func _setup_bubbles() -> void:
	if camera == null:
		return
	_bubbles = GPUParticles3D.new()
	_bubbles.name = "UnderwaterBubbles"
	_bubbles.amount = 34
	_bubbles.lifetime = 2.4
	_bubbles.emitting = false
	_bubbles.position = Vector3(0.0, -0.45, -1.6)

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(1.6, 0.7, 1.2)
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 15.0
	pmat.initial_velocity_min = 0.45
	pmat.initial_velocity_max = 1.15
	pmat.gravity = Vector3(0.0, 0.35, 0.0)
	pmat.scale_min = 0.025
	pmat.scale_max = 0.085
	_bubbles.process_material = pmat

	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 6
	sphere.rings = 4
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.82, 0.96, 1.0, 0.55)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.roughness = 0.1
	smat.emission_enabled = true
	smat.emission = Color(0.35, 0.72, 0.85)
	smat.emission_energy_multiplier = 0.4
	sphere.material = smat
	_bubbles.draw_pass_1 = sphere
	camera.add_child(_bubbles)

## Localiza el filtro pasa-bajos (bus 0, efecto 0 de default_bus_layout.tres) y arranca
## el audio ambiental procedural.
func _setup_audio() -> void:
	if AudioServer.get_bus_effect_count(0) > 0:
		var eff := AudioServer.get_bus_effect(0, 0)
		if eff is AudioEffectLowPassFilter:
			_lowpass_effect = eff

	# En modo headless (driver Dummy) evitamos activar el generador de audio
	if DisplayServer.get_name() == "headless":
		return

	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.2

	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "OceanAmbientAudio"
	_audio_player.stream = gen
	_audio_player.volume_db = -14.0
	add_child(_audio_player)
	_audio_player.play()
	_audio_playback = _audio_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _process(_delta: float) -> void:
	if water_manager == null or camera == null:
		return

	var cam_pos := camera.global_position
	var info := water_manager.get_water_info(cam_pos)
	var water_y: float = float(info["height"])

	# Calcula cobertura real de la pantalla proyectando el plano cercano
	var vp_size := get_viewport().get_visible_rect().size
	var near_d := camera.near + 0.015
	var top_left := camera.project_position(Vector2(0.0, 0.0), near_d)
	var bot_left := camera.project_position(Vector2(0.0, vp_size.y), near_d)
	var top_right := camera.project_position(Vector2(vp_size.x, 0.0), near_d)

	var span_y := top_left.y - bot_left.y
	var tilt := 0.0
	if absf(span_y) > 0.0005:
		screen_coverage = clampf((water_y - bot_left.y) / span_y, 0.0, 1.0)
		tilt = clampf((top_right.y - top_left.y) / maxf(absf(span_y), 0.05), -0.35, 0.35)
	else:
		screen_coverage = 1.0 if cam_pos.y < water_y else 0.0

	depth_under_water = maxf(0.0, water_y - cam_pos.y)
	is_underwater = screen_coverage > 0.01

	_overlay_rect.visible = is_underwater
	if is_underwater and _post_material:
		var depth_norm := clampf(depth_under_water / max_depth_for_tint, 0.0, 1.0)
		_post_material.set_shader_parameter("screen_coverage", screen_coverage)
		_post_material.set_shader_parameter("waterline_tilt", tilt)
		_post_material.set_shader_parameter("depth_factor", depth_norm)
		_post_material.set_shader_parameter("water_tint", info["tint"])
		_post_material.set_shader_parameter("deep_tint", info["deep_tint"])
		_post_material.set_shader_parameter("effect_time", water_manager.water_time)

	if _bubbles:
		_bubbles.emitting = screen_coverage > 0.65

	# Filtro pasa-bajos dependiente de la profundidad
	if _lowpass_effect:
		var enable_lp := screen_coverage > 0.45
		AudioServer.set_bus_effect_enabled(0, 0, enable_lp)
		if enable_lp:
			var depth_norm := clampf(depth_under_water / max_depth_for_tint, 0.0, 1.0)
			_lowpass_effect.cutoff_hz = lerpf(1600.0, 420.0, depth_norm)

	_fill_ambient_audio(cam_pos, water_y)

## Rellena el buffer del generador con ruido filtrado: mas fuerte cerca del agua y mas
## apagado bajo ella.
func _fill_ambient_audio(cam_pos: Vector3, water_y: float) -> void:
	if _audio_playback == null:
		return
	var frames := _audio_playback.get_frames_available()
	if frames <= 0:
		return

	# Mas fuerte cerca del agua o bajo el agua
	var dist_to_water := absf(cam_pos.y - water_y)
	var vol_gain := clampf(1.0 - dist_to_water / 28.0, 0.12, 1.0)
	var surf_filter := 0.045 if is_underwater else 0.11

	for _i in range(frames):
		_audio_phase += 1.0 / 22050.0
		var swell := 0.65 + 0.35 * sin(_audio_phase * 0.9)
		var white := _audio_rng.randf_range(-1.0, 1.0)
		_lp_state += (white - _lp_state) * surf_filter
		var sample := _lp_state * swell * vol_gain * 0.35
		_audio_playback.push_frame(Vector2(sample, sample))
