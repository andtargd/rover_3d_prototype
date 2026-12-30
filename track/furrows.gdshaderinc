// Карта следов: 512x512 точек на 40x40 м вокруг машины. Мир лежит на ней плиткой, поэтому при езде она не сдвигается.
// r - глубина канавки, g - высота насыпанного края. Числа те же, что в furrows.gd.
uniform sampler2D furrows : filter_linear, repeat_enable, hint_default_black;
uniform vec3 furrow_window = vec3(0.0); // середина карты следов, x и z, и половина её стороны; 0 - следов нет
uniform vec4 near_box = vec4(0.0);      // где вместо рельефа мелкая сетка: x и z двух углов

const float SPAN = 40.0;
const float DEEP = 0.32;
const float CREST = 0.08;
const float OVERLAP = 0.2; // м: на столько сетка заходит на рельеф, иначе по шву просвечивало бы небо

bool in_near_box(vec2 at, float margin) {
	return all(greaterThan(at, near_box.xy + margin)) && all(lessThan(at, near_box.zw - margin));
}

// Насколько след поднимает (плюс) или опускает (минус) землю, м.
float furrow(vec2 at) {
	vec2 mark = textureLod(furrows, at / SPAN, 0.0).rg;
	return mark.g * CREST - mark.r * DEEP;
}

// К краю карты следы сходят на нет.
float furrow_fade(vec2 at) {
	vec2 away = abs(at - furrow_window.xy);
	return 1.0 - smoothstep(furrow_window.z - 3.0, furrow_window.z, max(away.x, away.y) + 0.001);
}

// Нормаль и цвет земли со следом. strength - насколько он здесь виден, 0..1.
void mark_ground(vec2 at, float strength, inout vec3 normal, inout vec3 color) {
	const float NEXT = 0.06;
	vec2 slope = vec2(furrow(at + vec2(NEXT, 0.0)) - furrow(at - vec2(NEXT, 0.0)), furrow(at + vec2(0.0, NEXT)) - furrow(at - vec2(0.0, NEXT))) / (2.0 * NEXT);
	normal = normalize(vec3(normal.xz / max(normal.y, 0.1) - slope * strength, 1.0).xzy);
	color *= 1.0 - clamp(-furrow(at) * 3.2, 0.0, 0.3) * strength; // продавленный песок темнее
}

float speckle(vec2 at) {
	vec2 cell = floor(at);
	vec2 part = at - cell;
	part *= part * (3.0 - 2.0 * part);
	vec4 corner = fract(sin(vec4(dot(cell, vec2(12.9, 78.2)), dot(cell + vec2(1.0, 0.0), vec2(12.9, 78.2)), dot(cell + vec2(0.0, 1.0), vec2(12.9, 78.2)), dot(cell + 1.0, vec2(12.9, 78.2)))) * 4375.5);
	return mix(mix(corner.x, corner.y, part.x), mix(corner.z, corner.w, part.x), part.y);
}

// Болото: сырая земля блестит, в лужах и в продавленной колее стоит вода. wet - насколько здесь мокро, 0..1.
void wet_ground(vec2 at, float wet, float strength, inout vec3 normal, inout vec3 color, inout float roughness, inout float specular) {
	float level = speckle(at * 0.21) * 0.65 + speckle(at * 0.83 + 7.0) * 0.35;
	float trough = clamp(-furrow(at) / DEEP, 0.0, 1.0) * strength;
	float pool = max(smoothstep(0.52, 0.57, level), smoothstep(0.28, 0.45, trough)) * smoothstep(0.5, 0.9, wet);
	color *= mix(1.0, 0.62 + 0.5 * speckle(at * 2.3), wet);
	color = mix(color, vec3(0.022, 0.026, 0.017), pool);
	normal = normalize(mix(normal, vec3(0.0, 1.0, 0.0), pool));
	roughness = mix(mix(1.0, 0.72, wet), 0.07, pool);
	specular = mix(mix(0.1, 0.2, wet), 0.6, pool);
}
