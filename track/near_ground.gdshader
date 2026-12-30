shader_type spatial;
// Мелкая сетка вокруг машины: повторяет рельеф и опускается по карте следов.
render_mode diffuse_burley, specular_schlick_ggx;

#include "furrows.gdshaderinc"

uniform sampler2D heights : filter_nearest, hint_default_black;
uniform sampler2D tints : filter_nearest, hint_default_white;

varying vec3 world;
varying vec3 up;
varying vec3 tint;
varying float kind;

float height(ivec2 cell) {
	return texelFetch(heights, clamp(cell, ivec2(0), textureSize(heights, 0) - 1), 0).r;
}

vec3 slope(ivec2 cell) {
	return normalize(vec3(height(cell - ivec2(1, 0)) - height(cell + ivec2(1, 0)), 2.0, height(cell - ivec2(0, 1)) - height(cell + ivec2(0, 1))));
}

void vertex() {
	vec2 at = VERTEX.xz + (near_box.xy + near_box.zw) / 2.0;
	// Те же треугольники, что в track.gd: у клетки две половины, и сетка лежит точно на них.
	ivec2 last = textureSize(heights, 0) - 1;
	vec2 place = clamp(at + vec2(last) / 2.0, vec2(0.0), vec2(last) - 0.001);
	ivec2 cell = ivec2(place);
	vec2 part = place - vec2(cell);
	bool far_half = part.x + part.y > 1.0;
	ivec2 a = far_half ? cell + 1 : cell;
	ivec2 b = cell + ivec2(1, 0);
	ivec2 c = cell + ivec2(0, 1);
	vec3 share = far_half ? vec3(part.x + part.y - 1.0, 1.0 - part.y, 1.0 - part.x) : vec3(1.0 - part.x - part.y, part.x, part.y);

	vec2 inside = min(at - near_box.xy, near_box.zw - at);
	float edge = smoothstep(OVERLAP, OVERLAP + 0.6, min(inside.x, inside.y));
	float ground = dot(share, vec3(height(a), height(b), height(c)));
	VERTEX = vec3(at.x, ground + furrow(at) * edge, at.y);
	world = VERTEX;
	up = slope(a) * share.x + slope(b) * share.y + slope(c) * share.z;
	vec4 paint = texelFetch(tints, a, 0) * share.x + texelFetch(tints, b, 0) * share.y + texelFetch(tints, c, 0) * share.z;
	tint = paint.rgb;
	kind = paint.a;
	if (!OUTPUT_IS_SRGB) {
		tint = mix(pow((tint + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), tint * (1.0 / 12.92), lessThan(tint, vec3(0.04045)));
	}
}

void fragment() {
	vec3 normal = normalize(up);
	vec3 color = tint;
	float strength = furrow_fade(world.xz);
	float wet = wetness(kind);
	mark_ground(world.xz, strength, wet, normal, color);
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	sand_ground(world.xz, CAMERA_POSITION_WORLD - world, sandiness(kind), strength, normal, color, ROUGHNESS, SPECULAR);
	if (wet > 0.0) {
		wet_ground(world.xz, wet, strength, normal, color, ROUGHNESS, SPECULAR);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ALBEDO = color;
}
