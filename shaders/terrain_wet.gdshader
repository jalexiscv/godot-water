shader_type spatial;
render_mode specular_schlick_ggx;

// Parametros globales de humedad, nivel de charcos y nivel de causticas
global uniform float rain_amount;
global uniform vec2 water_flood_level;
global uniform float water_ocean_level;
global uniform float water_time;

uniform float lake_level = 7.8;
uniform vec2 lake_center = vec2(0.0, -52.0);
uniform float lake_radius = 19.5;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = clamp(p - i, vec2(0.0), vec2(1.0));
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.05;
		a *= 0.5;
	}
	return v;
}

// Causticas procedurales proyectadas bajo el nivel del agua
float caustics(vec2 p, float t) {
	vec2 p1 = p * 0.35 + vec2(t * 0.14, t * 0.11);
	vec2 p2 = p * 0.42 + vec2(-t * 0.12, t * 0.16);
	float n1 = abs(noise(p1) * 2.0 - 1.0);
	float n2 = abs(noise(p2) * 2.0 - 1.0);
	float c = pow(clamp(1.0 - min(n1, n2) * 1.85, 0.0, 1.0), 3.0);
	return c;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float h = v_world_pos.y;
	float slope = clamp(v_world_normal.y, 0.0, 1.0);
	float n_large = fbm(v_world_pos.xz * 0.07);
	float n_detail = fbm(v_world_pos.xz * 0.55);

	// Biomas por altura y pendiente: fondo marino -> arena -> hierba -> roca
	vec3 seabed_col = mix(vec3(0.28, 0.27, 0.21), vec3(0.16, 0.22, 0.19), n_large);
	vec3 sand_col = mix(vec3(0.56, 0.47, 0.32), vec3(0.46, 0.38, 0.25), n_detail);
	vec3 grass_col = mix(vec3(0.14, 0.30, 0.11), vec3(0.23, 0.38, 0.15), n_large);
	vec3 rock_col = mix(vec3(0.26, 0.27, 0.28), vec3(0.39, 0.38, 0.36), n_detail);

	vec3 col = mix(seabed_col, sand_col, smoothstep(-3.0, 0.4, h));
	col = mix(col, grass_col, smoothstep(2.2, 4.8, h + n_large * 1.4));
	float rock_mask = smoothstep(0.84, 0.60, slope);
	col = mix(col, rock_col, rock_mask);

	// Orilla de arena/barro alrededor del lago de montana
	float lake_dist = length(v_world_pos.xz - lake_center);
	float in_lake_basin = smoothstep(lake_radius + 3.5, lake_radius - 1.5, lake_dist);
	if (in_lake_basin > 0.01) {
		float lake_shore = smoothstep(lake_level + 1.6, lake_level - 1.2, h) * in_lake_basin;
		col = mix(col, vec3(0.36, 0.33, 0.25), lake_shore * 0.85);
	}

	float roughness = mix(0.92, 0.78, rock_mask);

	// Zona humeda de la playa por oleaje
	float shore_wet = smoothstep(water_ocean_level + 1.6, water_ocean_level + 0.1, h);

	// Humedad global y charcos por lluvia
	float cracks_wet = water_flood_level.x;
	float puddles_level = water_flood_level.y;
	float flatness = smoothstep(0.86, 0.98, slope);
	float above_sea = smoothstep(water_ocean_level + 0.3, water_ocean_level + 1.5, h);
	float puddle_noise = fbm(v_world_pos.xz * 0.14);
	float puddle_mask = smoothstep(0.95 - puddles_level * 0.62, 1.03 - puddles_level * 0.62, puddle_noise) * flatness * above_sea;

	// Oscurecimiento por humedad general y charcos
	float wetness = clamp(max(shore_wet * 0.85, max(cracks_wet * 0.65, puddle_mask)), 0.0, 1.0);
	col *= mix(1.0, 0.48, wetness);
	roughness = mix(roughness, 0.05, clamp(max(shore_wet * 0.7, puddle_mask), 0.0, 1.0));

	// Ondas de gotas sobre charcos activos cuando llueve
	if (puddle_mask > 0.15 && rain_amount > 0.05) {
		vec2 cell = floor(v_world_pos.xz * 2.5);
		vec2 fp = fract(v_world_pos.xz * 2.5) - 0.5;
		float phase = fract(water_time * 2.3 + hash21(cell));
		float ring = sin((length(fp) - phase * 0.42) * 38.0) * (1.0 - phase) * smoothstep(0.45, 0.0, length(fp));
		vec3 flat_n = normalize(vec3(ring * rain_amount * 0.35, 1.0, ring * rain_amount * 0.35));
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(flat_n, 0.0)).xyz, puddle_mask));
	} else if (puddle_mask > 0.1) {
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, puddle_mask * 0.9));
	}

	// Causticas submarinas (tanto en oceano como en el lago de montana)
	float under_ocean = clamp(water_ocean_level - h, 0.0, 30.0);
	float under_lake = (lake_dist < lake_radius) ? clamp(lake_level - h, 0.0, 15.0) : 0.0;
	float sub_depth = max(under_ocean, under_lake);
	if (sub_depth > 0.05) {
		float c = caustics(v_world_pos.xz, water_time);
		float depth_fade = smoothstep(0.05, 0.6, sub_depth) * exp(-sub_depth * 0.11);
		float light_fade = 1.0 - rain_amount * 0.45;
		col += vec3(0.45, 0.85, 0.95) * c * depth_fade * light_fade * max(slope, 0.15) * 0.75;
	}

	ALBEDO = col;
	ROUGHNESS = roughness;
	SPECULAR = mix(0.35, 0.9, wetness);
}
