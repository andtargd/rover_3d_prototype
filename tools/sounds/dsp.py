"""Кирпичики синтеза: шум, удары, струна, голос, склейка. Всё в моно, 44100 Гц."""
import os
import numpy as np
import soundfile as sf
from scipy.signal import lfilter, resample_poly

SR = 44100
HERE = os.path.dirname(os.path.abspath(__file__))
KENNEY = os.path.join(HERE, "kenney")


def secs(t):
    return int(round(t * SR))


def times(n):
    return np.arange(n) / SR


def shape(x, curve):
    """Фильтр через спектр. Круговой, поэтому петля остаётся без шва."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(np.fft.rfft(x) * curve(np.maximum(f, 1.0)), len(x))


def band(x, lo, hi, order=2):
    return shape(x, lambda f: 1 / np.sqrt((1 + (lo / f) ** (2 * order)) * (1 + (f / hi) ** (2 * order))))


def noise(rng, n, lo, hi, tilt=0.0, order=2):
    """Шум в полосе; tilt - наклон спектра, дБ на октаву."""
    x = shape(rng.standard_normal(n), lambda f: (f / 1000.0) ** (tilt / 6.02))
    x = band(x, lo, hi, order)
    return x / x.std()


def peaks(x, list_):
    """Резонансы: (частота, усиление, добротность) поверх исходного звука."""
    def curve(f):
        h = np.ones(len(f), complex)
        for f0, gain, q in list_:
            h = h + gain / (1 + 1j * q * (f / f0 - f0 / f))
        return h
    return shape(x, curve)


def wobble(rng, n, slowest=1, fastest=6):
    """Медленное случайное колебание -1..1, целое число периодов в петле."""
    t = np.arange(n) / n
    x = sum(rng.uniform(0.4, 1) * np.sin(2 * np.pi * (k * t + rng.random())) for k in range(slowest, fastest + 1))
    return x / np.abs(x).max()


def decay(n, tau, attack=0.001):
    t = times(n)
    return np.minimum(t / attack, 1) * np.exp(-t / tau)


def fade(x, start=0.002, end=0.02):
    x = np.array(x, float)
    a, b = max(secs(start), 1), max(secs(end), 1)
    x[:a] *= np.linspace(0, 1, a)
    x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def modes(rng, n, freqs, tau, amps=None, spread=0.0, strike=0.0007):
    """Сумма затухающих тонов: так звенят металл и дерево."""
    t = times(n)
    out = np.zeros(n)
    for i, f in enumerate(freqs):
        f = f * (1 + rng.uniform(-spread, spread))
        a = (amps[i] if amps is not None else 1.0) * rng.uniform(0.6, 1.0)
        out += a * np.exp(-t / (tau * (freqs[0] / f) ** 0.6)) * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28))
    m = n // 6
    out[-m:] *= np.linspace(1, 0, m)                 # звон не обрывается щелчком
    return out * np.minimum(t / strike, 1)


def grains(rng, n, rate, lo, hi, length=0.004, loop=True, density=None):
    """Россыпь щелчков: гравий, корка, песчинки. density - вероятность по времени 0..1."""
    count = rng.poisson(rate * n / SR)
    hits = np.zeros(n)
    at = rng.integers(0, n, count)
    if density is not None:
        at = at[rng.random(count) < density[at]]
    np.add.at(hits, at, rng.lognormal(0, 0.8, len(at)) * rng.choice([-1, 1], len(at)))
    m = secs(length * 6)
    kernel = rng.standard_normal(m) * np.exp(-times(m) / length)
    if loop:
        x = np.fft.irfft(np.fft.rfft(hits) * np.fft.rfft(kernel, n), n)
    else:
        x = np.convolve(hits, kernel)[:n]
    return band(x, lo, hi)


def pluck(freq, length, damp=0.996, bright=0.5, rng=None):
    """Струна Карплуса - Стронга."""
    n = secs(length)
    period = SR / freq
    size = int(period - 0.5)
    frac = period - 0.5 - size
    burst = rng.uniform(-1, 1, size)
    burst = lfilter([bright], [1, bright - 1], burst)
    x = np.zeros(n)
    x[:size] = burst - burst.mean()
    a = np.zeros(size + 3)
    a[0] = 1
    a[size] -= damp * 0.5 * (1 - frac)
    a[size + 1] -= damp * 0.5
    a[size + 2] -= damp * 0.5 * frac
    y = lfilter([1], a, x)
    return fade(y / np.abs(y).max(), 0.001, 0.08)


def mix(*parts, length=None):
    """Слои: (звук, громкость, задержка с)."""
    parts = [(p + (0.0,))[:3] for p in parts]
    n = max(len(x) + secs(at) for x, _, at in parts)
    if length:
        n = max(n, secs(length))
    out = np.zeros(n)
    for x, gain, at in parts:
        s = secs(at)
        out[s:s + len(x)] += np.asarray(x) * gain
    return out


def sample(name, pitch=1.0):
    """Запись Kenney в моно; pitch < 1 - ниже и длиннее."""
    path = next(os.path.join(KENNEY, name + e) for e in (".ogg", ".wav") if os.path.exists(os.path.join(KENNEY, name + e)))
    x, sr = sf.read(path, always_2d=True)
    x = x.mean(1)
    if sr != SR:
        x = resample_poly(x, SR, sr)
    if pitch != 1.0:
        x = np.interp(np.arange(0, len(x) - 1, pitch), np.arange(len(x)), x)
    peak = np.abs(x).max()
    loud = np.nonzero(np.abs(x) > peak * 0.03)[0]     # тишина в начале дала бы задержку
    tail = np.nonzero(np.abs(x) > peak * 0.004)[0]
    x = x[max(loud[0] - 40, 0):tail[-1] + 1]
    return fade(x / peak, 0.0005, 0.01)


def drive(x, amount):
    """Мягкая перегрузка."""
    return np.tanh(x / np.abs(x).max() * amount) / np.tanh(amount)


def echo(x, tail=1.2, gain=0.25, dark=1500, seed=1):
    """Раскатистый отзвук открытой местности: сплошной затухающий хвост без отдельных повторов."""
    n = secs(tail)
    t = times(n)
    room = np.random.default_rng(seed).standard_normal(n) * np.exp(-t / (tail / 4)) * np.minimum(t / 0.06, 1)
    dry = np.concatenate([x, np.zeros(n)])
    wet = band(np.append(np.convolve(x, room), 0.0), 90, dark)
    return fade(dry + wet / np.abs(wet).max() * np.abs(x).max() * gain, 0, 0.2)


def voice(rng, pitch, vowels, length, breath=0.35, fry=0.5, rough=0.35, size=1.0, amp=None, grit=2.5):
    """Голос зомби. pitch и amp - точки (время 0..1, значение), vowels - (время 0..1, [F1, F2, F3]).
    fry - сиплый хрип через период, rough - дрожание связок, size > 1 - крупнее глотка."""
    n = secs(length)
    u = np.arange(n) / n
    f0 = np.interp(u, *zip(*pitch))
    slow = np.interp(np.arange(n), np.arange(0, n + 700, 700), rng.standard_normal(len(np.arange(0, n + 700, 700))))
    phase = np.cumsum(f0 * (1 + rough * 0.13 * slow)) / SR
    cycle = phase.astype(int)
    gains = rng.normal(1, rough * 0.6, cycle[-1] + 2).clip(0.05, 2)
    gains[1::2] *= 1 - fry                      # каждый второй толчок слабее: октавой ниже
    gains[2::3] *= 1 - fry * 0.5
    p = phase - cycle
    open_ = 0.55
    flow = np.where(p < open_, np.sin(np.pi * p / open_) ** 2 * (p / open_), 0) * gains[cycle]
    source = np.diff(flow, prepend=0) * 30
    air = rng.standard_normal(n)
    source = source + air * (0.05 + 0.5 * flow) * breath
    # Форманты плывут: фильтр пересчитывается каждые 6 мс, состояние сохраняется.
    tv = [v[0] for v in vowels]
    step = 256
    out = np.zeros(n)
    widths = (90, 130, 190, 280)
    levels = (1.0, 0.75, 0.4, 0.22)
    states = [np.zeros(2) for _ in range(4)]
    for s in range(0, n, step):
        now = s / n
        fs = [np.interp(now, tv, [v[1][k] for v in vowels]) / size for k in range(3)] + [3500 / size]
        piece = source[s:s + step]
        for k in range(4):
            r = np.exp(-np.pi * widths[k] * 1.4 / SR)
            a = [1, -2 * r * np.cos(2 * np.pi * fs[k] / SR), r * r]
            y, states[k] = lfilter([(1 - r)], a, piece, zi=states[k])
            out[s:s + step] += y * levels[k] * (1 + k)
    env = np.interp(u, *zip(*(amp or [(0, 0), (0.12, 1), (0.6, 0.85), (1, 0)])))
    out = shape(out, lambda f: (np.clip(f, 200, 4000) / 200) ** 0.75) # сухая глотка: меньше груди, больше сипа
    out = drive(band(out * env, 110, 7500), grit)
    return fade(out, 0.005, 0.03)


def loudness(x):
    """Громкость самых громких 50 мс, дБ; низ и самый верх ослаблены примерно как в ухе."""
    y = shape(np.pad(x, 2000), lambda f: 1 / np.sqrt((1 + (150 / f) ** 2) * (1 + (f / 11000) ** 4)))
    w = min(secs(0.05), len(x))
    power = np.convolve(y * y, np.ones(w) / w, "same")
    return 10 * np.log10(power.max() + 1e-12)


def level(x, target, loop):
    """Привести к громкости target; пик не выше -1 дБ, у ударов вершина мягко срезается."""
    x = x - x.mean()
    if loop:
        y = shape(x, lambda f: 1 / np.sqrt((1 + (150 / f) ** 2) * (1 + (f / 11000) ** 4)))
        x = x * 10 ** (target / 20) / y.std()
    else:
        x = x * 10 ** ((target - loudness(x)) / 20)
    limit = 0.8                                      # запас: Vorbis поднимает пики на 1-2 дБ
    knee = 0.45
    over = np.abs(x) > knee
    x[over] = np.sign(x[over]) * (knee + (limit - knee) * np.tanh((np.abs(x[over]) - knee) / (limit - knee)))
    return x
