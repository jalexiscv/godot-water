shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

global uniform float water_time;
global uniform float rain_amount;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform vec3 shallow_color : source_color = vec3(0.14, 0.44, 0.38);
uniform vec3 deep_color : source_color = vec3(0.03, 0.16, 0.15);
uniform vec3 absorption_coeff = vec3(0.55, 0.22, 0.18);
uniform float wave_amp : hint_range(0.0, 0.2) = 0.04;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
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

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = sin(world.x * 0.7 + water_time * 1.4) * cos(world.z * 0.65 - water_time * 1.1) * wave_amp;
	VERTEX.y += h;
	v_world_pos = world + vec3(0.0, h, 0.0);
}

void fragment() {
	vec2 p_xz = v_world_pos.xz;
	vec2 grad = vec2(0.0);
	vec2 dirs[5] = {
		vec2(0.92, 0.39),
		vec2(-0.55, 0.83),
		vec2(0.71, -0.70),
		vec2(-0.89, -0.45),
		vec2(0.18, 0.98)
	};
	float freqs[5] = { 1.1, 1.9, 3.1, 4.7, 6.8 };
	float spds[5]  = { 1.2, -1.7, 2.3, -2.9, 3.5 };
	float amps[5]  = { 0.035, 0.028, 0.022, 0.016, 0.011 };
	for (int i = 0; i < 5; i++) {
		float phase = dot(p_xz, dirs[i]) * freqs[i] + water_time * spds[i];
		grad += dirs[i] * (cos(phase) * amps[i]);
	}
	float n2 = noise(p_xz * 0.55 + vec2(water_time * 0.08, -water_time * 0.06));

	float rain_ring = 0.0;
	if (rain_amount > 0.01) {
		mat2 r1 = mat2(vec2(0.86, 0.50), vec2(-0.50, 0.86));
		vec2 rp = (r1 * p_xz) * 1.65;
		vec2 cell = floor(rp);
		vec2 fp = (rp - cell) - 0.5;
		float phase = fract(water_time * 1.8 + hash21(cell));
		float dist = length(fp);
		float env = smoothstep(0.40, 0.16, dist) * (1.0 - phase) * smoothstep(0.0, 0.15, phase);
		rain_ring = sin((dist - phase * 0.36) * 34.0) * env * rain_amount * 0.16;
	}

	vec3 wn = normalize(vec3(grad.x + rain_ring, 1.0, grad.y + rain_ring));
	if (!FRONT_FACING) {
		wn = -wn;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw * 2.0 - 1.0);
	#else
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	#endif
	vec4 scene_view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	scene_view.xyz /= scene_view.w;
	float water_depth = max(0.0, (-scene_view.z) - (-VERTEX.z));

	vec2 refr_uv = clamp(SCREEN_UV + NORMAL.xy * 0.02 * clamp(water_depth, 0.0, 1.0), vec2(0.001), vec2(0.999));
	vec3 bg = texture(screen_texture, refr_uv).rgb;

	vec3 trans = exp(-water_depth * absorption_coeff);
	vec3 tint = mix(deep_color, shallow_color, exp(-water_depth * 0.35));
	vec3 col = mix(tint, bg, trans);

	float edge_foam = smoothstep(0.32, 0.02, water_depth) * (0.4 + 0.6 * n2);
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = mix(0.04, 0.85, pow(1.0 - ndotv, 4.0));

	if (FRONT_FACING) {
		vec3 sky = mix(vec3(0.32, 0.56, 0.72), vec3(0.42, 0.46, 0.5), rain_amount * 0.7);
		ALBEDO = mix(mix(col, sky, fresnel * 0.55), vec3(0.86, 0.93, 0.90), edge_foam * 0.6);
		ROUGHNESS = mix(0.03 + rain_amount * 0.04, 0.5, edge_foam);
		SPECULAR = 0.85;
	} else {
		ALBEDO = mix(deep_color * 1.5, bg * vec3(0.8, 0.95, 0.88), smoothstep(0.15, 0.6, ndotv));
		ROUGHNESS = 0.08;
	}
}
