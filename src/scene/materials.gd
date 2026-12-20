extends RefCounted
class_name HWMats
## Original procedural PBR material library. Every texture is generated in code at startup.
## One spatial shader powers clipping, ghost layers, dither reveals and selection highlights
## through per-instance uniforms, so geometry can stay instanced and shared.

const Assets = preload("res://src/core/assets.gd")

const SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float rough = 0.7;
uniform float metal = 0.0;
uniform float uv_scale = 1.0;
uniform float tex_boost = 1.35;
uniform float emission_energy = 0.0;
uniform vec3 emission_color : source_color = vec3(1.0, 0.74, 0.44);
uniform float wind = 0.0;
uniform float spec = 0.5;

global uniform float hw_section_enabled;
global uniform float hw_section_pos;
global uniform vec3 hw_section_normal;
global uniform float hw_wind;

instance uniform float hw_role = 0.0;
instance uniform float hw_ghost = 0.0;
instance uniform float hw_alpha = 1.0;
instance uniform float hw_selected = 0.0;

varying vec3 wp;
varying vec3 wn;

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	if (wind > 0.0 && hw_wind > 0.0) {
		float h = clamp(VERTEX.y + 0.8, 0.0, 3.0);
		float s = sin(TIME * 0.65 + VERTEX.x * 0.31 + VERTEX.z * 0.27) + 0.45 * sin(TIME * 1.13 + VERTEX.z * 0.7);
		VERTEX.x += s * 0.022 * h * wind * hw_wind;
		VERTEX.z += cos(TIME * 0.54 + VERTEX.x * 0.23) * 0.012 * h * wind * hw_wind;
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	float clip_d = dot(wp, normalize(hw_section_normal)) - hw_section_pos;
	bool clipped_out = false;
	if (hw_section_enabled > 0.5) {
		if (hw_role > 0.5 && hw_role < 1.5 && clip_d < 0.0) clipped_out = true;
		if (hw_role > 1.5 && hw_role < 2.5 && clip_d > 0.0) clipped_out = true;
	}
	if (clipped_out) discard;

	vec3 an = abs(wn);
	vec2 tuv = an.y > 0.62 ? wp.xz : (an.x > an.z ? wp.zy : wp.xy);
	vec3 tex = texture(albedo_tex, tuv * uv_scale).rgb;
	vec3 base = clamp(tint.rgb * tex * tex_boost, 0.0, 1.9);

	// Dither reveal for tour-stage dissolves and ghost layers. This shader never writes
	// ALPHA, so Godot keeps every opaque material in the opaque depth-tested pass.
	float dither = hash12(floor(FRAGCOORD.xy));
	if (hw_ghost > 0.5) {
		if (dither > 0.46) discard;
		float lum = dot(base, vec3(0.299, 0.587, 0.114));
		base = mix(vec3(lum), vec3(0.56, 0.66, 0.72), 0.58);
		ALBEDO = base;
		ROUGHNESS = 0.86;
		METALLIC = 0.0;
		SPECULAR = 0.2;
		EMISSION = vec3(0.055, 0.075, 0.09);
	} else {
		if (hw_alpha < 0.999 && dither > hw_alpha) discard;
		ALBEDO = base;
		ROUGHNESS = rough;
		METALLIC = metal;
		SPECULAR = spec;
		vec3 em = emission_color * emission_energy;
		if (emission_energy > 0.0) em *= 0.8 + 0.2 * tex.r;
		if (hw_section_enabled > 0.5 && hw_role > 0.5) {
			// Clean cut face: a warm bright band right at the section plane.
			float edge = 1.0 - smoothstep(0.0, 0.052, abs(clip_d));
			em += vec3(1.0, 0.69, 0.36) * edge * 1.85;
			ALBEDO = mix(ALBEDO, vec3(0.98, 0.9, 0.78), edge * 0.55);
		}
		if (hw_selected > 0.5) {
			float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
			em += vec3(1.0, 0.62, 0.24) * (0.32 + fres * 1.35);
		}
		EMISSION = em;
	}
}
"""

## Glazing is the only transparent material, and it lives in its own shader so the opaque
## material above is never classified as transparent by the renderer.
const GLASS_SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 tint : source_color = vec4(0.07, 0.12, 0.13, 1.0);
uniform float glass_alpha = 0.26;
uniform float rough = 0.05;
uniform float spec = 0.9;

global uniform float hw_section_enabled;
global uniform float hw_section_pos;
global uniform vec3 hw_section_normal;

instance uniform float hw_role = 0.0;
instance uniform float hw_ghost = 0.0;
instance uniform float hw_alpha = 1.0;
instance uniform float hw_selected = 0.0;

varying vec3 wp;
varying vec3 wn;

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	float clip_d = dot(wp, normalize(hw_section_normal)) - hw_section_pos;
	bool clipped_out = false;
	if (hw_section_enabled > 0.5) {
		if (hw_role > 0.5 && hw_role < 1.5 && clip_d < 0.0) clipped_out = true;
		if (hw_role > 1.5 && hw_role < 2.5 && clip_d > 0.0) clipped_out = true;
	}
	if (clipped_out) discard;
	float dither = hash12(floor(FRAGCOORD.xy));
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	if (hw_ghost > 0.5) {
		if (dither > 0.46) discard;
		ALBEDO = vec3(0.45, 0.56, 0.62);
		ROUGHNESS = 0.7;
		ALPHA = 0.6;
	} else {
		if (hw_alpha < 0.999 && dither > hw_alpha) discard;
		vec3 base = tint.rgb * 0.65 + vec3(0.24, 0.34, 0.33) * fres;
		vec3 em = vec3(0.0);
		if (hw_selected > 0.5) {
			em += vec3(1.0, 0.62, 0.24) * (0.35 + fres * 1.2);
		}
		ALBEDO = base;
		ROUGHNESS = rough;
		METALLIC = 0.0;
		SPECULAR = spec;
		EMISSION = em;
		ALPHA = clamp(glass_alpha + fres * 0.42, 0.06, 0.92);
	}
}
"""

static var _shader: Shader = null
static var _glass_shader: Shader = null
static var _mats: Dictionary = {}
static var _textures: Dictionary = {}

static func _ensure_shader() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	if _glass_shader == null:
		_glass_shader = Shader.new()
		_glass_shader.code = GLASS_SHADER_CODE

static func get_material(id: String) -> Material:
	_ensure_shader()
	var key := id if Assets.has_material(id) else "missing"
	if _mats.has(key):
		return _mats[key]
	var def: Dictionary = Assets.material_def(key)
	var mat := ShaderMaterial.new()
	var pattern := str(def.get("pattern", "plain"))
	var col: Color = def.get("color", Color(0.7, 0.7, 0.7))
	if pattern == "glass" or key == "glass":
		mat.shader = _glass_shader
		mat.set_shader_parameter("tint", col)
		mat.set_shader_parameter("glass_alpha", 0.28)
		mat.set_shader_parameter("rough", 0.05)
		mat.set_shader_parameter("spec", 0.9)
		_mats[key] = mat
		return mat
	mat.shader = _shader
	mat.set_shader_parameter("albedo_tex", _pattern_texture(pattern))
	mat.set_shader_parameter("tint", col)
	mat.set_shader_parameter("rough", float(def.get("roughness", 0.7)))
	mat.set_shader_parameter("metal", float(def.get("metallic", 0.0)))
	mat.set_shader_parameter("uv_scale", _uv_scale_for(key, pattern))
	mat.set_shader_parameter("tex_boost", 1.0 if pattern == "plain" or pattern == "emissive" else 1.42)
	mat.set_shader_parameter("spec", 0.5)
	if key == "emissive-warm":
		mat.set_shader_parameter("emission_energy", 2.6)
		mat.set_shader_parameter("emission_color", Color(1.0, 0.7, 0.36))
	if pattern == "foliage":
		mat.set_shader_parameter("wind", 1.0)
		mat.set_shader_parameter("spec", 0.25)
	if key == "missing":
		mat.set_shader_parameter("tex_boost", 1.0)
		mat.set_shader_parameter("rough", 0.8)
	_mats[key] = mat
	return mat

static func get_missing_material() -> Material:
	_ensure_shader()
	if _mats.has("missing"):
		return _mats["missing"]
	return get_material("__missing__")

static func known_ids() -> Array:
	return Assets.MATERIALS.keys()

static func _uv_scale_for(key: String, pattern: String) -> float:
	match pattern:
		"cedar_board": return 0.95
		"deck_boards": return 0.85
		"oak_planks": return 0.9
		"wood_fine": return 0.55
		"metal_ribs": return 0.5
		"zellige": return 0.9
		"fabric_weave": return 1.3
		"plaster": return 0.55
		"concrete": return 0.45
		"osb": return 0.55
		"bark": return 0.55
		"foliage": return 0.5
		"forest_floor": return 0.34
		"gravel": return 0.9
		"rock": return 0.7
		"stone": return 0.55
		"metal_satin": return 1.0
	return 1.0

# ---------------------------------------------------------------------------
# Procedural texture generation (original, deterministic, cached)
# ---------------------------------------------------------------------------

static func _pattern_texture(pattern: String) -> ImageTexture:
	if _textures.has(pattern):
		return _textures[pattern]
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pattern) & 0x7fffffff
	match pattern:
		"cedar_board":
			_gen_boards(img, size, 5, true, 0.72, 0.24, 17)
		"deck_boards":
			_gen_boards(img, size, 6, false, 0.78, 0.16, 31)
		"oak_planks":
			_gen_boards(img, size, 6, false, 0.86, 0.12, 11)
		"wood_fine":
			_gen_wood_fine(img, size, 0.88, 0.12)
		"metal_ribs":
			for y in size:
				for x in size:
					var rib := absf(fposmod(float(x), 64.0) - 32.0)
					var v := 0.95
					if rib > 29.0:
						v = 0.55 + 0.15 * (1.0 - (rib - 29.0) / 3.0)
					elif rib > 25.0:
						v = 1.05
					v += 0.025 * sin(float(y) * 0.11)
					img.set_pixel(x, y, Color(v, v, v))
		"metal_satin":
			for y in size:
				for x in size:
					var v := 0.92 + 0.06 * sin(float(y) * 0.9 + sin(float(x) * 0.07) * 2.0) * rng.randf_range(0.5, 1.0)
					v += rng.randf_range(-0.02, 0.02)
					img.set_pixel(x, y, Color(v, v, v))
		"concrete":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.035, float(y) * 0.035, 4)
					var v := 0.8 + n * 0.28
					if y % 64 < 2:
						v *= 0.86
					v += rng.randf_range(-0.025, 0.025)
					img.set_pixel(x, y, Color(v, v, v))
		"plaster":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.022 + sin(float(y) * 0.03), float(y) * 0.03, 3)
					var v := 0.9 + (n - 0.5) * 0.18 + rng.randf_range(-0.012, 0.012)
					img.set_pixel(x, y, Color(v, v, v))
		"zellige":
			var cols := 4
			var step := size / cols
			for y in size:
				for x in size:
					var tx := x / step
					var ty := y / step
					var lx := x % step
					var ly := y % step
					var grout := lx < 3 or ly < 3
					var v := 0.86 + 0.1 * sin(float(tx * 7 + ty * 11)) + 0.07 * (1.0 - float(ly) / float(step))
					if grout:
						v = 0.5
					v += rng.randf_range(-0.025, 0.025)
					img.set_pixel(x, y, Color(v, v, v))
		"fabric_weave":
			for y in size:
				for x in size:
					var wx := 0.5 + 0.5 * sin(float(x) * 2.1)
					var wy := 0.5 + 0.5 * sin(float(y) * 2.1)
					var weave := 0.88 + 0.1 * (wx * wy) + 0.04 * sin(float(x + y) * 0.9)
					var v := weave + rng.randf_range(-0.04, 0.04)
					img.set_pixel(x, y, Color(v, v, v))
		"osb":
			for y in size:
				for x in size:
					var chip_x := (x / 22) * 22
					var chip_y := (y / 11) * 11
					var v := 0.86 + 0.12 * sin(float(chip_x * 3 + chip_y * 7))
					if x % 22 < 1 or y % 11 < 1:
						v *= 0.82
					v += rng.randf_range(-0.03, 0.03)
					img.set_pixel(x, y, Color(v, v, v))
		"glass":
			for y in size:
				for x in size:
					var v := 0.9 + 0.06 * sin(float(x + y) * 0.04)
					img.set_pixel(x, y, Color(v, v, v))
		"gravel":
			for y in size:
				for x in size:
					var v := 0.74 + rng.randf_range(-0.28, 0.28) + 0.08 * sin(float(x) * 0.19 + float(y) * 0.23)
					if rng.randf() < 0.06:
						v += 0.22
					img.set_pixel(x, y, Color(v, v, v))
		"forest_floor":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.035, float(y) * 0.035, 4)
					var v := 0.74 + (n - 0.5) * 0.34 + rng.randf_range(-0.05, 0.05)
					img.set_pixel(x, y, Color(v, v * 1.02, v * 0.94))
		"bark":
			for y in size:
				for x in size:
					var ridge := sin(float(x) * 0.45 + sin(float(y) * 0.07) * 2.5) * 0.5 + 0.5
					var v := 0.65 + 0.3 * ridge + 0.14 * (_fbm(float(x) * 0.09, float(y) * 0.025, 3) - 0.5) + rng.randf_range(-0.04, 0.04)
					img.set_pixel(x, y, Color(v, v, v))
		"foliage":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.07, float(y) * 0.07, 4)
					var leaf := sin(float(x) * 0.6 + sin(float(y) * 0.21) * 3.0) * 0.5 + 0.5
					var v := 0.68 + 0.3 * n + 0.14 * leaf + rng.randf_range(-0.06, 0.06)
					img.set_pixel(x, y, Color(v, v, v))
		"rock":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.045, float(y) * 0.045, 4)
					var v := 0.74 + (n - 0.5) * 0.5 + rng.randf_range(-0.05, 0.05)
					img.set_pixel(x, y, Color(v, v, v))
		"stone":
			for y in size:
				for x in size:
					var vein := sin(float(x) * 0.045 + sin(float(y) * 0.04) * 2.0) * 0.5 + 0.5
					var v := 0.88 + 0.08 * vein + 0.08 * (_fbm(float(x) * 0.03, float(y) * 0.03, 3) - 0.5) + rng.randf_range(-0.02, 0.02)
					img.set_pixel(x, y, Color(v, v, v))
		"missing":
			for y in size:
				for x in size:
					var stripe := int((x + y) / 24) % 2
					var v := 0.95 if stripe == 0 else 0.62
					img.set_pixel(x, y, Color(v, v, v))
		_:
			img.fill(Color(1, 1, 1))
	var tex := ImageTexture.create_from_image(img)
	_textures[pattern] = tex
	return tex

static func _fbm(x: float, y: float, octaves: int) -> float:
	var value := 0.0
	var amp := 0.5
	var freq := 1.0
	for _i in octaves:
		var xi := int(floor(x * freq))
		var yi := int(floor(y * freq))
		var fx := x * freq - float(xi)
		var fy := y * freq - float(yi)
		fx = fx * fx * (3.0 - 2.0 * fx)
		fy = fy * fy * (3.0 - 2.0 * fy)
		var n00 := _hash2(xi, yi)
		var n10 := _hash2(xi + 1, yi)
		var n01 := _hash2(xi, yi + 1)
		var n11 := _hash2(xi + 1, yi + 1)
		var nx0 := lerpf(n00, n10, fx)
		var nx1 := lerpf(n01, n11, fx)
		value += lerpf(nx0, nx1, fy) * amp
		amp *= 0.5
		freq *= 2.0
	return value

static func _hash2(x: int, y: int) -> float:
	var h := (x * 374761393 + y * 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h & 0xffff) / 65535.0

static func _gen_boards(img: Image, size: int, boards: int, vertical: bool, base: float, variation: float, seed_value: int) -> void:
	var step := float(size) / float(boards)
	var shades: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in boards:
		shades.append(base + rng.randf_range(-variation, variation) * 0.55)
	for y in size:
		for x in size:
			var across := float(x) if vertical else float(y)
			var along := float(y) if vertical else float(x)
			var bi := int(across / step) % boards
			var la := fposmod(across, step)
			var v: float = float(shades[bi])
			# Soft grain streaks along the board.
			var grain := sin(across * 0.42 + sin(along * 0.031 + float(bi) * 2.1) * 2.2) * 0.032
			grain += sin(across * 0.15 + along * 0.018 + float(bi)) * 0.06
			grain += (_fbm(across * 0.11, along * 0.012, 3) - 0.5) * 0.1
			v += grain
			# Board gap, kept darker than the face.
			if la < 2.2 or la > step - 1.4:
				v *= 0.35
			elif la < 4.0 or la > step - 3.0:
				v *= 0.82
			# Subtle butt joints on horizontal floor/deck boards.
			if not vertical and (int(along + float(bi) * 61.0) % 256) < 2:
				v *= 0.5
			v = clampf(v, 0.0, 1.2)
			img.set_pixel(x, y, Color(v, v, v))

static func _gen_wood_fine(img: Image, size: int, base: float, variation: float) -> void:
	for y in size:
		for x in size:
			var grain := sin(float(x) * 0.09 + sin(float(y) * 0.045) * 2.0) * 0.5 + 0.5
			var v := base + (grain - 0.5) * variation * 1.3 + (_fbm(float(x) * 0.04, float(y) * 0.015, 3) - 0.5) * 0.2
			v = clampf(v, 0.0, 1.1)
			img.set_pixel(x, y, Color(v, v, v))
