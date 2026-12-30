shader_type spatial;
// Рельеф карты: цвет вершин и тёмный след колёс. Там, где лежит мелкая сетка, рельеф не рисуется.
render_mode diffuse_burley, specular_schlick_ggx;

#include "furrows.gdshaderinc"

varying vec3 world;
varying vec3 up;
varying float kind;

// Рисуется ли сейчас тень от солнца: у него проекция параллельная, у камеры игры нет.
bool for_shadow(mat4 projection) {
	return projection[3][3] > 0.5;
}

void vertex() {
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));
	}
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
	kind = COLOR.a;
	// Тень рельеф отбрасывает и из-под сетки, но с высоты дна: иначе канавка лежала бы в его тени.
	if (for_shadow(PROJECTION_MATRIX) && in_near_box(world.xz, 0.0)) {
		VERTEX.y -= DEEP;
	}
}

void fragment() {
	if (!for_shadow(PROJECTION_MATRIX) && in_near_box(world.xz, OVERLAP)) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	float strength = furrow_window.z > 0.0 ? furrow_fade(world.xz) : 0.0;
	float wet = wetness(kind);
	float sand = sandiness(kind);
	if (strength > 0.0 || wet > 0.0 || sand > 0.0) {
		vec3 normal = normalize(up);
		vec3 color = COLOR.rgb;
		if (strength > 0.0) {
			mark_ground(world.xz, strength, wet, normal, color);
		}
		sand_ground(world.xz, CAMERA_POSITION_WORLD - world, sand, strength, normal, color, ROUGHNESS, SPECULAR);
		if (wet > 0.0) {
			wet_ground(world.xz, wet, strength, normal, color, ROUGHNESS, SPECULAR);
		}
		NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
		ALBEDO = color;
	}
}
