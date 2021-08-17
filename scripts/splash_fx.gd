class_name SplashFX
extends Node

## Generador procedural de salpicaduras (particulas 3D cortas) al caer objetos o lanzarse al agua.

## Crea una salpicadura de un solo uso en [param world_pos] y la elimina al terminar.
## [param parent] debe estar dentro del arbol. [param intensity] (util entre 0.6 y 2.2)
## escala el numero, la velocidad y el tamano de las gotas.
static func spawn_splash(parent: Node, world_pos: Vector3, intensity: float = 1.0) -> void:
	var particles := GPUParticles3D.new()
	particles.name = "WaterSplash"
	particles.one_shot = true
	particles.explosiveness = 0.88
	particles.amount = clampi(int(18.0 * intensity), 10, 48)
	particles.lifetime = clampf(0.55 + intensity * 0.25, 0.5, 1.2)
	particles.emitting = true

	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 48.0
	pmat.initial_velocity_min = 2.0 * clampf(intensity, 0.6, 2.2)
	pmat.initial_velocity_max = 5.2 * clampf(intensity, 0.6, 2.5)
	pmat.gravity = Vector3(0.0, -11.0, 0.0)
	pmat.scale_min = 0.10
	pmat.scale_max = 0.26 * clampf(intensity, 0.7, 1.8)
	pmat.color = Color(0.86, 0.96, 1.0, 0.85)
	particles.process_material = pmat

	var drop := SphereMesh.new()
	drop.radius = 0.45
	drop.height = 0.9
	drop.radial_segments = 6
	drop.rings = 4
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.90, 0.97, 1.0, 0.8)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.roughness = 0.2
	drop.material = dmat
	particles.draw_pass_1 = drop

	parent.add_child(particles)
	particles.global_position = world_pos + Vector3(0.0, 0.15, 0.0)

	var timer := parent.get_tree().create_timer(particles.lifetime + 0.4)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)
