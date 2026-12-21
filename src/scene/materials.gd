extends RefCounted
class_name HWMats
## Original procedural PBR material library. Every texture is generated in code at startup.
## One spatial shader powers clipping, ghost layers, dither reveals and selection highlights
## through per-instance uniforms, so geometry can stay instanced and shared.

const Assets = preload("res://src/core/assets.gd")

# ---------------------------------------------------------------------------
# Material themes (render-time palette overlays)
# ---------------------------------------------------------------------------
# Project JSON keeps HWAssets material IDs. A theme overrides the look of selected base IDs
# (colour, procedural pattern, roughness, metallic) without changing the stored IDs, so
# validation and missing-asset checks keep working and any theme falls back cleanly for
# IDs it does not override. Missing or unknown themes resolve to woodland_timber.
const DEFAULT_THEME := "woodland_timber"
const THEMES := {
	"woodland_timber": {
		"label": "Woodland timber",
		"note": "Western red cedar, standing-seam metal roof, smoked oak floors (the original look).",
		"overrides": {},
	},
	"craftsman_warm": {
		"label": "Craftsman warm",
		"note": "Painted clapboard and shingle siding, stone veneer base, asphalt roof, warm oak floors.",
		"overrides": {
			"cedar": {"label": "Sage painted clapboard", "color": Color(0.55, 0.61, 0.5), "pattern": "clapboard", "roughness": 0.76, "metallic": 0.0},
			"cedar-dark": {"label": "Warm brown shingle siding", "color": Color(0.42, 0.32, 0.23), "pattern": "shingle", "roughness": 0.84, "metallic": 0.0},
			"standing-seam": {"label": "Architectural asphalt shingle roof", "color": Color(0.23, 0.23, 0.24), "pattern": "shingle", "roughness": 0.88, "metallic": 0.0},
			"charcoal-metal": {"label": "Dark bronze trim", "color": Color(0.16, 0.14, 0.12), "pattern": "metal_satin", "roughness": 0.5, "metallic": 0.35},
			"concrete": {"label": "Stone veneer", "color": Color(0.56, 0.52, 0.46), "pattern": "stone", "roughness": 0.88, "metallic": 0.0},
			"oak-floor": {"label": "Warm oak floor", "color": Color(0.63, 0.43, 0.25), "pattern": "oak_planks", "roughness": 0.52, "metallic": 0.0},
			"deck-wood": {"label": "Stained cedar deck", "color": Color(0.48, 0.36, 0.26), "pattern": "deck_boards", "roughness": 0.8, "metallic": 0.0},
			"plaster": {"label": "Warm cream plaster", "color": Color(0.87, 0.83, 0.74), "pattern": "plaster", "roughness": 0.9, "metallic": 0.0},
		},
	},
	"modern_farmhouse": {
		"label": "Modern farmhouse",
		"note": "White board-and-batten, matte black trim, dark standing-seam roof, wide-plank oak.",
		"overrides": {
			"cedar": {"label": "White board-and-batten siding", "color": Color(0.92, 0.91, 0.88), "pattern": "board_batten", "roughness": 0.8, "metallic": 0.0},
			"cedar-dark": {"label": "Matte black trim", "color": Color(0.07, 0.075, 0.08), "pattern": "metal_satin", "roughness": 0.62, "metallic": 0.1},
			"charcoal-metal": {"label": "Matte black steel", "color": Color(0.06, 0.065, 0.07), "pattern": "metal_satin", "roughness": 0.55, "metallic": 0.25},
			"smoked-metal": {"label": "Matte black fixtures", "color": Color(0.09, 0.095, 0.1), "pattern": "metal_satin", "roughness": 0.5, "metallic": 0.4},
			"standing-seam": {"label": "Dark standing-seam roof", "color": Color(0.1, 0.115, 0.13), "pattern": "metal_ribs", "roughness": 0.36, "metallic": 0.7},
			"oak-floor": {"label": "Wide-plank pale oak", "color": Color(0.72, 0.58, 0.42), "pattern": "oak_planks", "roughness": 0.52, "metallic": 0.0},
			"deck-wood": {"label": "Whitewashed deck boards", "color": Color(0.62, 0.54, 0.44), "pattern": "deck_boards", "roughness": 0.82, "metallic": 0.0},
			"plaster": {"label": "Soft white plaster", "color": Color(0.92, 0.9, 0.85), "pattern": "plaster", "roughness": 0.9, "metallic": 0.0},
			"concrete": {"label": "Light board-formed concrete", "color": Color(0.62, 0.61, 0.58), "pattern": "concrete", "roughness": 0.86, "metallic": 0.0},
		},
	},
	"mid_century": {
		"label": "Mid-century modern",
		"note": "Warm walnut paneling, smooth white plaster, terrazzo floors, dark bronze mullions.",
		"overrides": {
			"cedar": {"label": "Walnut rain-screen paneling", "color": Color(0.38, 0.26, 0.17), "pattern": "walnut_panel", "roughness": 0.6, "metallic": 0.0},
			"cedar-dark": {"label": "Oiled walnut trim", "color": Color(0.29, 0.19, 0.12), "pattern": "wood_fine", "roughness": 0.55, "metallic": 0.0},
			"plaster": {"label": "Smooth white plaster", "color": Color(0.93, 0.92, 0.88), "pattern": "plaster", "roughness": 0.9, "metallic": 0.0},
			"oak-floor": {"label": "Terrazzo floor", "color": Color(0.8, 0.78, 0.72), "pattern": "terrazzo", "roughness": 0.35, "metallic": 0.0},
			"bath-tile": {"label": "Terrazzo tile", "color": Color(0.76, 0.75, 0.7), "pattern": "terrazzo", "roughness": 0.32, "metallic": 0.0},
			"concrete": {"label": "Smooth concrete", "color": Color(0.6, 0.59, 0.56), "pattern": "concrete", "roughness": 0.7, "metallic": 0.0},
			"charcoal-metal": {"label": "Dark bronze mullion", "color": Color(0.2, 0.15, 0.09), "pattern": "metal_satin", "roughness": 0.42, "metallic": 0.6},
			"smoked-metal": {"label": "Dark bronze fixtures", "color": Color(0.18, 0.13, 0.08), "pattern": "metal_satin", "roughness": 0.4, "metallic": 0.65},
			"standing-seam": {"label": "Low tar-and-gravel roof", "color": Color(0.16, 0.16, 0.16), "pattern": "gravel", "roughness": 0.92, "metallic": 0.0},
			"deck-wood": {"label": "Warm teak deck", "color": Color(0.48, 0.35, 0.24), "pattern": "deck_boards", "roughness": 0.78, "metallic": 0.0},
		},
	},
	"desert_hacienda": {
		"label": "Desert hacienda",
		"note": "Warm sand stucco, terracotta clay tile roof, saltillo tile floors, dark hewn beams.",
		"overrides": {
			"cedar": {"label": "Warm sand stucco", "color": Color(0.83, 0.71, 0.55), "pattern": "stucco", "roughness": 0.92, "metallic": 0.0},
			"cedar-dark": {"label": "Rough-hewn dark timber", "color": Color(0.26, 0.18, 0.12), "pattern": "wood_fine", "roughness": 0.8, "metallic": 0.0},
			"standing-seam": {"label": "Terracotta clay tile roof", "color": Color(0.64, 0.32, 0.2), "pattern": "tile_roof", "roughness": 0.84, "metallic": 0.0},
			"charcoal-metal": {"label": "Dark iron trim", "color": Color(0.11, 0.095, 0.08), "pattern": "metal_satin", "roughness": 0.6, "metallic": 0.3},
			"oak-floor": {"label": "Saltillo tile floor", "color": Color(0.7, 0.45, 0.28), "pattern": "tile_floor", "roughness": 0.74, "metallic": 0.0},
			"bath-tile": {"label": "Terracotta tile", "color": Color(0.66, 0.41, 0.26), "pattern": "tile_floor", "roughness": 0.62, "metallic": 0.0},
			"plaster": {"label": "Warm white stucco", "color": Color(0.9, 0.85, 0.76), "pattern": "stucco", "roughness": 0.92, "metallic": 0.0},
			"deck-wood": {"label": "Weathered timber deck", "color": Color(0.4, 0.29, 0.2), "pattern": "deck_boards", "roughness": 0.84, "metallic": 0.0},
			"concrete": {"label": "Sand-toned concrete", "color": Color(0.66, 0.6, 0.5), "pattern": "concrete", "roughness": 0.88, "metallic": 0.0},
		},
	},
	"barndominium_industrial": {
		"label": "Barndominium industrial",
		"note": "Ribbed steel siding, sealed concrete slab, exposed steel and timber accents.",
		"overrides": {
			"cedar": {"label": "Ribbed light-gray steel siding", "color": Color(0.68, 0.7, 0.72), "pattern": "steel_rib", "roughness": 0.42, "metallic": 0.45},
			"cedar-dark": {"label": "Charcoal steel trim", "color": Color(0.16, 0.17, 0.18), "pattern": "metal_satin", "roughness": 0.45, "metallic": 0.5},
			"standing-seam": {"label": "Galvanized standing-seam roof", "color": Color(0.52, 0.55, 0.57), "pattern": "metal_ribs", "roughness": 0.35, "metallic": 0.75},
			"charcoal-metal": {"label": "Black steel", "color": Color(0.08, 0.085, 0.09), "pattern": "metal_satin", "roughness": 0.5, "metallic": 0.4},
			"smoked-metal": {"label": "Dark steel", "color": Color(0.2, 0.21, 0.22), "pattern": "metal_satin", "roughness": 0.4, "metallic": 0.65},
			"oak-floor": {"label": "Sealed concrete slab", "color": Color(0.58, 0.58, 0.56), "pattern": "concrete", "roughness": 0.3, "metallic": 0.0},
			"bath-tile": {"label": "Concrete tile", "color": Color(0.55, 0.56, 0.55), "pattern": "concrete", "roughness": 0.4, "metallic": 0.0},
			"plaster": {"label": "Painted drywall", "color": Color(0.88, 0.87, 0.83), "pattern": "plaster", "roughness": 0.88, "metallic": 0.0},
			"concrete": {"label": "Sealed concrete", "color": Color(0.62, 0.62, 0.6), "pattern": "concrete", "roughness": 0.32, "metallic": 0.0},
			"oak-furniture": {"label": "Exposed natural timber", "color": Color(0.66, 0.48, 0.3), "pattern": "wood_fine", "roughness": 0.62, "metallic": 0.0},
			"deck-wood": {"label": "Treated industrial deck", "color": Color(0.45, 0.4, 0.34), "pattern": "deck_boards", "roughness": 0.86, "metallic": 0.0},
		},
	},
	"urban_brick": {
		"label": "Urban brick",
		"note": "Red and charcoal brick facade, slate accents, matte drywall, engineered hardwood.",
		"overrides": {
			"cedar": {"label": "Red brick facade", "color": Color(0.58, 0.26, 0.19), "pattern": "brick", "roughness": 0.86, "metallic": 0.0},
			"cedar-dark": {"label": "Charcoal brick trim", "color": Color(0.24, 0.22, 0.21), "pattern": "brick", "roughness": 0.85, "metallic": 0.0},
			"standing-seam": {"label": "Slate roof", "color": Color(0.24, 0.27, 0.3), "pattern": "metal_ribs", "roughness": 0.5, "metallic": 0.15},
			"charcoal-metal": {"label": "Charcoal metal", "color": Color(0.09, 0.095, 0.1), "pattern": "metal_satin", "roughness": 0.5, "metallic": 0.35},
			"plaster": {"label": "Matte drywall", "color": Color(0.91, 0.9, 0.87), "pattern": "plaster", "roughness": 0.92, "metallic": 0.0},
			"oak-floor": {"label": "Engineered hardwood floor", "color": Color(0.6, 0.44, 0.28), "pattern": "oak_planks", "roughness": 0.5, "metallic": 0.0},
			"concrete": {"label": "Urban concrete", "color": Color(0.6, 0.59, 0.56), "pattern": "concrete", "roughness": 0.84, "metallic": 0.0},
			"deck-wood": {"label": "Ipe roof deck", "color": Color(0.42, 0.34, 0.27), "pattern": "deck_boards", "roughness": 0.82, "metallic": 0.0},
		},
	},
}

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
static var _theme: String = DEFAULT_THEME

static func _ensure_shader() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	if _glass_shader == null:
		_glass_shader = Shader.new()
		_glass_shader.code = GLASS_SHADER_CODE

# --- Theme API -----------------------------------------------------------------

static func _normal_theme(theme_id: String) -> String:
	return theme_id if THEMES.has(theme_id) else DEFAULT_THEME

static func set_theme(theme_id: String) -> void:
	## Selects the render-time material theme. Unknown or empty ids fall back to
	## woodland_timber. Existing meshes keep their materials; new geometry uses the new theme,
	## so call this before rebuilding the house on a project change.
	var next := _normal_theme(theme_id)
	if next == _theme:
		return
	_theme = next
	_mats.clear()

static func current_theme() -> String:
	return _theme

static func theme_ids() -> Array:
	return THEMES.keys()

static func has_theme(theme_id: String) -> bool:
	return THEMES.has(theme_id)

static func theme_label(theme_id: String) -> String:
	var t: Dictionary = THEMES.get(_normal_theme(theme_id), THEMES[DEFAULT_THEME])
	return str(t.get("label", DEFAULT_THEME))

static func material_def_for(id: String, theme_id: String = "") -> Dictionary:
	## Base asset definition with the theme overlay applied. Never returns null; unknown ids and
	## themes fall back to the missing placeholder / woodland_timber.
	var key := id if Assets.has_material(id) else "missing"
	var def: Dictionary = Assets.material_def(key).duplicate(true)
	var tid := _normal_theme(theme_id if theme_id != "" else _theme)
	if tid == DEFAULT_THEME:
		return def
	var overrides: Dictionary = (THEMES[tid] as Dictionary).get("overrides", {})
	if overrides.has(key):
		var ov: Dictionary = overrides[key]
		for k in ov:
			def[k] = ov[k]
	return def

static func get_material(id: String) -> Material:
	_ensure_shader()
	var key := id if Assets.has_material(id) else "missing"
	if _mats.has(key):
		return _mats[key]
	var def: Dictionary = material_def_for(key, _theme)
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
		"clapboard": return 0.9
		"shingle": return 0.75
		"board_batten": return 0.8
		"brick": return 0.9
		"terrazzo": return 0.6
		"tile_floor": return 0.8
		"tile_roof": return 0.8
		"steel_rib": return 0.55
		"stucco": return 0.5
		"walnut_panel": return 0.6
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
		"clapboard":
			var clap_rows := 8
			var clap_h := float(size) / float(clap_rows)
			for y in size:
				for x in size:
					var ri := int(float(y) / clap_h)
					var ly := fposmod(float(y), clap_h)
					var v := 0.86 + 0.05 * sin(float(ri) * 2.3)
					v += 0.03 * sin(float(x) * 0.05 + float(ri) * 1.7)
					v += (_fbm(float(x) * 0.04, float(y) * 0.02, 2) - 0.5) * 0.06
					if ly < 2.0:
						v *= 0.55
					elif ly < 5.0:
						v *= 0.78 + 0.05 * (ly - 2.0)
					elif ly > clap_h - 2.5:
						v *= 1.07
					v += rng.randf_range(-0.02, 0.02)
					img.set_pixel(x, y, Color(v, v, v))
		"shingle":
			var sh_row_h := 32.0
			var sh_tab_w := 32.0
			for y in size:
				for x in size:
					var ri := int(float(y) / sh_row_h)
					var ly := fposmod(float(y), sh_row_h)
					var off := float(ri % 2) * sh_tab_w * 0.5
					var sx := fposmod(float(x) + off, float(size))
					var ci := int(sx / sh_tab_w)
					var lx := fposmod(sx, sh_tab_w)
					var hsh := _hash2(ri * 17 + 3, ci * 31 + 7)
					var v := 0.78 + 0.16 * hsh
					v += (_fbm(float(x) * 0.08, float(y) * 0.05, 3) - 0.5) * 0.16
					if lx < 2.2 or ly < 2.4:
						v *= 0.5
					elif ly > sh_row_h - 3.0:
						v *= 1.08
					v += rng.randf_range(-0.025, 0.025)
					img.set_pixel(x, y, Color(v, v, v))
		"board_batten":
			var bb_boards := 4
			var bb_w := float(size) / float(bb_boards)
			for y in size:
				for x in size:
					var bi := int(float(x) / bb_w)
					var lx := fposmod(float(x), bb_w)
					var v := 0.88 + 0.03 * sin(float(bi) * 3.1) + (_fbm(float(x) * 0.03, float(y) * 0.015, 2) - 0.5) * 0.08
					v += 0.02 * sin(float(y) * 0.03 + float(bi))
					if lx < 3.0:
						v *= 0.55
					elif lx < 9.0:
						v = 1.02 + 0.03 * (1.0 - (lx - 3.0) / 6.0)
					elif lx < 11.0:
						v *= 0.74
					v += rng.randf_range(-0.015, 0.015)
					img.set_pixel(x, y, Color(v, v, v))
		"brick":
			var br_rows := 8
			var br_cols := 6
			var br_h := float(size) / float(br_rows)
			var br_w := float(size) / float(br_cols)
			for y in size:
				for x in size:
					var ri := int(float(y) / br_h)
					var ly := fposmod(float(y), br_h)
					var off := float(ri % 2) * br_w * 0.5
					var bx := fposmod(float(x) + off, float(size))
					var ci := int(bx / br_w)
					var lx := fposmod(bx, br_w)
					var hsh := _hash2(ri * 13 + 5, ci * 29 + 11)
					var v := 0.8 + 0.18 * hsh + rng.randf_range(-0.03, 0.03)
					if lx < 2.5 or ly < 2.5 or lx > br_w - 1.0 or ly > br_h - 1.0:
						v = 1.12
					img.set_pixel(x, y, Color(v, v, v))
		"terrazzo":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.02, float(y) * 0.02, 3)
					var v := 0.9 + (n - 0.5) * 0.08
					img.set_pixel(x, y, Color(v, v, v))
			for _i in 260:
				var cx := rng.randi_range(0, size - 1)
				var cy := rng.randi_range(0, size - 1)
				var rad := rng.randf_range(1.0, 3.4)
				var shade := rng.randf_range(0.55, 0.98)
				var span := int(ceilf(rad))
				for oy in range(-span, span + 1):
					for ox in range(-span, span + 1):
						if float(ox * ox) + float(oy * oy) <= rad * rad:
							var px := (cx + ox + size) % size
							var py := (cy + oy + size) % size
							img.set_pixel(px, py, Color(shade, shade, shade))
		"tile_floor":
			var tf_tiles := 5
			var tf_step := float(size) / float(tf_tiles)
			for y in size:
				for x in size:
					var tx := int(float(x) / tf_step)
					var ty := int(float(y) / tf_step)
					var lx := fposmod(float(x), tf_step)
					var ly := fposmod(float(y), tf_step)
					var hsh := _hash2(tx * 19 + 2, ty * 23 + 9)
					var v := 0.84 + 0.14 * hsh + 0.03 * sin(float(x) * 0.07 + float(y) * 0.05)
					v += rng.randf_range(-0.025, 0.025)
					if lx < 3.0 or ly < 3.0:
						v = 0.52
					elif lx < 5.0 or ly < 5.0:
						v *= 0.86
					img.set_pixel(x, y, Color(v, v, v))
		"tile_roof":
			var tr_cols := 6
			var tr_w := float(size) / float(tr_cols)
			var tr_course := 42.0
			for y in size:
				for x in size:
					var ci := int(float(x) / tr_w)
					var lx := fposmod(float(x), tr_w) / tr_w
					var ly := fposmod(float(y), tr_course)
					var curve := sin(lx * PI)
					var v := 0.72 + 0.3 * curve
					v += 0.04 * sin(float(ci) * 2.7)
					if ly < 3.0:
						v *= 0.6
					elif ly < 8.0:
						v *= 0.82 + 0.03 * (ly - 3.0)
					v += (_fbm(float(x) * 0.06, float(y) * 0.06, 2) - 0.5) * 0.08
					v += rng.randf_range(-0.02, 0.02)
					img.set_pixel(x, y, Color(v, v, v))
		"steel_rib":
			var sr_period := 32.0
			for y in size:
				for x in size:
					var lx := fposmod(float(x), sr_period) / sr_period
					var prof := 0.85
					if lx < 0.32:
						prof = 0.7 + 0.28 * (lx / 0.32)
					elif lx < 0.62:
						prof = 0.98
					else:
						prof = 0.98 - 0.28 * ((lx - 0.62) / 0.38)
					var v := prof + 0.02 * sin(float(y) * 0.09) + rng.randf_range(-0.015, 0.015)
					img.set_pixel(x, y, Color(v, v, v))
		"stucco":
			for y in size:
				for x in size:
					var n := _fbm(float(x) * 0.09, float(y) * 0.09, 3)
					var n2 := _fbm(float(x) * 0.22 + 11.0, float(y) * 0.22 + 7.0, 2)
					var v := 0.86 + (n - 0.5) * 0.14 + (n2 - 0.5) * 0.08 + rng.randf_range(-0.02, 0.02)
					img.set_pixel(x, y, Color(v, v, v))
		"walnut_panel":
			var wp_panels := 4
			var wp_w := float(size) / float(wp_panels)
			for y in size:
				for x in size:
					var pi := int(float(x) / wp_w)
					var lx := fposmod(float(x), wp_w)
					var grain := sin(float(x) * 0.35 + sin(float(y) * 0.025 + float(pi) * 1.9) * 2.4) * 0.5 + 0.5
					var v := 0.78 + 0.14 * grain + 0.04 * sin(float(pi) * 2.1)
					v += (_fbm(float(x) * 0.05, float(y) * 0.012, 3) - 0.5) * 0.16
					if lx < 2.5:
						v *= 0.5
					elif lx < 5.0:
						v *= 0.84
					v = clampf(v, 0.0, 1.15)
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
