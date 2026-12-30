// Карта следов: 512x512 точек на 40x40 м вокруг машины. Мир лежит на ней плиткой, поэтому при езде она не сдвигается.
// r - глубина канавки, g - высота насыпанного края. Числа те же, что в furrows.gd.
uniform sampler2D furrows : filter_linear, repeat_enable, hint_default_black;
uniform sampler2D grains : filter_linear_mipmap, repeat_enable;              // rg - наклон песчинок; уменьшенные копии такие же резкие
uniform sampler2D ripples : filter_linear_mipmap_anisotropic, repeat_enable; // rg - наклон мелкой ряби, ba - крупных волн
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

// Нормаль и цвет земли со следом. strength - насколько он здесь виден, wet - насколько мокро, 0..1.
void mark_ground(vec2 at, float strength, float wet, inout vec3 normal, inout vec3 color) {
	const float NEXT = 0.06;
	vec2 slope = vec2(furrow(at + vec2(NEXT, 0.0)) - furrow(at - vec2(NEXT, 0.0)), furrow(at + vec2(0.0, NEXT)) - furrow(at - vec2(0.0, NEXT))) / (2.0 * NEXT);
	normal = normalize(vec3(normal.xz / max(normal.y, 0.1) - slope * strength, 1.0).xzy);
	color *= 1.0 - clamp(-furrow(at) * 3.2, 0.0, 0.3) * strength * mix(0.2, 1.0, wet); // темнеет мокрое, сухой песок почти нет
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

// Прозрачность в цвете земли - её вид: 1 - песок, 0,5 - твёрдая (Track.HARD), 0 - мокрая. Чуть больше 2, чтобы округление 0,5 не считалось ни тем, ни другим.
float wetness(float kind) {
	return clamp(1.0 - kind * 2.04, 0.0, 1.0);
}

float sandiness(float kind) {
	return clamp(kind * 2.04 - 1.04, 0.0, 1.0);
}

// Сухой песок: рябь, зерно, блёстки и слабый блик. Приёмы из Journey, разбор в docs/sand_journey.md.
// eye - от земли к камере, м; sand - насколько здесь песок, 0..1.
void sand_ground(vec2 at, vec3 eye, float sand, float strength, inout vec3 normal, inout vec3 color, inout float roughness, inout float specular) {
	const float FINE = 3.0;     // м, сторона плитки мелкой ряби
	const float WAVE = 11.0;    // м, крупной
	const float GRAIN = 1.6;    // м, песчинок
	const float COARSE = 1.8;   // точек экрана на песчинку
	const float CONTRAST = 1.9; // во сколько раз свет видит пологие волны круче, чем они есть; крутым склонам и колее это не нужно
	vec2 step_x = dFdx(at);
	vec2 step_y = dFdy(at);
	sand *= smoothstep(0.76, 0.85, normal.y); // круче 32 градусов уже скала
	if (sand <= 0.0) {
		return;
	}
	float away = length(eye);
	float facing = dot(normal, eye) / away;
	float crushed = strength > 0.0 ? clamp(abs(furrow(at)) * 14.0, 0.0, 1.0) * strength : 0.0; // колесо стирает рябь
	vec2 wave = textureGrad(ripples, at / WAVE, step_x / WAVE, step_y / WAVE).ba - 0.5;
	vec2 tilt = wave * 0.1;
	vec2 pattern = wave * 0.2;
	float steep = smoothstep(0.985, 0.9, normal.y);
	if (steep < 1.0 && away < 70.0) {
		vec2 fine = textureGrad(ripples, at / FINE, step_x / FINE, step_y / FINE).rg - 0.5;
		pattern = mix(fine * 0.42 * smoothstep(70.0, 40.0, away), pattern, steep);
	}
	tilt += pattern * (1.0 - crushed);
	// Песчинка чуть крупнее точки экрана: мельче она мигала бы от каждого движения камеры.
	vec2 grain = textureGrad(grains, at / GRAIN, step_x * COARSE / GRAIN, step_y * COARSE / GRAIN).rg - 0.5;
	tilt += grain * (0.36 + 0.24 * crushed) * smoothstep(60.0, 8.0, away);
	// Блёстки зависят от взгляда, а не от солнца: иначе они рябят на ходу. На скользящих углах песчинки сливаются в комки, там их нет.
	vec3 facet = normalize(vec3(grain.x * 6.0, 1.0, grain.y * 6.0));
	float glint = smoothstep(0.985, 0.998, dot(facet, eye) / away) * smoothstep(0.12, 0.3, facing) * smoothstep(26.0, 10.0, away);
	float contrast = mix(1.0, CONTRAST, sand * (1.0 - 0.8 * crushed) * smoothstep(0.86, 0.985, normal.y));
	normal = normalize(vec3((normal.xz / max(normal.y, 0.1) - tilt * sand) * contrast, 1.0).xzy);
	color *= 1.0 + glint * 1.5 * sand;
	roughness = mix(roughness, 0.55, sand);
	specular = mix(specular, 0.3, sand);
}
