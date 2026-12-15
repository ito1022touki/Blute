"""Makes every sound and music track of Blüte from numbers alone (no samples),
so the game's audio has no outside licence. Run: python3 tools/make_sounds.py
Writes assets/audio/*.ogg (needs numpy, scipy and ffmpeg)."""
import os, subprocess, tempfile
import numpy as np
from scipy.signal import lfilter, butter, sosfilt
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
rng = np.random.default_rng(1022)

def t_(d): return np.arange(int(d * SR)) / SR
def env(n, a, d):  # attack seconds, exp decay time
    t = np.arange(n) / SR
    e = np.exp(-t / max(d, 1e-4))
    at = int(a * SR)
    if at > 0: e[:at] *= np.linspace(0, 1, at)
    return e
def lp(x, f, o=2): return sosfilt(butter(o, f, "low", fs=SR, output="sos"), x)
def hp(x, f, o=2): return sosfilt(butter(o, f, "high", fs=SR, output="sos"), x)
def bp(x, lo, hi, o=2): return sosfilt(butter(o, [lo, hi], "band", fs=SR, output="sos"), x)
def noise(d): return rng.standard_normal(int(d * SR))
def norm(x, peak=0.89):
    m = np.max(np.abs(x)) or 1.0
    return x / m * peak
def mix(dst, src, at, gain=1.0):
    i = int(at * SR); j = min(len(dst), i + len(src))
    if j > i: dst[i:j] += src[: j - i] * gain

def pluck(freq, dur=2.5, bright=0.5, decay=0.996):
    """Karplus-Strong string: a lyre or kithara note."""
    N = max(2, int(SR / freq))
    burst = lp(noise(N / SR + 0.001), 1500 + 6000 * bright)[:N]
    x = np.zeros(int(dur * SR)); x[:N] = burst
    a = np.zeros(N + 2); a[0] = 1; a[N] = -0.5 * decay; a[N + 1] = -0.5 * decay
    y = lfilter([1.0], a, x)
    y *= np.minimum(1, np.linspace(8, 0, len(y)))  # fade the very end
    return y

def drum(freq=70, dur=0.9, slap=0.3, decay=0.28):
    t = t_(dur)
    f = freq * (1 + 0.8 * np.exp(-t / 0.03))
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(len(t), 0.002, decay)
    sl = bp(noise(dur), 900, 4000) * env(len(t), 0.0005, 0.025) * slap
    return body + sl

def bell(freq, dur=3.0, bright=1.0):
    t = t_(dur); y = np.zeros(len(t))
    for r, g, d in [(1, 1, 1.4), (2.0, .5, .9), (2.76, .45, .7), (5.4, .25 * bright, .35), (8.93, .12 * bright, .2)]:
        y += g * np.sin(2 * np.pi * freq * r * t) * env(len(t), 0.002, d * dur / 3)
    return y

def horn(freq, dur=1.6, vib=5.0):
    t = t_(dur)
    f = freq * (1 + 0.006 * np.sin(2 * np.pi * vib * t) * np.minimum(1, t / 0.4))
    ph = 2 * np.pi * np.cumsum(f) / SR
    y = sum(np.sin(k * ph) / k ** 1.1 for k in range(1, 12))
    e = np.minimum(1, t / 0.12) * np.minimum(1, (dur - t) / 0.35)
    return lp(y * e, 2400)

def drone(freq, dur):
    t = t_(dur)
    y = (np.sin(2 * np.pi * freq * t) + .5 * np.sin(2 * np.pi * freq * 1.5 * t + 1)
         + .25 * np.sin(2 * np.pi * freq * 2 * t + 2) + .15 * np.sin(2 * np.pi * freq * 3.003 * t))
    y *= 0.75 + 0.25 * np.sin(2 * np.pi * t / 7.0)
    breath = lp(noise(dur), 500) * 0.15
    return lp(y + breath, 1200)

def save(name, x, q=4):
    os.makedirs(OUT, exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        wavfile.write(f.name, SR, (np.clip(x, -1, 1) * 32767).astype(np.int16))
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", f.name, "-c:a", "libvorbis", "-q:a", str(q),
                        os.path.join(OUT, name + ".ogg")], check=True)
    os.unlink(f.name)

# ---- short effects -----------------------------------------------------------
def sfx():
    # click: a small wooden tap
    d = 0.12; t = t_(d)
    y = (np.sin(2 * np.pi * 820 * t) + .5 * np.sin(2 * np.pi * 1730 * t)) * env(len(t), 0.0005, 0.018)
    y += bp(noise(d), 1500, 6000) * env(len(t), 0, 0.004) * .6
    save("click", norm(y, .6))
    # open: a scroll unrolls (paper rustle)
    d = 0.5; t = t_(d); y = hp(noise(d), 1800) * (np.abs(np.sin(np.pi * t / d)) ** 1.5)
    crack = np.zeros(len(t))
    for k in range(14): mix(crack, hp(noise(.01), 3000) * env(int(.01 * SR), 0, .002), rng.uniform(0, d - .02), rng.uniform(.5, 1))
    save("scroll", norm(lp(y * .5 + crack, 9000), .45))
    # turn: a low temple gong and a soft lyre answer
    y = np.zeros(int(2.6 * SR))
    mix(y, bell(98, 2.6, .5), 0, 1.0); mix(y, pluck(293.7, 1.8, .4), .18, .5); mix(y, pluck(440, 1.6, .4), .32, .35)
    save("turn", norm(lp(y, 5000), .7))
    # alert: two small bells
    y = np.zeros(int(1.6 * SR)); mix(y, bell(1046, 1.4), 0); mix(y, bell(1318, 1.4), .11, .8)
    save("alert", norm(y, .5))
    # event: a horn call for a great event
    y = np.zeros(int(2.4 * SR)); mix(y, horn(220, .5), 0); mix(y, horn(293.7, .5), .45); mix(y, horn(329.6, 1.4), .9)
    save("event", norm(y, .7))
    # war: two drum strokes and a low horn
    y = np.zeros(int(2.8 * SR))
    for k, at in enumerate([0, .38, .76]): mix(y, drum(62, .9, .4), at, 1 if k != 1 else .7)
    mix(y, horn(110, 1.8, 4), .9, .9)
    save("war", norm(y, .85))
    # peace: a rising lyre arpeggio
    y = np.zeros(int(2.6 * SR))
    for k, f in enumerate([293.7, 349.2, 440, 587.3]): mix(y, pluck(f, 2.0, .5), k * .14, 1 - k * .1)
    save("peace", norm(y, .6))
    # fame: an ambition fulfilled (bells and lyre)
    y = np.zeros(int(2.4 * SR))
    for k, f in enumerate([587.3, 740, 880]): mix(y, bell(f, 1.8), k * .12, .7)
    mix(y, pluck(293.7, 2, .6), 0, .6)
    save("fame", norm(y, .6))
    # build: hammer on stone, twice
    y = np.zeros(int(.7 * SR))
    for at in (0, .22):
        n = int(.2 * SR); t = np.arange(n) / SR
        h = (np.sin(2 * np.pi * 1900 * t) * .6 + np.sin(2 * np.pi * 3100 * t) * .3) * env(n, 0, .03) + bp(noise(.2), 2000, 7000) * env(n, 0, .01)
        mix(y, h, at)
    save("build", norm(y, .55))
    # recruit: footsteps and a short drum roll
    y = np.zeros(int(1.0 * SR))
    for k in range(6): mix(y, drum(90, .3, .7, .07), k * .11, .5 + .1 * (k % 2))
    save("recruit", norm(y, .6))
    # clash: bronze on bronze
    for v in range(3):
        d = .6; t = t_(d); y = np.zeros(len(t))
        for f in rng.uniform(1800, 5200, 6): y += np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) * env(len(t), 0, rng.uniform(.04, .16))
        y += bp(noise(d), 2000, 9000) * env(len(t), 0, .05) * 2
        y += drum(120, d, .2, .05) * .6
        save(f"clash{v + 1}", norm(y, .6))
    # arrows: a volley whooshes over
    d = 1.0; t = t_(d); y = np.zeros(len(t))
    for k in range(9):
        n = int(.5 * SR); tt = np.arange(n) / SR
        w = bp(noise(.5), 700 + 200 * k % 5, 3800) * np.sin(np.pi * tt / .5) ** 2
        mix(y, w, rng.uniform(0, .45), rng.uniform(.4, 1))
    save("arrows", norm(y, .5))
    # charge: horses and shouting (low rumble with hoof beats)
    d = 1.6; t = t_(d); y = lp(noise(d), 180) * np.minimum(1, t / .4) * 1.5
    for k in range(int(d / .085)): mix(y, drum(55 + rng.uniform(-8, 8), .15, .3, .03), k * .085 + rng.uniform(0, .02), rng.uniform(.3, .7))
    save("charge", norm(y, .7))
    # win and loss after a battle
    y = np.zeros(int(2.6 * SR)); mix(y, horn(293.7, .45), 0); mix(y, horn(370, .45), .4); mix(y, horn(440, 1.5), .8)
    for k, f in enumerate([587.3, 740, 880]): mix(y, pluck(f, 1.6, .6), .8 + k * .1, .4)
    save("win", norm(y, .75))
    y = np.zeros(int(2.6 * SR)); mix(y, horn(220, .7), 0); mix(y, horn(207.7, .7), .6); mix(y, horn(164.8, 1.5), 1.2)
    save("loss", norm(lp(y, 1400), .7))

def hit_sfx():
    """Short sounds for one blow on the map. A generator of its own, so adding
    these left every older sound exactly as it was."""
    global rng
    keep = rng
    rng = np.random.default_rng(1215)
    # thud: arrows and sling stones landing on shields and earth
    d = .45; y = np.zeros(int(d * SR))
    for k in range(7):
        n = int(.12 * SR); tt = np.arange(n) / SR
        h = drum(rng.uniform(140, 260), .12, .9, .018) * .7 + bp(noise(.12), 1200, 5000) * env(n, 0, .006) * .8
        mix(y, h, .02 + k * .045 + rng.uniform(0, .02), rng.uniform(.45, 1))
    save("thud", norm(lp(y, 7000), .6))
    # hooves: a short burst of galloping as horsemen set off
    d = .5; t = t_(d); y = lp(noise(d), 160) * np.minimum(1, t / .08) * np.minimum(1, (d - t) / .15) * .8
    for k in range(6): mix(y, drum(60 + rng.uniform(-6, 6), .14, .45, .028), k * .07 + rng.uniform(0, .015), rng.uniform(.5, .9))
    save("hooves", norm(y, .65))
    # crash: a siege stone or a ram strikes timber and stone
    d = .8; t = t_(d); y = drum(48, d, .6, .22) * 1.2
    y += lp(noise(d), 900) * env(len(t), .002, .12) * 1.2
    for k in range(10): mix(y, bp(noise(.05), 1500, 6000) * env(int(.05 * SR), 0, .01), .05 + rng.uniform(0, .4), rng.uniform(.2, .6))
    save("crash", norm(y, .75))
    # fall: a unit breaks: a dull body fall and a clatter of bronze
    d = .7; t = t_(d); y = drum(70, d, .3, .12) * .9
    for k in range(5): mix(y, np.sin(2 * np.pi * rng.uniform(2200, 4200) * t_(.12)) * env(int(.12 * SR), 0, .03), .08 + k * .06 + rng.uniform(0, .03), rng.uniform(.2, .45))
    save("fall", norm(lp(y, 6000), .6))
    # march: a few feet on dry earth and the jingle of kit
    d = .6; y = np.zeros(int(d * SR))
    for k in range(4):
        n = int(.1 * SR)
        st = lp(noise(.1), 700) * env(n, .004, .03) + drum(85, .1, .5, .02) * .4
        mix(y, st, .02 + k * .14 + rng.uniform(0, .015), rng.uniform(.6, 1))
        mix(y, np.sin(2 * np.pi * rng.uniform(2600, 3600) * t_(.06)) * env(int(.06 * SR), 0, .015), .04 + k * .14, .15)
    save("march", norm(y, .55))
    rng = keep

def moment_sfx():
    """Stings for the rare big moments (a war, a fallen capital, a wonder). A
    generator of its own, so every older sound stays exactly as it was."""
    global rng
    keep = rng
    rng = np.random.default_rng(1216)
    # sting_war: three great war drums under a low horn call
    d = 2.6; y = np.zeros(int(d * SR))
    for k, at in enumerate([0.0, 0.42, 0.84]):
        mix(y, drum(52 - k * 3, 1.1, .5, .34), at, 1.0 - k * .08)
        mix(y, lp(noise(.6), 300) * env(int(.6 * SR), .002, .09), at, .5)
    mix(y, horn(98.0, 1.7, 4) * .55 + horn(146.83, 1.7, 4) * .3, .78)
    save("sting_war", norm(lp(y, 5000), .8))
    # sting_glory: a rising horn fanfare and a bright bell over it
    d = 2.6; y = np.zeros(int(d * SR))
    for k, f in enumerate([196.0, 246.94, 293.66]):
        mix(y, horn(f, 1.9 - k * .25, 5) * .45, k * .16)
    mix(y, bell(587.33, 2.2, .7) * .35, .5)
    mix(y, drum(70, .9, .3, .25) * .6, 0.0)
    save("sting_glory", norm(y, .8))
    # sting_doom: a struck gong, slow and dark, with a rumble under it
    d = 3.0; t = t_(d); y = np.zeros(len(t))
    for r, g, dd in [(1, 1, 2.2), (1.47, .5, 1.6), (2.09, .45, 1.2), (2.56, .3, .9), (3.98, .18, .5)]:
        y += g * np.sin(2 * np.pi * 61.0 * r * t * (1 + .004 * np.exp(-t / .5))) * env(len(t), .004, dd)
    y += lp(noise(d), 120) * env(len(t), .05, .9) * .6
    save("sting_doom", norm(lp(y, 3500), .8))
    rng = keep

# ---- music ---------------------------------------------------------------------
def scale_freqs(root, steps, octaves=3):
    out = []
    for o in range(octaves):
        for s in steps: out.append(root * 2 ** (o + s / 12))
    return out

def loop_track(name, length, build, bed, q=3):
    """Notes ring past the loop point, so their tails are wrapped onto the start.
    The held drone (bed) is cross-faded instead, so it never plays twice."""
    tail = 4.0
    y = np.zeros(int((length + tail) * SR))
    build(y)
    n = int(length * SR)
    body = y[:n].copy(); body[: len(y) - n] += y[n:]
    b = bed(length + tail); m = int(tail * SR)
    fade = np.sin(np.linspace(0, np.pi / 2, m))
    under = b[:n].copy(); under[:m] = b[:m] * fade + b[n:n + m] * np.cos(np.linspace(0, np.pi / 2, m))
    save(name, norm(body + under, .6), q)

def peace_track(y):
    # D dorian, 66 bpm, lyre melody over a drone and a slow arpeggio
    beat = 60 / 66; L = len(y) / SR - 4
    sc = scale_freqs(146.83, [0, 2, 3, 5, 7, 9, 10], 3)
    chords = [[0, 4, 7], [3, 7, 10], [5, 9, 12], [4, 7, 11]]
    bars = int(round(L / (beat * 4)))
    for b in range(bars):
        ch = chords[(b // 2) % 4]
        for k in range(4):
            mix(y, pluck(sc[ch[k % 3]], 2.4, .35), b * beat * 4 + k * beat, .32)
    i = 7; t = 0.0
    while t < L - 1:
        dur = rng.choice([1, 1, 2, 2, 3, .5, .5]) * beat
        if rng.random() < .18: t += dur; continue
        i = int(np.clip(i + rng.choice([-2, -1, -1, 0, 1, 1, 2, 3, -3]), 5, 18))
        mix(y, pluck(sc[i], 3, .55), t, .55)
        t += dur

def war_track(y):
    # E phrygian, 92 bpm, frame drums, low drone, ostinato and horn calls
    beat = 60 / 92; L = len(y) / SR - 4
    sc = scale_freqs(164.81, [0, 1, 3, 5, 7, 8, 10], 3)
    pattern = [(0, 1.0, 62), (1, .45, 140), (1.5, .45, 140), (2, .8, 70), (3, .45, 140), (3.5, .3, 140)]
    bars = int(round(L / (beat * 4)))
    for b in range(bars):
        for pos, g, f in pattern:
            mix(y, drum(f, .7, .5 if f > 100 else .25, .2 if f < 100 else .08), (b * 4 + pos) * beat, g * .55)
        ost = [0, 1, 0, 3] if (b // 4) % 2 == 0 else [0, 1, 3, 5]
        for k, s in enumerate(ost):
            mix(y, pluck(sc[s], 1.2, .6), (b * 4 + k) * beat, .3)
        if b % 8 == 4:
            mix(y, horn(164.81, beat * 3, 4) * .22, b * 4 * beat)
            mix(y, horn(174.61, beat * 1.5, 4) * .22, (b * 4 + 3) * beat)
        if b % 8 == 6:
            mix(y, horn(123.47, beat * 4, 4) * .2, b * 4 * beat)

if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["hits"]:
        hit_sfx(); print("hit sounds written"); sys.exit(0)
    if sys.argv[1:] == ["moments"]:
        moment_sfx(); print("moment stings written"); sys.exit(0)
    sfx()
    hit_sfx()
    moment_sfx()
    beat = 60 / 66; loop_track("music_peace", round(48 * 4 * beat, 3), peace_track, lambda d: drone(73.42, d) * .22)
    beat = 60 / 92; loop_track("music_war", round(48 * 4 * beat, 3), war_track, lambda d: drone(82.41, d) * .28)
    print("written to", os.path.abspath(OUT))
