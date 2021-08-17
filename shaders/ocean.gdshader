shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

global uniform float water_time;
global uniform float water_ocean_level;
global uniform float rain_amount;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

// Mapa de costa generado desde el terreno
// R = altura normalizada, G = calma de olas (0 playa -> 1 mar profundo), B = banda de espuma costera
uniform sampler2D shore_mask : repeat_disable, filter_linear;
uniform vec2 terrain_origin = vec2(-120.0, -120.0);
uniform float terrain_size = 240.0;

// 6 ondas Gerstner sincronizadas con OceanSystem.gd (xy = dir, z = steepness, w = wavelength)
uniform vec4 wave_0 = vec4(0.97, 0.24, 0.22, 34.0);
uniform vec4 wave_1 = vec4(0.85, -0.52, 0.18, 22.0);
uniform vec4 wave_2 = vec4(0.45, 0.89, 0.15, 13.5);
uniform vec4 wave_3 = vec4(-0.35, 0.93, 0.12, 8.5);
uniform vec4 wave_4 = vec4(0.92, 0.39, 0.09, 5.2);
uniform vec4 wave_5 = vec4(-0.72, -0.69, 0.07, 3.4);

uniform float wave_scale : hint_range(0.0, 2.0) = 1.0;
uniform float wave_speed : hint_range(0.0, 3.0) = 1.0;
uniform int active_waves : hint_range(0, 6) = 6;

// Parametros opticos del agua
uniform vec3 absorption_coeff = vec3(0.42, 0.08, 0.045);
uniform vec3 shallow_color : source_color = vec3(0.11, 0.56, 0.62);
uniform vec3 deep_color : source_color = vec3(0.012, 0.09, 0.17);
uniform vec3 sss_color : source_color = vec3(0.08, 0.48, 0.42);
uniform vec3 foam_color : source_color = vec3(0.92, 0.96, 0.99);
uniform float refraction_strength : hint_range(0.0, 0.15) = 0.035;
uniform float fresnel_power : hint_range(1.0, 8.0) = 5.0;
uniform float foam_depth_threshold : hint_range(0.05, 3.0) = 1.1;
uniform float crest_foam_threshold : hint_range(0.2, 1.5) = 0.58;

varying vec3 v_world_pos;
varying float v_crest_factor;
varying float v_shore_foam;
varying float v_shore_calm;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = clamp(p - i, vec2(0.0), vec2(1.0));
	// Curva quintica C2-continua para evitar lineas de rejilla en reflejos especulares
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(p);
		p = rot * p * 2.03 + vec2(13.7, 7.1);
		a *= 0.5;
	}
	return v;
}

vec3 eval_gerstner(vec4 wave, vec2 xz, float t, float scale, inout vec3 tangent, inout vec3 binormal, inout float jacobian_acc) {
	float steep = wave.z * scale;
	if (steep <= 0.0001 || wave.w <= 0.01) {
		return vec3(0.0);
	}
	float k = 6.2831853 / wave.w;
	float c = sqrt(9.8 / k);
	vec2 d = normalize(wave.xy);
	float f = k * (dot(d, xz) - c * t);
	float a = steep / k;

	float sf = sin(f);
	float cf = cos(f);

	tangent += vec3(
		-d.x * d.x * (steep * sf),
		d.x * (steep * cf),
		-d.x * d.y * (steep * sf)
	);
	binormal += vec3(
		-d.x * d.y * (steep * sf),
		d.y * (steep * cf),
		-d.y * d.y * (steep * sf)
	);

	// Aproximacion de compresion de cresta (espuma por Jacobiano)
	jacobian_acc += steep * sf;

	return vec3(d.x * (a * cf), a * sf, d.y * (a * cf));
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 mask_uv = (world.xz - terrain_origin) / terrain_size;
	vec4 shore_data = vec4(0.1, 1.0, 0.0, 1.0);
	if (mask_uv.x >= 0.0 && mask_uv.x <= 1.0 && mask_uv.y >= 0.0 && mask_uv.y <= 1.0) {
		shore_data = texture(shore_mask, mask_uv);
	}

	float shore_calm = mix(0.12, 1.0, shore_data.g);
	// Atenuacion a larga distancia para evitar aliasing en el horizonte
	float cam_dist = length(world.xz - CAMERA_POSITION_WORLD.xz);
	float dist_fade = 1.0 - smoothstep(140.0, 420.0, cam_dist);
	float eff_scale = wave_scale * shore_calm * dist_fade;

	float t = water_time * wave_speed;
	vec3 tangent = vec3(1.0, 0.0, 0.0);
	vec3 binormal = vec3(0.0, 0.0, 1.0);
	vec3 disp = vec3(0.0);
	float jacobian_acc = 0.0;

	if (active_waves > 0) disp += eval_gerstner(wave_0, world.xz, t, eff_scale, tangent, binormal, jacobian_acc);
	if (active_waves > 1) disp += eval_gerstner(wave_1, world.xz, t, eff_scale, tangent, binormal, jacobian_acc);
	if (active_waves > 2) disp += eval_gerstner(wave_2, world.xz, t, eff_scale, tangent, binormal, jacobian_acc);
	if (active_waves > 3) disp += eval_gerstner(wave_3, world.xz, t, eff_scale, tangent, binormal, jacobian_acc);
	if (active_waves > 4) disp += eval_gerstner(wave_4, world.xz, t, eff_scale, tangent, binormal, jacobian_acc);
	if (active_waves > 5) disp += eval_gerstner(wave_5, world.xz, t, eff_scale, tangent, binormal, jacobian_acc);

	VERTEX += disp;
	NORMAL = normalize(cross(binormal, tangent));

	v_world_pos = world + disp;
	v_crest_factor = clamp(jacobian_acc, 0.0, 1.5);
	v_shore_foam = shore_data.b;
	v_shore_calm = shore_data.g;
}

void fragment() {
	float t = water_time * wave_speed;

	// Micro-ondulaciones capilares analiticas (sin rejilla de ruido -> reflejos 100% organicos)
	vec2 p_xz = v_world_pos.xz;
	vec2 grad = vec2(0.0);
	float amp_sum = 0.0;
	vec2 dirs[6] = {
		vec2(0.95, 0.31),
		vec2(-0.42, 0.91),
		vec2(0.68, -0.73),
		vec2(-0.88, -0.47),
		vec2(0.24, 0.97),
		vec2(-0.96, 0.28)
	};
	float freqs[6] = { 0.85, 1.35, 2.15, 3.25, 4.9, 7.1 };
	float spds[6]  = { 1.4, -1.9, 2.5, -3.1, 3.8, -4.5 };
	float amps[6]  = { 0.065, 0.052, 0.040, 0.030, 0.022, 0.015 };
	for (int i = 0; i < 6; i++) {
		float phase = dot(p_xz, dirs[i]) * freqs[i] + t * spds[i];
		grad += dirs[i] * (cos(phase) * amps[i]);
		amp_sum += sin(phase) * 0.5 + 0.5;
	}

	// Gotas de lluvia sobre la superficie del mar (con radio suave para evitar bordes de celda)
	float rain_ripples = 0.0;
	if (rain_amount > 0.01) {
		mat2 r1 = mat2(vec2(0.88, 0.47), vec2(-0.47, 0.88));
		vec2 rp = (r1 * p_xz) * 1.4;
		vec2 cell = floor(rp);
		vec2 fpos = (rp - cell) - 0.5;
		float rnd = hash21(cell);
		float phase = fract(water_time * 1.6 + rnd);
		float dist = length(fpos);
		float env = smoothstep(0.42, 0.18, dist) * (1.0 - phase) * smoothstep(0.0, 0.15, phase);
		float ring = sin((dist - phase * 0.38) * 36.0) * env;
		rain_ripples = ring * rain_amount * 0.14;
	}

	vec3 detail_offset = vec3(grad.x + rain_ripples, 0.0, grad.y + rain_ripples);
	vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz + detail_offset);
	if (!FRONT_FACING) {
		world_n = -world_n;
	}
	vec3 view_n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	NORMAL = view_n;

	// Reconstruccion de profundidad real del fondo marino
	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw * 2.0 - 1.0);
	#else
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	#endif
	vec4 scene_view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	scene_view.xyz /= scene_view.w;
	float scene_depth = -scene_view.z;
	float surface_depth = -VERTEX.z;
	float water_depth = max(0.0, scene_depth - surface_depth);

	// Refraccion con proteccion de bordes para evitar artefactos sobre objetos fuera del agua
	vec2 refract_uv = SCREEN_UV + view_n.xy * refraction_strength * clamp(water_depth * 0.5, 0.0, 1.0);
	float refr_depth_raw = texture(depth_texture, clamp(refract_uv, vec2(0.001), vec2(0.999))).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 refr_ndc = vec3(refract_uv * 2.0 - 1.0, refr_depth_raw * 2.0 - 1.0);
	#else
		vec3 refr_ndc = vec3(refract_uv * 2.0 - 1.0, refr_depth_raw);
	#endif
	vec4 refr_view = INV_PROJECTION_MATRIX * vec4(refr_ndc, 1.0);
	refr_view.xyz /= refr_view.w;
	float refr_water_depth = -refr_view.z - surface_depth;
	if (refr_water_depth < 0.0) {
		refract_uv = SCREEN_UV;
		refr_water_depth = water_depth;
	}
	vec3 screen_col = texture(screen_texture, clamp(refract_uv, vec2(0.001), vec2(0.999))).rgb;

	// Absorcion RGB Beer-Lambert (mas rojo absorbido primero, luego verde, luego azul)
	vec3 transmittance = exp(-refr_water_depth * absorption_coeff);
	vec3 water_tint = mix(deep_color, shallow_color, clamp(exp(-refr_water_depth * 0.14), 0.0, 1.0));
	vec3 refracted = mix(water_tint, screen_col * mix(vec3(1.0), shallow_color * 1.4, 0.25), transmittance);

	// Subsurface scattering en crestas delgadas iluminadas
	float sss = pow(clamp(v_crest_factor, 0.0, 1.0), 1.6) * 0.45 * v_shore_calm;
	refracted += sss_color * sss;

	// Fresnel fisico
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = mix(0.03, 1.0, pow(1.0 - ndotv, fresnel_power));

	// Espuma de orilla + espuma de crestas (whitecaps)
	float foam_pattern = fbm(v_world_pos.xz * 0.85 + vec2(t * 0.3, -t * 0.2));
	float shore_wave = sin(refr_water_depth * 7.0 - t * 2.4) * 0.5 + 0.5;
	float edge_foam = smoothstep(foam_depth_threshold, 0.02, refr_water_depth);
	float shore_foam = clamp(edge_foam * (0.45 + 0.55 * shore_wave * foam_pattern) + v_shore_foam * 0.35 * foam_pattern, 0.0, 1.0);
	float crest_foam = smoothstep(crest_foam_threshold, crest_foam_threshold + 0.45, v_crest_factor + foam_pattern * 0.35 - 0.15) * v_shore_calm;
	float total_foam = clamp(max(shore_foam, crest_foam), 0.0, 1.0);

	if (FRONT_FACING) {
		vec3 sky_reflect = mix(vec3(0.28, 0.52, 0.78), vec3(0.42, 0.48, 0.54), rain_amount * 0.7);
		vec3 surface_col = mix(refracted, sky_reflect, fresnel * 0.65);
		ALBEDO = mix(surface_col, foam_color, total_foam);
		ROUGHNESS = mix(0.04 + rain_amount * 0.05, 0.65, total_foam);
		METALLIC = mix(0.12, 0.0, total_foam);
		SPECULAR = mix(0.85, 0.2, total_foam);
	} else {
		// Vista desde debajo del agua mirando hacia la superficie (ventana de Snell)
		float snell = smoothstep(0.18, 0.65, ndotv);
		vec3 under_col = mix(deep_color * 1.4, screen_col * vec3(0.75, 0.95, 1.0), snell);
		ALBEDO = mix(under_col, foam_color * 0.7, total_foam * 0.5);
		ROUGHNESS = 0.08;
		METALLIC = 0.0;
		SPECULAR = 0.6;
	}
}
