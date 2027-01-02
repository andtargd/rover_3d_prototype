"""Собирает все звуки игры в sounds/ и список в docs/.
Запуск: python tools/sounds/make_sounds.py [часть имени]. Нужны numpy, scipy, soundfile.
kenney/ - исходные записи Kenney (CC0), остальное синтез. Зерно постоянное: повторный запуск даёт то же самое."""
import json
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor

from dsp import *

ROOT = os.path.dirname(os.path.dirname(HERE))
ALL = []
OWN, KEN, MIX = "синтез", "Kenney", "Kenney + синтез"


def sound(path, when, origin=OWN, count=1, loop=False, db=-15.0):
    def wrap(make):
        ALL.append(dict(path=path, when=when, origin=origin, count=count, loop=loop, db=db, make=make))
        return make
    return wrap


# ---------------------------------------------------------------- моторы

def engine(rng, rpm, cylinders, cycles, pipe, tone, knock=0.0, uneven=0.1, hiss=0.15, whine=0.0, load=0.5, miss=0.0):
    """Четырёхтактный мотор: вспышки по порядку цилиндров, резонансы выхлопа, стук и шелест клапанов.
    Петля - целое число циклов, весь расчёт круговой, поэтому шва нет."""
    cycle = 120.0 / rpm                              # с, два оборота
    n = secs(cycle * cycles)
    x, ticks, air = np.zeros(n), np.zeros(n), np.zeros(n)
    own = rng.normal(1, uneven, cylinders)           # у каждого цилиндра свой голос
    for c in range(cycles):
        for k in range(cylinders):
            at = (c + k / cylinders + rng.normal(0, 0.006 * uneven / 0.1 / cylinders)) * cycle
            power = own[k] * rng.normal(1, uneven * 0.7)
            if rng.random() < miss:
                power *= 0.08
            width = min(0.0045, cycle / cylinders * 0.35)
            m = secs(min(width * 9, cycle * 0.9))
            t = times(m)
            pulse = (t / width) * np.exp(1 - t / width) - 0.55 * (t / width / 2.2) * np.exp(1 - t / width / 2.2)
            i = (secs(at) + np.arange(m)) % n
            x[i] += pulse * power
            air[i] += np.exp(-t / width / 1.5) * power
            m2 = secs(0.006)
            j = (secs(at) + np.arange(m2)) % n
            ticks[j] += rng.standard_normal(m2) * np.exp(-times(m2) / 0.0011) * power
            for valve in (0.31, 0.62):
                j = (secs(at + cycle * valve / cylinders) + np.arange(m2)) % n
                ticks[j] += rng.standard_normal(m2) * np.exp(-times(m2) / 0.0007) * 0.25
    x = x / x.std()
    rasp = noise(rng, n, 200, 4500, -4) * (air / air.max())
    body = drive(peaks(x, [(f, g, q) for f, g, q in pipe]) + rasp * load, 1.0 + load * 2.0)
    body = shape(body, lambda f: 1 / (1 + (f / tone) ** 2))
    # Основа ниже 100 Гц на ноутбуке не слышна: немного убрать низ и поднять середину.
    body = shape(body, lambda f: (np.clip(f, 60, 1800) / 60) ** 0.85 / (1 + (45 / f) ** 2))
    body = band(body, 32, 9000)
    out = body / body.std()
    out = out + band(ticks, 1100, 5200) / band(ticks, 1100, 5200).std() * knock
    out = out + noise(rng, n, 900, 7000, -3) * hiss * (0.5 + 0.5 * air / air.max())
    if whine:
        turns = round(rpm / 60 * 7.3 * n / SR)       # целое число периодов
        out = out + np.sin(2 * np.pi * turns * np.arange(n) / n + 0.6 * wobble(rng, n, 1, 4)) * whine
    return out


MOTO = dict(cylinders=1, pipe=[(105, 1.2, 2.0), (230, 2.2, 3.0), (560, 1.6, 3.5), (1250, 0.9, 4.0)])
CAR = dict(cylinders=4, pipe=[(75, 1.4, 1.6), (165, 1.5, 2.2), (390, 0.9, 2.5), (900, 0.4, 3.0)])
JEEP = dict(cylinders=4, pipe=[(48, 1.8, 1.4), (92, 1.7, 1.8), (240, 1.0, 2.0), (620, 0.5, 2.5)])
IDLE = {"moto": dict(MOTO, rpm=1500, cycles=48, tone=2200, knock=0.16, uneven=0.16, load=0.25, hiss=0.06),
        "car": dict(CAR, rpm=900, cycles=30, tone=1300, knock=0.12, uneven=0.12, load=0.15, hiss=0.10),
        "jeep": dict(JEEP, rpm=700, cycles=24, tone=1100, knock=0.34, uneven=0.10, load=0.25, hiss=0.10)}
RUN = {"moto": dict(MOTO, rpm=4800, cycles=150, tone=3600, knock=0.10, uneven=0.09, load=0.9, hiss=0.12),
       "car": dict(CAR, rpm=3000, cycles=96, tone=2400, knock=0.07, uneven=0.07, load=0.7, hiss=0.14, whine=0.03),
       "jeep": dict(JEEP, rpm=2100, cycles=70, tone=2000, knock=0.26, uneven=0.07, load=0.9, hiss=0.14, whine=0.07)}
NAMES = {"moto": "Мото", "car": "Легковой", "jeep": "Джип"}


def start_engine(rng, kind):
    """Стартёр крутит, мотор схватывает, обороты подскакивают и садятся на холостые."""
    turns = {"moto": 0.45, "car": 0.7, "jeep": 0.95}[kind]
    n = secs(turns)
    t = times(n)
    chug = {"moto": 11, "car": 9, "jeep": 6.5}[kind]
    beat = 0.55 + 0.45 * np.sin(2 * np.pi * chug * t) ** 2
    whirr = sum(np.sin(2 * np.pi * chug * k * 11 * t + 1.3 * np.sin(2 * np.pi * chug * t)) / k for k in range(1, 7))
    crank = band(whirr * beat + noise(rng, n, 300, 4000, -3) * 0.5 * beat, 120, 5000)
    crank = fade(crank / np.abs(crank).max(), 0.01, 0.05)
    base = engine(rng, **IDLE[kind])
    base = np.tile(base / base.std(), 3)
    length = 1.5
    u = np.arange(secs(length)) / secs(length)
    speed = np.interp(u, [0, 0.12, 0.3, 0.75, 1], [0.7, 2.0, 1.9, 1.1, 1.0])
    rev = np.interp(np.cumsum(speed), np.arange(len(base)), base)
    rev = rev * np.interp(u, [0, 0.06, 0.3, 0.7, 1], [0.2, 1.3, 1.1, 0.7, 0.55])
    relay = sample("impact_metal_light_002", 0.8)
    return mix((relay, 0.25, 0), (crank, 0.5, 0.04), (fade(rev, 0.02, 0.3) * 0.28, 1, turns - 0.03))


for _kind in ("moto", "car", "jeep"):
    sound(f"engine/{_kind}_idle", f"Мотор «{NAMES[_kind]}»: холостой ход, газ не нажат", loop=True, db=-23)(
        lambda rng, i, k=_kind: engine(rng, **IDLE[k]))
    sound(f"engine/{_kind}_run", f"Мотор «{NAMES[_kind]}» под нагрузкой: громкость по газу, высота по скорости", loop=True, db=-19)(
        lambda rng, i, k=_kind: engine(rng, **RUN[k]))
    sound(f"engine/{_kind}_start", f"Мотор «{NAMES[_kind]}» заводится: выезд из гаража, новый заезд", MIX, db=-15)(
        lambda rng, i, k=_kind: start_engine(rng, k))


@sound("engine/damaged", "Прочность ниже 50: слой поверх мотора, стук и перебои", loop=True, db=-24)
def _(rng, i):
    n = secs(4)
    x = np.zeros(n)
    at = 0.0
    while at < 3.95:
        s = secs(at)
        hit = modes(rng, secs(0.09), [310, 690, 1130, 1870, 2600], 0.02, [1, 0.8, 0.7, 0.5, 0.3], 0.03)
        x[(s + np.arange(len(hit))) % n] += hit * rng.uniform(0.3, 1.0)
        at += rng.choice([0.071, 0.142, 0.142, 0.213]) * rng.normal(1, 0.03)
    steam = noise(rng, n, 1800, 8000, 2) * (0.35 + 0.3 * wobble(rng, n, 2, 14)) * 0.12
    return x / x.std() + steam * 3


@sound("engine/died", "Прочность 0: мотор глохнет, заезд окончен", MIX, db=-13)
def _(rng, i):
    base = engine(rng, **dict(IDLE["car"], miss=0.25, uneven=0.3))
    base = np.tile(base / base.std(), 2)
    n = secs(1.3)
    u = np.arange(n) / n
    x = np.interp(np.cumsum(np.interp(u, [0, 0.3, 1], [1.5, 0.95, 0.25])), np.arange(len(base)), base) * np.interp(u, [0, 0.7, 1], [1, 0.8, 0])
    m = secs(1.6)
    steam = noise(rng, m, 1200, 9000, 1) * np.interp(times(m), [0, 0.08, 0.5, 1.6], [0, 1, 0.45, 0])
    return mix((drive(x, 2), 0.8, 0), (sample("impact_plate_heavy_001", 0.55), 0.9, 0.95), (steam, 0.07, 1.0),
               (sample("impact_metal_medium_003", 0.6), 0.35, 1.18))


# ---------------------------------------------------------------- колёса

@sound("wheels/roll_packed", "Качение по укатанной дороге", loop=True, db=-24)
def _(rng, i):
    n = secs(5)
    low = noise(rng, n, 45, 420, -5) * (1 + 0.35 * wobble(rng, n, 4, 40))
    return low + grains(rng, n, 420, 500, 4200, 0.003) * 2.2 + noise(rng, n, 400, 2500, -6) * 0.25


@sound("wheels/roll_sand", "Качение по глубокому песку: глухое шуршание", loop=True, db=-24)
def _(rng, i):
    n = secs(5)
    soft = noise(rng, n, 250, 2600, -4, 1) * (1 + 0.45 * wobble(rng, n, 3, 30))
    return soft + noise(rng, n, 60, 220, -3) * 0.6 + noise(rng, n, 3000, 9000, -2) * 0.10 * (1 + 0.8 * wobble(rng, n, 5, 50))


@sound("wheels/roll_swamp", "Качение по болоту: жижа чавкает и хлюпает под колёсами", loop=True, db=-23)
def _(rng, i):
    n = secs(5)
    mud = noise(rng, n, 90, 700, -5, 1) * (1 + 0.6 * wobble(rng, n, 6, 34))
    x = mud * 0.5
    for k in range(46):                              # пузыри и чмоканье: короткий тон ползёт вверх
        m = secs(rng.uniform(0.05, 0.14))
        t = times(m)
        low = rng.uniform(150, 420)
        tone = np.sin(2 * np.pi * (low * t + low * rng.uniform(1.5, 4.0) * t * t / t[-1] / 2))
        smack = band(tone + rng.standard_normal(m) * 0.5, 120, 2400) * np.sin(np.pi * t / t[-1]) ** 1.5
        x[(secs(k * 5 / 46 + rng.normal(0, 0.03)) + np.arange(m)) % n] += smack * rng.uniform(0.8, 2.6)
    return x + grains(rng, n, 160, 900, 5200, 0.004) * 1.1


@sound("wheels/roll_salt", "Качение по соляной корке: сухой хруст", loop=True, db=-24)
def _(rng, i):
    n = secs(5)
    crust = grains(rng, n, 900, 1800, 9500, 0.0014)
    big = grains(rng, n, 60, 700, 5000, 0.006)
    return crust / crust.std() + big / big.std() * 0.8 + noise(rng, n, 60, 500, -4) * 0.45


@sound("wheels/roll_bridge", "Качение по мосту: ржавые листы гремят под колёсами", MIX, loop=True, db=-22)
def _(rng, i):
    n = secs(4)
    x = noise(rng, n, 50, 350, -4) * 0.05
    for k in range(32):                              # стыки листов: восемь в секунду при 30 км/ч
        for axle, soft in ((0.0, 1.0), (0.042, 0.7)):
            hit = sample(f"impact_plate_{'medium' if k % 3 else 'heavy'}_00{rng.integers(0, 5)}", rng.uniform(0.62, 0.72))[:secs(0.3)]
            at = secs(k * 0.125 + axle + rng.normal(0, 0.004)) % n
            x[(at + np.arange(len(hit))) % n] += fade(hit, 0.001, 0.12) * rng.uniform(0.5, 1) * soft
    return x


@sound("wheels/skid_dirt", "Занос и ручник на дороге: колёса гребут гравий", loop=True, db=-20)
def _(rng, i):
    n = secs(4)
    scrub = noise(rng, n, 350, 3800, -2, 1) * (1 + 0.4 * wobble(rng, n, 10, 90))
    stones = grains(rng, n, 1500, 900, 7000, 0.002)
    return scrub + stones / stones.std() * 0.9 + noise(rng, n, 70, 260, -3) * 0.7


@sound("wheels/skid_salt", "Занос на соли: звонкий скрежет корки", loop=True, db=-21)
def _(rng, i):
    n = secs(4)
    x = noise(rng, n, 1200, 9000, -2, 1) * (1 + 0.5 * wobble(rng, n, 12, 120))
    x = peaks(x, [(1750, 1.6, 6), (2900, 1.2, 7), (4700, 0.8, 7)])
    crust = grains(rng, n, 700, 1500, 9000, 0.002)
    return x / x.std() + crust / crust.std() * 0.7


@sound("wheels/skid_screech", "Визг резины: занос на мосту и на твёрдых плитах посёлка", KEN, loop=True, db=-22)
def _(rng, i):
    x = sample("racing_skid")
    m = secs(0.4)                                    # перекрыть концы, чтобы петля не щёлкала
    mid = x[secs(0.05):-secs(0.05)]
    w = np.sqrt(np.linspace(0, 1, m))
    out = mid[:-m].copy()
    out[:m] = mid[:m] * w + mid[-m:] * w[::-1]
    return out


@sound("wheels/spin_sand", "Колёса буксуют в песке: газ есть, машина стоит", loop=True, db=-21)
def _(rng, i):
    n = secs(4)
    pulse = 0.55 + 0.45 * np.sin(2 * np.pi * 44 * np.arange(n) / n) ** 2
    spray = noise(rng, n, 900, 8000, -2, 1) * pulse * (1 + 0.3 * wobble(rng, n, 5, 60))
    return spray + noise(rng, n, 80, 600, -4) * pulse * 0.9


@sound("wheels/spin_swamp", "Колёса буксуют в болоте: грязь летит комьями", loop=True, db=-21)
def _(rng, i):
    n = secs(4)
    pulse = 0.4 + 0.6 * np.sin(2 * np.pi * 26 * np.arange(n) / n) ** 2
    slop = noise(rng, n, 120, 1500, -4, 1) * pulse * (1 + 0.4 * wobble(rng, n, 4, 40))
    drops = grains(rng, n, 260, 700, 4800, 0.005)
    return slop + drops / drops.std() * 0.55 * pulse


@sound("wheels/handbrake_on", "Ручник затянут (нажат пробел)", KEN, db=-20)
def _(rng, i):
    return mix(*[(sample(f"impact_metal_light_00{k % 5}", 1.5 + 0.06 * k)[:secs(0.05)], 0.35 + 0.05 * k, 0.034 * k) for k in range(7)],
               (sample("impact_generic_light_001", 0.8), 0.8, 0.25))


@sound("wheels/handbrake_off", "Ручник отпущен", KEN, db=-21)
def _(rng, i):
    return mix((sample("impact_metal_light_001", 1.2)[:secs(0.08)], 0.5, 0), (sample("impact_generic_light_003", 0.6), 0.9, 0.05))


@sound("wheels/suspension", "Подвеска пробита до отбойника: приземление, глубокая яма", MIX, count=3, db=-14)
def _(rng, i):
    n = secs(0.4)
    squeak = np.sin(2 * np.pi * np.cumsum(np.interp(times(n), [0, 0.12, 0.4], [620, 880, 540])) / SR) * decay(n, 0.09, 0.03)
    return mix((sample(f"impact_soft_heavy_00{i}", 0.8), 1.0, 0), (sample(f"impact_plate_heavy_00{i + 1}", 0.7), 0.45, 0.006),
               (band(squeak * (1 + 0.5 * rng.standard_normal(n)), 400, 4000), 0.06, 0.05), (sample(f"impact_metal_medium_00{i}", 0.5), 0.12, 0.09))


# ---------------------------------------------------------------- столкновения

def shards(rng, count, start, end, low=0.8, high=1.7):
    kinds = ["impact_metal_light", "impact_tin_medium", "impact_plate_light", "impact_generic_light"]
    return [(sample(f"{kinds[rng.integers(0, 4)]}_00{rng.integers(0, 5)}", rng.uniform(low, high)), rng.uniform(0.08, 0.3), rng.uniform(start, end)) for _ in range(count)]


@sound("crash/light", "Задел скалу или обломок, до 15 км/ч", KEN, count=3, db=-17)
def _(rng, i):
    return mix((sample(f"impact_plate_light_00{i}", 0.9), 0.9, 0), (sample(f"impact_soft_medium_00{i}", 0.9), 0.7, 0), (sample(f"impact_mining_00{i}", 1.2), 0.25, 0.004))


@sound("crash/medium", "Удар о скалу, 15-35 км/ч", MIX, count=3, db=-13)
def _(rng, i):
    grit = grains(rng, secs(0.7), 500, 800, 6000, 0.003, False, np.exp(-np.linspace(0, 6, secs(0.7))))
    return mix((sample(f"impact_plate_heavy_00{i}", 0.72), 1.0, 0), (sample(f"impact_punch_heavy_00{i}", 0.8), 0.8, 0),
               (sample(f"impact_mining_00{i + 1}", 0.8), 0.45, 0.01), (grit / np.abs(grit).max(), 0.22, 0.04), *shards(rng, 4, 0.05, 0.35))


@sound("crash/heavy", "Удар о скалу быстрее 35 км/ч", MIX, count=3, db=-10)
def _(rng, i):
    n = secs(0.5)
    thump = np.sin(2 * np.pi * np.cumsum(38 + 70 * np.exp(-times(n) / 0.05)) / SR) * decay(n, 0.13, 0.002)
    crunch = grains(rng, secs(0.5), 900, 300, 5000, 0.004, False, np.exp(-np.linspace(0, 5, secs(0.5))))
    x = mix((thump, 1.0, 0), (sample("racing_impact", 0.7 + 0.08 * i), 0.8, 0), (sample(f"impact_plate_heavy_00{i + 1}", 0.5), 1.0, 0.004),
            (sample(f"impact_plate_heavy_00{i}", 0.62), 0.7, 0.05), (crunch / np.abs(crunch).max(), 0.5, 0.01),
            (sample(f"impact_glass_light_00{i}", 0.9), 0.22, 0.07), *shards(rng, 9, 0.08, 0.8, 0.6, 1.5))
    return echo(drive(x, 2.2), 0.7, 0.15)


@sound("crash/debris", "Удар об остов машины, трубы, бочки: гулкое железо", MIX, count=3, db=-13)
def _(rng, i):
    n = secs(1.1)
    base = [118, 146, 97][i]
    ring = modes(rng, n, [base * k for k in (1, 1.59, 2.14, 2.65, 3.5, 4.6, 6.1)], 0.34, [1, 0.9, 0.7, 0.6, 0.45, 0.3, 0.2], 0.03)
    return mix((sample(f"impact_plate_medium_00{i}", 0.6), 1.0, 0), (ring / np.abs(ring).max(), 0.5, 0), (sample(f"impact_tin_medium_00{i}", 0.45), 0.5, 0.01), *shards(rng, 3, 0.08, 0.4))


@sound("crash/bridge_creak", "Мост на пределе: настил скрипит, но держит", MIX, count=3, db=-15)
def _(rng, i):
    n = secs(1.3)
    t = times(n)
    u = t / t[-1]
    pitch = [92, 74, 108][i] * (1 + 0.35 * np.sin(np.pi * u) + 0.05 * wobble(rng, n, 2, 9))   # железо трётся рывками
    turn = np.cumsum(pitch) / SR
    stick = (turn % 1.0) ** 6 * (1 + 0.6 * wobble(rng, n, 5, 30))
    groan = peaks(stick - stick.mean(), [(310 + 40 * i, 3.0, 9), (690, 2.6, 11), (1270, 1.8, 12), (2300, 1.0, 10)])
    groan = band(groan, 120, 5200) * np.sin(np.pi * u) ** 0.7
    return mix((groan / np.abs(groan).max(), 0.8, 0), (sample(f"impact_plate_medium_00{i}", 0.55), 0.35, 0.55 + 0.1 * i), (sample(f"impact_metal_medium_00{i + 1}", 0.5), 0.2, 0.2))


@sound("crash/bridge_fall", "Мост рухнул: листы сыплются на дно каньона", MIX, db=-9)
def _(rng, i):
    n = secs(2.6)
    dust = noise(rng, n, 60, 900, -4) * np.interp(times(n), [0, 0.7, 1.0, 2.6], [0.05, 0.3, 1.0, 0])
    falls = [(sample(f"impact_plate_heavy_00{k % 5}", rng.uniform(0.42, 0.6)), rng.uniform(0.6, 1.0), 0.75 + 0.09 * k + rng.uniform(0, 0.05)) for k in range(9)]
    return mix((sample("impact_metal_heavy_002", 0.45), 1.0, 0), (sample("impact_plate_heavy_001", 0.5), 0.9, 0.06), *falls,
               (dust, 0.16, 0), *shards(rng, 12, 0.8, 1.6, 0.6, 1.3))


@sound("crash/scrape", "Борт или навеска трётся о скалу", loop=True, db=-20)
def _(rng, i):
    n = secs(3)
    x = noise(rng, n, 500, 6500, -2, 1) * (1 + 0.6 * wobble(rng, n, 15, 140))
    x = peaks(x, [(780, 2.5, 9), (1420, 3.0, 12), (2350, 2.4, 12), (3700, 1.8, 10)])
    return x / x.std() + noise(rng, n, 80, 400, -3) * 0.5


@sound("crash/rollover", "Машина легла на бок или на крышу", MIX, db=-11)
def _(rng, i):
    return mix((sample("impact_soft_heavy_002", 0.6), 1.0, 0), (sample("impact_plate_heavy_002", 0.5), 0.9, 0.01), (sample("impact_plate_heavy_004", 0.6), 0.8, 0.34),
               (sample("impact_punch_heavy_003", 0.6), 0.6, 0.35), (sample("impact_plate_medium_001", 0.55), 0.5, 0.62), *shards(rng, 10, 0.1, 1.1, 0.6, 1.4))


@sound("crash/plough_dig", "Навеска цепляет землю или кочку", MIX, count=2, db=-16)
def _(rng, i):
    n = secs(0.45)
    dirt = noise(rng, n, 200, 3500, -4) * decay(n, 0.12, 0.02)
    return mix((dirt / np.abs(dirt).max(), 0.6, 0), (sample(f"impact_metal_heavy_00{i}", 0.55), 0.55, 0.01), (sample(f"impact_soft_heavy_00{i}"), 0.6, 0))


# ---------------------------------------------------------------- груз

@sound("cargo/load", "Ящик поставлен в кузов: взят заказ", KEN, count=3, db=-17)
def _(rng, i):
    return mix((sample(f"impact_wood_heavy_00{i}", 0.85), 1.0, 0), (sample(f"impact_plank_medium_00{i}"), 0.5, 0.012), (sample(f"impact_wood_light_00{i}", 0.8), 0.3, 0.11))


@sound("cargo/unload", "Ящик сдан в посёлке", KEN, count=2, db=-17)
def _(rng, i):
    slide = sample(f"footstep_snow_00{i}", 0.7)
    return mix((slide, 0.35, 0), (sample(f"impact_wood_medium_00{i}", 0.8), 1.0, 0.2), (sample(f"impact_wood_light_00{i + 2}", 0.9), 0.35, 0.33))


@sound("cargo/bump", "Ящики стучат друг о друга и о борт", KEN, count=4, db=-21)
def _(rng, i):
    return mix((sample(f"impact_wood_{'light' if i % 2 else 'medium'}_00{i}", 0.95), 1.0, 0), (sample(f"impact_wood_light_00{4 - i}", 1.1), 0.35, 0.05))


@sound("cargo/drop", "Ящик упал на землю", MIX, count=3, db=-13)
def _(rng, i):
    n = secs(0.3)
    dust = noise(rng, n, 400, 3500, -4) * decay(n, 0.07, 0.01)
    return mix((sample(f"impact_wood_heavy_00{i + 1}", 0.7), 1.0, 0), (sample(f"impact_plank_medium_00{i}", 0.8), 0.9, 0), (dust / np.abs(dust).max(), 0.25, 0.01),
               (sample(f"impact_wood_medium_00{i}", 0.85), 0.5, 0.19), (sample(f"impact_wood_light_00{i}", 0.9), 0.3, 0.32))


@sound("cargo/strap_snap", "Ремень лопнул, ящик сорвался с места", MIX, count=2, db=-14)
def _(rng, i):
    n = secs(0.22)
    whip = noise(rng, n, 1200, 9000, 0) * decay(n, 0.018, 0.0005)
    tw = pluck([82, 97][i], 0.45, 0.985, 0.8, rng)
    return mix((whip / np.abs(whip).max(), 0.9, 0), (tw, 0.7, 0.002), (sample(f"impact_metal_light_00{i}", 1.1), 0.3, 0.05))


@sound("cargo/lost", "Ящик потерян: сигнал игроку", KEN, db=-19)
def _(rng, i):
    return mix((sample("if_bong_001", 0.8), 0.8, 0), (sample("if_bong_001", 0.6), 1.0, 0.13))


# ---------------------------------------------------------------- зомби

UH, AH, EH, OH, OO = [560, 1050, 2350], [760, 1250, 2500], [540, 1650, 2450], [460, 830, 2350], [330, 760, 2200]


@sound("zombie/idle", "Стоит рядом и не видит машину: тихий хрип, изредка", count=4, db=-22)
def _(rng, i):
    p = [78, 66, 88, 72][i]
    return voice(rng, [(0, p), (0.4, p * 1.08), (1, p * 0.8)], [(0, UH), (0.5, [OH, UH, OO, EH][i]), (1, OO)], [1.3, 1.7, 1.1, 1.5][i],
                 breath=0.75, fry=0.7, rough=0.7, size=[1.0, 1.1, 0.95, 1.05][i], grit=1.6, amp=[(0, 0), (0.25, 0.8), (0.55, 1), (1, 0)])


@sound("zombie/notice", "Заметил машину: глаза загорелись", count=3, db=-15)
def _(rng, i):
    p = [120, 105, 138][i]
    return voice(rng, [(0, p * 0.7), (0.3, p * 1.35), (0.7, p * 1.2), (1, p * 0.75)], [(0, OO), (0.25, AH), (0.7, EH), (1, UH)], [0.8, 0.95, 0.7][i],
                 breath=0.5, fry=0.45, rough=0.6, size=[1, 1.08, 0.94][i], grit=3.5, amp=[(0, 0), (0.12, 0.8), (0.35, 1), (0.7, 0.7), (1, 0)])


@sound("zombie/chase", "Бежит за машиной: рычание, раз в 1-3 с", count=4, db=-17)
def _(rng, i):
    p = [98, 84, 112, 92][i]
    return voice(rng, [(0, p), (0.25, p * 1.25), (0.6, p * 1.05), (1, p * 0.7)], [(0, UH), (0.3, [AH, OH, EH, AH][i]), (1, [EH, UH, AH, OH][i])], [0.7, 0.85, 0.6, 0.95][i],
                 breath=0.6, fry=0.6, rough=0.85, size=[1, 1.12, 0.93, 1.05][i], grit=4.0, amp=[(0, 0), (0.08, 0.9), (0.4, 1), (1, 0)])


@sound("zombie/grab", "Уцепился за борт", MIX, count=2, db=-15)
def _(rng, i):
    v = voice(rng, [(0, 130), (0.4, 165), (1, 110)], [(0, EH), (0.5, AH), (1, UH)], 0.45, breath=0.5, fry=0.4, rough=0.7, size=1 + 0.08 * i, grit=4)
    return mix((sample(f"impact_punch_medium_00{i}", 0.9), 0.9, 0), (sample(f"impact_plate_light_00{i}", 0.8), 0.6, 0.015), (v, 0.6, 0.06))


@sound("zombie/strike", "Висящий бьёт машину, прочность падает", MIX, count=3, db=-14)
def _(rng, i):
    v = voice(rng, [(0, 125), (0.3, 150), (1, 95)], [(0, AH), (1, UH)], 0.32, breath=0.5, fry=0.5, rough=0.8, size=1 + 0.05 * i, grit=4)
    return mix((v, 0.4, 0), (sample(f"impact_plate_medium_00{i}", 0.75), 1.0, 0.09), (sample(f"impact_punch_medium_00{i + 1}", 0.85), 0.7, 0.09))


@sound("zombie/throw_box", "Висящий выкидывает ящик из кузова", MIX, count=2, db=-16)
def _(rng, i):
    v = voice(rng, [(0, 95), (0.5, 135), (1, 100)], [(0, OO), (0.6, AH), (1, UH)], 0.6, breath=0.5, fry=0.5, rough=0.6, size=1.05, grit=3)
    return mix((sample(f"footstep_snow_00{i + 2}", 0.6), 0.5, 0), (v, 0.6, 0.02), (sample(f"impact_wood_medium_00{i + 1}"), 0.8, 0.3))


@sound("zombie/hit", "Машина сбила зомби: он падает и потом встанет (10-25 км/ч)", MIX, count=3, db=-14)
def _(rng, i):
    v = voice(rng, [(0, 140), (1, 80)], [(0, AH), (1, OO)], 0.35, breath=0.6, fry=0.4, rough=0.7, size=1 + 0.05 * i, amp=[(0, 1), (0.3, 0.8), (1, 0)])
    return mix((sample(f"impact_punch_heavy_00{i}", 0.95), 1.0, 0), (sample(f"impact_plate_light_00{i + 1}", 0.7), 0.35, 0), (v, 0.35, 0.04), (sample(f"impact_soft_medium_00{i}", 0.8), 0.5, 0.33))


@sound("zombie/kill", "Насмерть сбит, раздавлен о скалу: сухой хруст", MIX, count=4, db=-12)
def _(rng, i):
    bones = mix(*[(modes(rng, secs(0.05), [rng.uniform(700, 1500), rng.uniform(1700, 3200), rng.uniform(3500, 5500)], 0.007), rng.uniform(0.3, 0.8), rng.uniform(0, 0.13)) for _ in range(9)])
    v = voice(rng, [(0, 150), (0.4, 120), (1, 60)], [(0, EH), (0.4, AH), (1, OO)], 0.55, breath=0.8, fry=0.6, rough=0.9, size=1 + 0.04 * i, amp=[(0, 1), (0.4, 0.7), (1, 0)])
    return mix((sample(f"impact_punch_heavy_00{i}", 0.8), 1.0, 0), (bones / np.abs(bones).max(), 0.5, 0.005), (sample(f"footstep_snow_00{i}", 0.9), 0.5, 0.02),
               (sample(f"impact_plate_medium_00{i}", 0.7), 0.35, 0), (v, 0.3, 0.05))


@sound("zombie/crumble", "Тело рассыпается в песок", count=3, db=-22)
def _(rng, i):
    n = secs(1.5 + 0.2 * i)
    d = np.interp(np.linspace(0, 1, n), [0, 0.15, 0.5, 1], [0.1, 1, 0.55, 0])
    sand = grains(rng, n, 5000, 1800, 10000, 0.0009, False, d)
    return sand / sand.std() + noise(rng, n, 900, 5000, -3, 1) * d * 0.5


@sound("zombie/step", "Шаг бегущего зомби по песку, для ближайших", KEN, count=4, db=-25)
def _(rng, i):
    return mix((sample(f"footstep_{'grass' if i % 2 else 'snow'}_00{i}", 0.85), 1.0, 0), (sample(f"impact_soft_medium_00{i}"), 0.25, 0))


@sound("zombie/shake_off", "Стряхнули: слетел с борта", MIX, count=2, db=-16)
def _(rng, i):
    n = secs(0.3)
    whoosh = noise(rng, n, 300, 2600, -3) * np.sin(np.pi * np.linspace(0, 1, n)) ** 2
    v = voice(rng, [(0, 115), (0.3, 155), (1, 90)], [(0, OH), (0.4, AH), (1, OO)], 0.6, breath=0.6, fry=0.4, rough=0.6, size=1 + 0.1 * i)
    return mix((whoosh / np.abs(whoosh).max(), 0.35, 0), (v, 0.65, 0.03), (sample(f"impact_soft_heavy_00{i}", 1.1), 0.6, 0.48))


# ---------------------------------------------------------------- навеска

@sound("plough/wedge", "Клин отбросил зомби в сторону", MIX, count=3, db=-14)
def _(rng, i):
    n = secs(0.6)
    ring = modes(rng, n, [340, 545, 910, 1380, 2120], 0.13, [1, 0.8, 0.6, 0.35, 0.2], 0.04)
    return mix((sample(f"impact_punch_heavy_00{i + 1}", 1.0), 0.9, 0), (sample(f"impact_metal_heavy_00{i}", 0.5), 0.7, 0), (ring / np.abs(ring).max(), 0.3, 0.002))


@sound("plough/spikes", "Зомби насажен на шипы", MIX, count=2, db=-14)
def _(rng, i):
    n = secs(0.16)
    slice_ = noise(rng, n, 1500, 7500, 0) * decay(n, 0.035, 0.012)
    return mix((slice_ / np.abs(slice_).max(), 0.55, 0), (sample(f"impact_punch_medium_00{i + 2}", 0.8), 1.0, 0.03), (sample(f"footstep_snow_00{i}", 0.7), 0.6, 0.05), (sample(f"impact_metal_medium_00{i}", 0.7), 0.3, 0.03))


@sound("plough/spikes_clear", "Тела слетели с шипов на заднем ходу", MIX, db=-17)
def _(rng, i):
    n = secs(0.35)
    drag = noise(rng, n, 700, 5000, -2) * np.interp(times(n), [0, 0.2, 0.35], [0.1, 1, 0])
    return mix((drag / np.abs(drag).max(), 0.5, 0), (sample("impact_soft_heavy_003", 0.9), 0.8, 0.33), (sample("impact_soft_medium_002", 0.9), 0.6, 0.47))


@sound("plough/scoop", "Зомби упал в ковш", MIX, count=2, db=-14)
def _(rng, i):
    n = secs(0.9)
    ring = modes(rng, n, [128, 205, 322, 480, 760], 0.26, [1, 0.9, 0.6, 0.4, 0.25], 0.05)
    return mix((sample(f"impact_plate_heavy_00{i + 2}", 0.6), 1.0, 0), (ring / np.abs(ring).max(), 0.5, 0), (sample(f"impact_punch_medium_00{i}", 0.8), 0.6, 0))


@sound("plough/scoop_crush", "Ковш упёрся в скалу: все, кто внутри, раздавлены", MIX, db=-10)
def _(rng, i):
    n = secs(0.45)
    crunch = grains(rng, n, 1100, 500, 6000, 0.004, False, np.exp(-np.linspace(0, 5, n)))
    return echo(mix((sample("impact_plate_heavy_000", 0.45), 1.0, 0), (sample("impact_punch_heavy_002", 0.65), 0.9, 0.01), (crunch / np.abs(crunch).max(), 0.6, 0.02),
                    (sample("impact_mining_002", 0.6), 0.5, 0), (sample("impact_plate_medium_003", 0.5), 0.5, 0.17)), 0.6, 0.15)


# ---------------------------------------------------------------- гараж и деньги

def ratchet(rng, clicks, gap, pitch=1.0):
    return mix(*[(sample(f"impact_metal_light_00{rng.integers(0, 5)}", pitch * rng.uniform(1.9, 2.1))[:secs(0.035)], rng.uniform(0.6, 1), k * gap) for k in range(clicks)])


@sound("garage/open", "Открыт гараж", MIX, db=-17)
def _(rng, i):
    n = secs(0.75)
    t = times(n)
    roll = noise(rng, n, 150, 2500, -4) * (0.4 + 0.6 * np.abs(np.sin(2 * np.pi * 13 * t))) * np.interp(t, [0, 0.1, 0.6, 0.75], [0, 1, 0.8, 0])
    return mix((roll / np.abs(roll).max(), 0.5, 0), (sample("impact_plate_heavy_003", 0.6), 0.9, 0.7))


@sound("garage/wheel", "Поставлено другое колесо или число колёс: гайковёрт", MIX, count=2, db=-16)
def _(rng, i):
    n = secs(0.55)
    t = times(n)
    rate = 27 + 3 * i
    spin = sum(np.sin(2 * np.pi * np.cumsum(np.interp(t, [0, 0.08, 0.55], [150, 310, 290])) / SR * k) / k for k in range(1, 8))
    hammer = np.zeros(n)
    for k in range(int(0.4 * rate)):
        s = secs(0.12 + k / rate)
        hit = modes(rng, secs(0.03), [900, 1900, 3300], 0.006)
        hammer[s:s + len(hit)] += hit[:max(0, n - s)]
    gun = fade(spin * 0.10 + band(hammer, 500, 7000) * 0.5 + noise(rng, n, 2000, 8000, 0) * 0.05, 0.01, 0.04)
    return mix((sample(f"impact_soft_medium_00{i}", 0.7), 0.8, 0), (gun, 0.7, 0.12), (sample(f"impact_metal_medium_00{i}", 0.8), 0.25, 0.68))


@sound("garage/engine", "Поставлен другой мотор: тяжёлый стук и трещотка", MIX, db=-16)
def _(rng, i):
    return mix((sample("impact_plate_heavy_001", 0.55), 1.0, 0), (sample("impact_soft_heavy_001", 0.8), 0.8, 0), (ratchet(rng, 6, 0.045, 0.85), 0.45, 0.24), (ratchet(rng, 5, 0.045, 0.9), 0.45, 0.56))


@sound("garage/frame", "Сменилась рама", KEN, db=-16)
def _(rng, i):
    return mix((sample("impact_metal_heavy_002", 0.4), 0.8, 0), (sample("impact_plate_heavy_004", 0.5), 1.0, 0.01), (sample("impact_metal_heavy_001", 0.5), 0.5, 0.2))


@sound("garage/plough", "Поставлена или снята навеска", KEN, db=-16)
def _(rng, i):
    return mix((sample("impact_plate_medium_002", 0.6), 0.9, 0), (sample("impact_metal_medium_004", 0.6), 0.6, 0.02), (sample("impact_metal_light_003", 0.8), 0.4, 0.2), (sample("impact_metal_light_004", 0.9), 0.4, 0.3))


@sound("garage/part", "Сменился привод, рулевые, укладка или место груза", MIX, count=2, db=-18)
def _(rng, i):
    return mix((ratchet(rng, 5 + i, 0.042), 0.6, 0), (sample(f"impact_metal_medium_00{i + 1}", 0.9), 0.5, 0.26))


def coins(rng, count, span):
    parts = []
    for k in range(count):
        f = rng.uniform(3300, 5200)
        ding = modes(rng, secs(0.22), [f, f * 1.51, f * 2.13, f * 2.7], 0.045, [1, 0.7, 0.5, 0.3], 0.01, 0.0003)
        parts.append((ding, rng.uniform(0.25, 0.7), rng.uniform(0, span) if k else 0))
    x = mix(*parts)
    return x / np.abs(x).max()


@sound("garage/buy", "Куплены детали: касса и жетоны", MIX, db=-14)
def _(rng, i):
    n = secs(1.0)
    bell = modes(rng, n, [2093, 2637, 4190, 5290, 6280], 0.28, [1, 0.8, 0.45, 0.3, 0.2], 0.001)
    return mix((sample("impact_metal_medium_002", 1.1), 0.5, 0), (sample("impact_wood_medium_002", 0.9), 0.7, 0.01), (bell / np.abs(bell).max(), 0.5, 0.10), (coins(rng, 9, 0.35), 0.45, 0.2))


@sound("garage/denied", "Не хватает жетонов, груз не влезает, кнопка заблокирована", KEN, db=-19)
def _(rng, i):
    return mix((sample("if_error_006", 0.9), 1.0, 0))


@sound("garage/reset", "Прогресс стёрт («Начать сначала»)", KEN, db=-16)
def _(rng, i):
    return mix((sample("plat_break", 0.7), 0.9, 0), (sample("impact_plate_medium_004", 0.6), 0.7, 0.1), (sample("if_bong_001", 0.5), 0.7, 0.35))


# ---------------------------------------------------------------- доставка и маршрут

NOTE = {k: 440 * 2 ** (s / 12) for k, s in dict(D3=-19, A3=-12, C4=-9, D4=-7, F4=-4, G4=-2, A4=0, C5=3, D5=5, F5=8, A5=12).items()}


def riff(rng, notes, gap=0.11, ring=1.1, damp=0.9965):
    """Гитарный перебор: (нота, номер доли, громкость)."""
    x = mix(*[(pluck(NOTE[k], ring, damp, 0.45, rng), g, at * gap) for k, at, g in notes])
    return peaks(x, [(190, 0.7, 2), (420, 0.5, 2)]) / np.abs(x).max()


@sound("delivery/orders_open", "Открыта доска заказов в посёлке", KEN, db=-18)
def _(rng, i):
    return mix((sample("impact_wood_light_000", 1.1), 0.7, 0), (sample("footstep_grass_002", 1.5), 0.6, 0.05), (sample("if_open_001"), 0.25, 0.05))


@sound("delivery/orders_close", "Доска заказов закрыта", KEN, db=-19)
def _(rng, i):
    return mix((sample("footstep_grass_001", 1.6), 0.6, 0), (sample("impact_wood_light_003", 0.95), 0.8, 0.09))


@sound("delivery/order_take", "Заказ взят: печать на накладной", KEN, db=-16)
def _(rng, i):
    return mix((sample("footstep_grass_003", 1.7), 0.5, 0), (sample("impact_soft_medium_001", 1.3), 1.0, 0.13), (sample("impact_wood_medium_004", 1.2), 0.6, 0.13))


@sound("delivery/pay", "Заказ сдан, жетоны начислены", MIX, db=-14)
def _(rng, i):
    return mix((coins(rng, 14, 0.5), 0.5, 0), (riff(rng, [("D4", 0, 0.7), ("A4", 1, 0.8), ("D5", 2, 1.0)], 0.09, 0.9), 0.7, 0.05))


@sound("delivery/order_lost", "Заказ потерян: не осталось ни одного ящика", db=-15)
def _(rng, i):
    return riff(rng, [("F4", 0, 0.9), ("D4", 1.6, 0.9), ("A3", 3.2, 1.0), ("D3", 3.3, 0.8)], 0.11, 1.0)


@sound("delivery/target", "Q: стрелка показывает на другой посёлок", KEN, db=-20)
def _(rng, i):
    return mix((sample("ui_switch3", 1.1), 0.5, 0), (sample("if_select_005", 1.0), 0.3, 0.02))


@sound("delivery/arrive", "Въезд во двор посёлка: рында на воротах", MIX, db=-17)
def _(rng, i):
    n = secs(2.2)
    bell = modes(rng, n, [587, 704, 1174, 1571, 2349, 3170], 0.7, [0.8, 0.5, 1, 0.5, 0.35, 0.2], 0.002)
    bell = bell / np.abs(bell).max()
    return mix((bell, 0.7, 0), (sample("impact_metal_medium_001", 0.9), 0.3, 0), (bell, 0.45, 0.34))


@sound("delivery/guard_shot", "Охрана посёлка убивает зомби: выстрел с эхом", count=3, db=-13)
def _(rng, i):
    n = secs(0.35)
    crack = noise(rng, n, 300, 9000, -2, 1) * (decay(n, 0.012, 0.0003) + 0.25 * decay(n, 0.07, 0.001))
    thump = np.sin(2 * np.pi * np.cumsum(55 + 160 * np.exp(-times(n) / 0.02)) / SR) * decay(n, 0.05)
    x = drive(mix((crack / np.abs(crack).max(), 1.0, 0), (thump, 0.8, 0)), 3)
    return echo(x, 1.5, 0.3, 1400, 5 + i)


@sound("route/checkpoint", "Пройдены флажки маршрута", MIX, db=-16)
def _(rng, i):
    return mix((sample("footstep_grass_004", 1.2), 0.3, 0), (riff(rng, [("A4", 0, 0.8), ("D5", 1, 1.0)], 0.1, 0.8), 0.9, 0.02))


@sound("route/finish", "Финиш, груз довезён", db=-13)
def _(rng, i):
    return riff(rng, [("D3", 0, 0.9), ("D4", 0, 0.7), ("F4", 1, 0.7), ("A4", 2, 0.8), ("C5", 3, 0.8), ("D5", 4, 1.0), ("A4", 4, 0.6), ("D4", 4, 0.6), ("F5", 6, 0.7), ("D5", 7.5, 0.9), ("A5", 7.5, 0.6), ("D3", 7.5, 0.8)], 0.13, 1.6)


@sound("route/fail", "Заезд не засчитан или машина сломана", db=-14)
def _(rng, i):
    return riff(rng, [("A4", 0, 0.8), ("G4", 1.5, 0.8), ("F4", 3, 0.8), ("D4", 5, 0.9), ("A3", 5.1, 0.8), ("D3", 5.2, 1.0)], 0.14, 1.7)


@sound("route/respawn", "R: машина снова на колёсах", MIX, db=-17)
def _(rng, i):
    n = secs(0.35)
    up = noise(rng, n, 250, 2500, -3) * np.sin(np.pi * np.linspace(0, 1, n) ** 1.6) ** 2
    return mix((up / np.abs(up).max(), 0.45, 0), (sample("impact_soft_heavy_004", 0.9), 0.9, 0.3), (sample("impact_plate_light_003", 0.8), 0.35, 0.31))


# ---------------------------------------------------------------- фон и интерфейс

@sound("ambience/desert", "Ветер в пустыне, звучит всегда", loop=True, db=-29)
def _(rng, i):
    n = secs(14)
    low = noise(rng, n, 70, 500, -5) * (1 + 0.55 * wobble(rng, n, 1, 6))
    high = noise(rng, n, 500, 2600, -5) * (1 + 0.85 * wobble(rng, n, 2, 9)) * 0.45
    whistle = 0
    for f, w in ((410, 0.16), (615, 0.10)):
        whistle = whistle + noise(rng, n, f * 0.94, f * 1.06, 0, 4) * np.maximum(wobble(rng, n, 1, 5), 0) ** 2 * w * 2
    return low + high + whistle


@sound("ambience/speed_wind", "Встречный ветер: громкость по скорости, от 25 км/ч", loop=True, db=-25)
def _(rng, i):
    n = secs(6)
    return noise(rng, n, 120, 1800, -5, 1) * (1 + 0.25 * wobble(rng, n, 4, 30)) + noise(rng, n, 1500, 7000, -4) * 0.18


@sound("ambience/settlement", "Посёлок: генератор за стеной, скрип флюгера, ветер", loop=True, db=-29)
def _(rng, i):
    n = secs(12)
    turns = round(1500 / 120 * 12)                   # генератор 1500 об/мин ровно укладывается в петлю
    gen = engine(rng, **dict(CAR, rpm=1500, cycles=turns, tone=420, knock=0.05, load=0.1, uneven=0.06, hiss=0.02))
    gen = np.interp(np.linspace(0, len(gen), n, endpoint=False), np.arange(len(gen)), gen)
    x = band(gen, 40, 700) / gen.std() * 0.6 + noise(rng, n, 90, 900, -5) * (1 + 0.5 * wobble(rng, n, 1, 6)) * 0.6
    for at in (2.1, 5.9, 9.4):
        m = secs(0.5)
        f = np.interp(times(m), [0, 0.2, 0.5], [720, 910, 650]) * rng.uniform(0.95, 1.05)
        x[secs(at):secs(at) + m] += np.sign(np.sin(2 * np.pi * np.cumsum(f) / SR)) * decay(m, 0.16, 0.08) * 0.12
    return x


@sound("ui/click", "Нажата любая кнопка; особые звуки ложатся поверх", KEN, db=-21)
def _(rng, i):
    return sample("ui_click3")


@sound("ui/hover", "Курсор наведён на кнопку", KEN, db=-30)
def _(rng, i):
    return sample("ui_rollover2")


@sound("ui/back", "Гараж: возврат к своей машине без некупленных деталей", KEN, db=-22)
def _(rng, i):
    return sample("if_back_002")


@sound("ui/warning", "Предупреждение: «Стереть всё?», прочность ниже 25", KEN, db=-18)
def _(rng, i):
    return mix((sample("if_question_003"), 1.0, 0))


# ---------------------------------------------------------------- крюк

@sound("hook/shot", "Крюк выстрелил: хлопок и свист разматывающегося троса", MIX, count=2, db=-13)
def _(rng, i):
    n = secs(0.5)
    puff = noise(rng, secs(0.16), 150, 2600, -4) * decay(secs(0.16), 0.03, 0.001)
    reel = grains(rng, n, 420, 1500, 7000, 0.0015, False, np.linspace(1, 0.35, n)) * np.interp(times(n), [0, 0.04, 0.35, 0.5], [0, 1, 0.6, 0])
    whizz = noise(rng, n, 1200, 5200, -2) * np.interp(times(n), [0, 0.03, 0.5], [0, 1, 0])
    return mix((puff / np.abs(puff).max(), 1.0, 0), (sample(f"impact_metal_medium_00{i}", 0.8), 0.6, 0), (sample(f"impact_punch_medium_00{i}", 0.8), 0.6, 0),
               (reel / np.abs(reel).max(), 0.3, 0.03), (whizz / np.abs(whizz).max(), 0.16, 0.03))


@sound("hook/stone", "Крюк впился в скалу, бетон или дом", MIX, count=2, db=-13)
def _(rng, i):
    n = secs(0.5)
    grit = grains(rng, n, 380, 900, 6000, 0.003, False, np.exp(-np.linspace(0, 6, n)))
    return mix((sample(f"impact_mining_00{i}", 0.85), 1.0, 0), (sample(f"impact_metal_medium_00{i + 2}", 0.9), 0.5, 0), (grit / np.abs(grit).max(), 0.3, 0.03))


@sound("hook/metal", "Крюк зацепился за железо: остов, труба, мачта, мост", MIX, count=2, db=-13)
def _(rng, i):
    n = secs(0.9)
    base = [212, 178][i]
    ring = modes(rng, n, [base * k for k in (1, 1.59, 2.14, 2.9, 4.1)], 0.22, [1, 0.8, 0.7, 0.5, 0.3], 0.03)
    return mix((sample(f"impact_metal_heavy_00{i + 1}", 0.8), 1.0, 0), (ring / np.abs(ring).max(), 0.4, 0), (sample(f"impact_metal_light_00{i}", 0.9), 0.35, 0.07))


@sound("hook/wood", "Крюк воткнулся в ящик, дерево, столб или табличку", MIX, count=2, db=-13)
def _(rng, i):
    n = secs(0.18)
    crack = noise(rng, n, 700, 5000, -2) * decay(n, 0.02, 0.0005)
    return mix((sample(f"impact_plank_medium_00{i + 2}", 0.8), 1.0, 0), (sample(f"impact_wood_heavy_00{i + 2}", 0.95), 0.8, 0), (crack / np.abs(crack).max(), 0.4, 0))


@sound("hook/miss", "Промах: крюк ни за что не зацепился, трос сматывается", MIX, db=-18)
def _(rng, i):
    parts = [(sample(f"impact_metal_light_00{k % 5}", 1.7 + 0.03 * k)[:secs(0.035)], 0.5 - 0.02 * k, 0.12 + 0.03 * k) for k in range(12)]
    return mix((sample("impact_soft_medium_001", 0.8), 0.8, 0), *parts, (sample("impact_generic_light_002", 0.7), 0.6, 0.5))


@sound("hook/release", "Крюк отцепился: щелчок замка, трос хлестнул", MIX, db=-16)
def _(rng, i):
    n = secs(0.25)
    whip = noise(rng, n, 1000, 8000, -1) * decay(n, 0.03, 0.004)
    return mix((sample("impact_metal_light_003", 1.0), 0.9, 0), (sample("impact_metal_medium_004", 1.1), 0.4, 0.03), (whip / np.abs(whip).max(), 0.4, 0.05))


@sound("hook/winch", "Лебёдка тянет машину или ящик: гул мотора, шестерни, скрип троса", loop=True, db=-20)
def _(rng, i):
    n = secs(3.5)
    t = np.arange(n) / n
    load = 1 + 0.12 * wobble(rng, n, 2, 12)
    turn = 2 * np.pi * (round(96 * 3.5) * t + 0.4 * wobble(rng, n, 1, 5))   # целое число оборотов: шва нет
    hum = sum(np.sin(turn * k + rng.uniform(0, 6.28)) / k ** 0.8 for k in range(1, 9))
    hum = peaks(hum, [(290, 1.6, 3), (760, 1.2, 4)]) * load
    teeth = (0.5 + 0.5 * np.sin(2 * np.pi * round(24 * 3.5) * t)) ** 8
    gear = noise(rng, n, 900, 5000, -2) * teeth
    creak = noise(rng, n, 500, 2400, -2) * np.clip(wobble(rng, n, 3, 9), 0, 1) ** 2
    return hum / hum.std() + gear / gear.std() * 0.45 + creak / creak.std() * 0.22


# ---------------------------------------------------------------- телега

@sound("cart/hitch", "Дышло встало на шар: тяжёлый лязг и щелчок замка", MIX, db=-13)
def _(rng, i):
    n = secs(0.7)
    ring = modes(rng, n, [164 * k for k in (1, 1.53, 2.31, 3.2, 4.6)], 0.16, [1, 0.8, 0.6, 0.4, 0.3], 0.03)
    return mix((sample("impact_metal_heavy_003", 0.7), 1.0, 0), (ring / np.abs(ring).max(), 0.35, 0), (sample("impact_plate_heavy_001", 0.75), 0.4, 0.01),
               (sample("impact_metal_light_002", 0.9), 0.7, 0.16), (sample("impact_wood_medium_001", 0.7), 0.3, 0.2))


@sound("cart/unhitch", "Телегу отцепили: замок открылся, опоры встали на землю", MIX, db=-15)
def _(rng, i):
    n = secs(0.25)
    dust = noise(rng, n, 300, 3000, -4) * decay(n, 0.05, 0.01)
    return mix((sample("impact_metal_light_001", 0.85), 0.8, 0), (sample("impact_metal_medium_002", 0.75), 0.7, 0.07), (sample("impact_soft_heavy_001", 0.75), 0.9, 0.24),
               (sample("impact_wood_heavy_004", 0.65), 0.5, 0.25), (dust / np.abs(dust).max(), 0.2, 0.25))


@sound("cart/roll", "Телега едет за машиной: скрип досок и рессор, стук бортов", MIX, loop=True, db=-25)
def _(rng, i):
    n = secs(5.3)
    x = noise(rng, n, 60, 420, -4) * 0.05
    for k in range(17):                              # доски и борта постукивают вразнобой
        kind = ["wood_light", "wood_medium", "plank_medium", "metal_light"][rng.integers(0, 4)]
        hit = fade(sample(f"impact_{kind}_00{rng.integers(0, 5)}", rng.uniform(0.65, 0.95))[:secs(0.22)], 0.001, 0.1)
        at = secs((k + rng.uniform(-0.35, 0.35)) * 5.3 / 17) % n
        x[(at + np.arange(len(hit))) % n] += hit * rng.uniform(0.15, 0.6)
    for k in range(5):                               # рессоры и доски скрипят
        m = secs(rng.uniform(0.25, 0.5))
        u = np.linspace(0, 1, m)
        pitch = rng.uniform(150, 260) * (1 + 0.3 * np.sin(np.pi * u) + 0.04 * wobble(rng, m, 2, 9))
        stick = (np.cumsum(pitch) / SR % 1.0) ** 6
        creak = band(peaks(stick - stick.mean(), [(520, 2.4, 9), (1150, 2.2, 10), (2100, 1.2, 10)]), 250, 4200) * np.sin(np.pi * u) ** 0.8
        at = secs((k + rng.uniform(0.1, 0.6)) * 5.3 / 5) % n
        x[(at + np.arange(m)) % n] += creak / np.abs(creak).max() * rng.uniform(0.1, 0.22)
    return x


@sound("cart/bump", "Телега подскочила на кочке или задела препятствие: груз грохнул о пол", MIX, count=3, db=-15)
def _(rng, i):
    return mix((sample(f"impact_wood_heavy_00{i}", 0.7), 1.0, 0), (sample(f"impact_plank_medium_00{i + 1}", 0.7), 0.6, 0.01),
               (sample(f"impact_metal_medium_00{i}", 0.65), 0.3, 0.03), (sample(f"impact_wood_medium_00{4 - i}", 0.8), 0.45, 0.13))


@sound("cart/fall", "Телега легла на бок: треск досок, груз грохнулся о землю", MIX, db=-10)
def _(rng, i):
    n = secs(0.6)
    dust = noise(rng, n, 200, 3000, -4) * decay(n, 0.14, 0.02)
    crack = noise(rng, secs(0.2), 600, 5000, -2) * decay(secs(0.2), 0.025, 0.0005)
    return mix((sample("impact_wood_heavy_000", 0.5), 1.0, 0), (sample("impact_soft_heavy_003", 0.55), 1.0, 0.02), (sample("impact_plank_medium_003", 0.55), 0.8, 0.05),
               (crack / np.abs(crack).max(), 0.35, 0.04), (dust / np.abs(dust).max(), 0.35, 0.05), (sample("impact_wood_heavy_002", 0.65), 0.7, 0.33),
               (sample("impact_metal_heavy_000", 0.55), 0.4, 0.35), (sample("impact_wood_medium_003", 0.8), 0.45, 0.58), (sample("impact_wood_light_002", 0.8), 0.3, 0.77))


# ---------------------------------------------------------------- сборка

def render(job):
    index, i = job
    item = ALL[index]
    name = item["path"] + (f"_{i + 1}" if item["count"] > 1 else "")
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    x = item["make"](rng, i)
    if not item["loop"]:
        loud = np.nonzero(np.abs(x) > np.abs(x).max() * 0.002)[0]
        x = fade(x[:loud[-1] + 1], 0.0003, 0.02)
    x = level(x, item["db"], item["loop"])
    path = os.path.join(ROOT, "sounds", name + ".ogg")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with sf.SoundFile(path, "w", SR, 1, format="OGG", subtype="VORBIS") as out:
        for s in range(0, len(x), 4096):             # одним куском длинный файл роняет libsndfile
            out.write(x[s:s + 4096].astype(np.float32))
    return index, dict(file=name + ".ogg", seconds=round(len(x) / SR, 2))


if __name__ == "__main__":
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    jobs = [(k, i) for k, item in enumerate(ALL) if only in item["path"] for i in range(item["count"])]
    files = {}
    with ProcessPoolExecutor(6) as pool:
        for index, info in pool.map(render, jobs):
            files.setdefault(index, []).append(info)
    print(len(jobs), "файлов")
    if not only:
        table = [dict({k: v for k, v in item.items() if k not in ("make", "db")}, files=files[k]) for k, item in enumerate(ALL)]
        with open(os.path.join(HERE, "list.json"), "w", encoding="utf-8") as out:
            json.dump(table, out, ensure_ascii=False, indent=1)
