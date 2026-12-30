// Земля вокруг машины: цвета, песок, трещины, болото и следы колёс.
// Карт следов две: ближняя, 512x512 точек на 40x40 м, и дальняя, грубая. Мир лежит на них плиткой, поэтому при езде они не сдвигаются.
// r - глубина канавки, g - высота насыпанного края. Числа те же, что в furrows.gd.
uniform sampler2D furrows : filter_linear, repeat_enable, hint_default_black;
uniform sampler2D grains : filter_linear_mipmap, repeat_enable;              // rg - наклон песчинок; уменьшенные копии такие же резкие
uniform sampler2D ripples : filter_linear_mipmap_anisotropic, repeat_enable; // rg - наклон мелкой ряби, ba - крупных волн
uniform sampler2D far_furrows : filter_linear, repeat_enable, hint_default_black;
uniform sampler2D land : filter_linear_mipmap, repeat_disable, hint_default_black; // клетка 1 м: r - глубина, 0 дорога .. 1 глубокий песок, g - 1, если цвет из LAND, а не свой, b - кочки
uniform sampler2D patches : filter_linear_mipmap, repeat_enable;             // пятна: r - крупные, g - мелкие
uniform sampler2D cracks : filter_linear_mipmap_anisotropic, repeat_enable;  // rg - наклон, b - трещина, a - оттенок корки
uniform vec3 packed_tint : source_color;   // цвета из data/surfaces, от светлого к тёмному
uniform vec3 roadside_tint : source_color;
uniform vec3 shallow_tint : source_color;
uniform vec3 deep_tint : source_color;
uniform float land_half = 0.0;             // полуразмер карты, м
uniform float blend_soft = 0.5;             // переход между землями: 0,5 - ровный градиент, 0,05 - резкий край
uniform float blend_wide = 1.4;            // и ширина: 0 - около 1 м, 1 - 2 м, 2 - 4 м
uniform float crack_dark = 0.28;            // насколько тёмные и глубокие трещины на дороге, 0..1
uniform vec3 furrow_window = vec3(0.0); // середина ближней карты следов, x и z, и половина её стороны; 0 - следов нет
uniform vec3 far_window = vec3(0.0);    // то же у дальней
uniform vec4 near_box = vec4(0.0);      // где вместо рельефа мелкая сетка: x и z двух углов

const float SPAN = 40.0;
const float DEEP = 0.5;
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

// Насколько здесь видна дальняя карта: к краю следы сходят на нет, там их уже выгружают.
float far_fade(vec2 at) {
	vec2 away = abs(at - far_window.xy);
	return far_window.z > 0.0 ? 1.0 - smoothstep(far_window.z * 0.85, far_window.z * 0.97, max(away.x, away.y)) : 0.0;
}

float far_furrow(vec2 at) {
	vec2 mark = textureLod(far_furrows, at / (far_window.z * 2.0), 0.0).rg;
	return mark.g * CREST - mark.r * DEEP;
}

// Нормаль и цвет земли со следом. strength и far - насколько видны ближняя и дальняя карты, wet - насколько мокро, 0..1.
// Возвращает, насколько след поднимает или опускает землю, м. Вдали проб втрое меньше.
float mark_ground(vec2 at, float strength, float far, float wet, inout vec3 normal, inout vec3 color) {
	const float NEXT = 0.09; // чуть больше точки карты: иначе откос рябит пятнами
	float rut = 0.0;
	vec2 slope = vec2(0.0);
	if (strength > 0.0) {
		rut = furrow(at) * strength;
		slope = vec2(furrow(at + vec2(NEXT, 0.0)) - furrow(at - vec2(NEXT, 0.0)), furrow(at + vec2(0.0, NEXT)) - furrow(at - vec2(0.0, NEXT))) / (2.0 * NEXT) * strength;
	}
	far *= 1.0 - strength;
	if (far > 0.0) {
		float step_far = max(far_window.z / 1024.0, 0.12);
		float here = far_furrow(at);
		rut += here * far;
		slope += vec2(far_furrow(at + vec2(step_far, 0.0)) - here, far_furrow(at + vec2(0.0, step_far)) - here) / step_far * far;
	}
	normal = normalize(vec3(normal.xz / max(normal.y, 0.1) - slope, 1.0).xzy);
	color *= 1.0 - clamp(-rut * 3.2, 0.0, 0.3) * mix(0.35, 1.0, wet); // темнеет мокрое, сухой песок слабее
	return rut;
}

float speckle(vec2 at) {
	vec2 cell = floor(at);
	vec2 part = at - cell;
	part *= part * (3.0 - 2.0 * part);
	vec4 corner = fract(sin(vec4(dot(cell, vec2(12.9, 78.2)), dot(cell + vec2(1.0, 0.0), vec2(12.9, 78.2)), dot(cell + vec2(0.0, 1.0), vec2(12.9, 78.2)), dot(cell + 1.0, vec2(12.9, 78.2)))) * 4375.5);
	return mix(mix(corner.x, corner.y, part.x), mix(corner.z, corner.w, part.x), part.y);
}

// Болото: сырая земля блестит, в лужах и в продавленной колее стоит вода. wet - насколько здесь мокро, 0..1.
void wet_ground(vec2 at, float wet, float rut, inout vec3 normal, inout vec3 color, inout float roughness, inout float specular) {
	float level = speckle(at * 0.21) * 0.65 + speckle(at * 0.83 + 7.0) * 0.35;
	float trough = clamp(-rut / 0.32, 0.0, 1.0);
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
// eye - от земли к камере, м; sand - насколько здесь песок, 0..1; rut - насколько его сдвинуло колесо, м.
void sand_ground(vec2 at, vec3 eye, float sand, float rut, inout vec3 normal, inout vec3 color, inout float roughness, inout float specular) {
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
	float crushed = clamp(abs(rut) * 14.0, 0.0, 1.0); // колесо стирает рябь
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
	specular = mix(specular, 0.16, sand); // сильнее - и тёмный песок против солнца кажется белым
}

vec3 land_tint(float depth) {
	vec3 tint = mix(packed_tint, roadside_tint, smoothstep(0.5 - blend_soft, 0.5 + blend_soft, depth));
	tint = mix(tint, shallow_tint, smoothstep(1.5 - blend_soft, 1.5 + blend_soft, depth));
	return mix(tint, deep_tint, smoothstep(2.5 - blend_soft, 2.5 + blend_soft, depth));
}

// Потрескавшаяся корка укатанной дороги; местами её занесло песком.
void crack_ground(vec2 at, float amount, float drift, inout vec3 normal, inout vec3 color) {
	const float TILE = 5.0;
	amount *= 1.0 - smoothstep(0.56, 0.74, drift);
	if (amount <= 0.0) {
		return;
	}
	vec4 crust = texture(cracks, at / TILE);
	color *= mix(1.0, (0.93 + 0.12 * crust.a) * (1.0 - crack_dark * crust.b), amount);
	normal = normalize(vec3(normal.xz / max(normal.y, 0.1) - (crust.rg - 0.5) * 2.6 * crack_dark * amount, 1.0).xzy);
}

// Вся земля разом. own - свой цвет клетки (соль, осыпь, болото), kind - её вид; strength и far - видимость карт следов.
void paint_ground(vec2 at, vec3 eye, vec3 up, vec3 own, float kind, float strength, float far, out vec3 normal, out vec3 color, out float roughness, out float specular) {
	normal = up;
	color = own;
	roughness = 1.0;
	specular = 0.1;
	float sand = sandiness(kind);
	float wet = wetness(kind);
	float crust = 0.0;
	float drift = 0.0;
	if (land_half > 0.0) {
		float big = texture(patches, at / 31.0).r;
		drift = big * 0.6 + texture(patches, at.yx / 11.0).g * 0.4;
		vec3 here = textureLod(land, (at + land_half + 0.5) / vec2(textureSize(land, 0)), blend_wide).rgb;
		float depth = here.r * 3.0;
		float share = smoothstep(0.5 - blend_soft, 0.5 + blend_soft, here.g);
		vec3 tint = land_tint(depth) * (1.0 - 0.09 * big) * (1.0 - 0.18 * here.b);
		tint = mix(tint, deep_tint * 0.72, smoothstep(0.87, 0.76, up.y)); // круче 30 градусов песок не держится, видна порода
		color = mix(own, tint, share);
		sand = mix(sand, smoothstep(0.3, 0.8, depth), share);
		wet *= 1.0 - share;
		crust = share * (1.0 - smoothstep(0.15, 0.5, depth));
	}
	if (crust > 0.0) {
		crack_ground(at, crust, drift, normal, color);
	}
	float rut = strength > 0.0 || far > 0.0 ? mark_ground(at, strength, far, wet, normal, color) : 0.0;
	sand_ground(at, eye, sand, rut, normal, color, roughness, specular);
	if (wet > 0.0) {
		wet_ground(at, wet, rut, normal, color, roughness, specular);
	}
}
