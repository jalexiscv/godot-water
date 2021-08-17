class_name WeatherController
extends Node3D

## Sistema de clima, lluvia y charcos.
## Actualiza los Global Shader Parameters (rain_amount, water_flood_level) para mojar el terreno,
## formar charcos reflectantes y secarlos gradualmente al parar la lluvia.

## Estado del clima. Define la intensidad de lluvia objetivo y la velocidad de mojado.
enum WeatherState {
	## Sin lluvia: el suelo se seca.
	CLEAR,
	## Lluvia ligera: intensidad objetivo 0.52.
	LIGHT_RAIN,
	## Tormenta: intensidad objetivo 1.0.
	HEAVY_RAIN,
}

## Velocidad por segundo a la que se empapa el suelo mientras llueve.
@export var cracks_delta_rain: float = 0.16
## Velocidad por segundo a la que se seca el suelo.
@export var cracks_delta_dry: float = 0.07
## Nivel de charcos con tiempo seco; nunca baja de aqui.
@export var puddles_min_level: float = 0.15
## Velocidad por segundo a la que crecen los charcos mientras llueve.
@export var puddles_delta_rain: float = 0.11
## Velocidad por segundo a la que se secan los charcos.
@export var puddles_delta_dry: float = 0.045

## Estado actual. Se puede asignar directamente; la lluvia evoluciona hacia el.
var weather_state: WeatherState = WeatherState.CLEAR
## Intensidad de lluvia real, de 0 a 1. Se publica en el global de shader "rain_amount".
var rain_intensity: float = 0.0
## Humedad general del suelo, de 0 a 1 (componente x de "water_flood_level").
var water_level_cracks: float = 0.0
## Nivel de los charcos, de puddles_min_level a 1 (componente y de "water_flood_level").
var water_level_puddles: float = 0.15

var follow_target: Node3D
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var underwater_controller: UnderwaterController

var _rain_particles: GPUParticles3D
var _base_sun_energy: float = 1.25

func _ready() -> void:
	_build_rain_particles()
	_push_shader_globals()

## [param target]: nodo al que sigue la lluvia. [param sun] y [param env]: luz y entorno
## que se oscurecen al llover. [param uw]: para ocultar la lluvia bajo el agua.
func setup(target: Node3D, sun: DirectionalLight3D, env: WorldEnvironment, uw: UnderwaterController) -> void:
	follow_target = target
	sun_light = sun
	world_env = env
	underwater_controller = uw
	if sun_light:
		_base_sun_energy = sun_light.light_energy

## Pasa al siguiente estado (Despejado -> Lluvia ligera -> Tormenta) y lo devuelve.
func cycle_weather() -> WeatherState:
	var next := (int(weather_state) + 1) % 3
	weather_state = next as WeatherState
	return weather_state

## Nombre legible del estado actual, para el HUD.
func get_weather_name() -> String:
	match weather_state:
		WeatherState.CLEAR:
			return "Despejado"
		WeatherState.LIGHT_RAIN:
			return "Lluvia Ligera"
		WeatherState.HEAVY_RAIN:
			return "Tormenta"
	return ""

func _process(delta: float) -> void:
	var target_rain := 0.0
	if weather_state == WeatherState.LIGHT_RAIN:
		target_rain = 0.52
	elif weather_state == WeatherState.HEAVY_RAIN:
		target_rain = 1.0

	var is_raining := target_rain > 0.01
	rain_intensity = move_toward(rain_intensity, target_rain, 0.35 * delta)

	if is_raining:
		var mult := 0.65 if weather_state == WeatherState.LIGHT_RAIN else 1.15
		water_level_cracks = clampf(water_level_cracks + cracks_delta_rain * mult * delta, 0.0, 1.0)
		water_level_puddles = clampf(water_level_puddles + puddles_delta_rain * mult * delta, puddles_min_level, 1.0)
	else:
		water_level_cracks = clampf(water_level_cracks - cracks_delta_dry * delta, 0.0, 1.0)
		water_level_puddles = clampf(water_level_puddles - puddles_delta_dry * delta, puddles_min_level, 1.0)

	_push_shader_globals()
	_update_atmosphere_and_particles()

## Publica rain_amount y water_flood_level para todos los shaders.
func _push_shader_globals() -> void:
	RenderingServer.global_shader_parameter_set("rain_amount", rain_intensity)
	RenderingServer.global_shader_parameter_set("water_flood_level", Vector2(water_level_cracks, water_level_puddles))

func _update_atmosphere_and_particles() -> void:
	if follow_target and _rain_particles:
		_rain_particles.global_position = follow_target.global_position + Vector3(0.0, 14.0, 0.0)
		var submerged := underwater_controller != null and underwater_controller.screen_coverage > 0.5
		_rain_particles.emitting = rain_intensity > 0.05 and not submerged
		_rain_particles.amount_ratio = clampf(rain_intensity, 0.15, 1.0)

	if sun_light:
		sun_light.light_energy = lerpf(_base_sun_energy, _base_sun_energy * 0.42, rain_intensity)

	if world_env and world_env.environment:
		var env := world_env.environment
		env.fog_density = lerpf(0.0018, 0.0085, rain_intensity)
		env.fog_light_color = Color(0.68, 0.80, 0.90).lerp(Color(0.36, 0.42, 0.48), rain_intensity)

func _build_rain_particles() -> void:
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "RainParticles"
	_rain_particles.amount = 900
	_rain_particles.lifetime = 1.05
	_rain_particles.emitting = false
	_rain_particles.visibility_aabb = AABB(Vector3(-24.0, -24.0, -24.0), Vector3(48.0, 30.0, 48.0))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(20.0, 1.0, 20.0)
	pmat.direction = Vector3(0.08, -1.0, 0.04)
	pmat.spread = 3.0
	pmat.initial_velocity_min = 22.0
	pmat.initial_velocity_max = 28.0
	pmat.gravity = Vector3.ZERO
	_rain_particles.process_material = pmat

	var drop := BoxMesh.new()
	drop.size = Vector3(0.018, 0.65, 0.018)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.75, 0.85, 0.95, 0.42)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = dmat
	_rain_particles.draw_pass_1 = drop

	add_child(_rain_particles)
