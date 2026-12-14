"""Forma. Short resonant ceramic attacks, paired intervals and felt stops. CC0."""
import math
import random
import struct
import sys
import wave
from pathlib import Path

rate = 48000
# duration, note, second note, delay, relative level, friction
events = {
    "open":    (154, 392, 587, 42, .69, .14),
    "close":   (104, 440, 294, 28, .53, .16),
    "switch":  (89, 523, 784, 23, .56, .12),
    "contact": (68, 440, 0, 0, .55, .28),
    "confirm": (172, 523, 784, 55, .83, .11),
    "cancel":  (106, 392, 262, 32, .51, .21),
    "launch":  (195, 392, 784, 63, .85, .12),
    "notice":  (198, 659, 988, 68, .75, .08),
    "tick":    (33, 387, 0, 0, .21, .29),
    "settle":  (79, 330, 494, 22, .42, .24),
    "micTick": (34, 247, 0, 0, .20, .34),
    "micEnd":  (86, 220, 330, 24, .45, .29),
    "uiTick":  (35, 698, 0, 0, .18, .16),
    "uiEnd":   (86, 587, 880, 22, .40, .12),
    "snap":    (100, 440, 330, 32, .7, .26),
    "short":   (78, 349, 392, 29, .6, .29),
    "near":    (115, 330, 440, 44, .64, .25),
    "space":   (134, 294, 440, 51, .66, .22),
    "far":     (177, 262, 523, 65, .71, .17),
    "back":    (177, 523, 262, 65, .71, .17),
}


def strike(t, hz, duration):
    if t < 0 or not hz:
        return 0
    phase = 2 * math.pi * hz * (t + .0007 * (1 - math.exp(-190*t)))
    u = t / duration
    return (1 - math.exp(-1150*t)) * (
        math.sin(phase) * math.exp(-4.3*u)
        + .29 * math.sin(phase * 2.71) * math.exp(-8*u)
        + .11 * math.sin(phase * 4.12) * math.exp(-14*u))


def render(name, ms, f0, f1, delay, level, noise):
    rng = random.Random(name)
    result = []
    memory = 0
    for i in range(ms*48):
        t = i / rate
        u = t * 1000 / ms
        memory += .29 * (rng.uniform(-1, 1) - memory)
        first = strike(t, f0, ms/1000)
        second = strike(t-delay/1000, f1, (ms-delay)/1000)
        breath = noise * memory * (math.exp(-t*190) + .36 * math.sin(math.pi*u)**2)
        y = first + .78 * second + breath
        result.append(y * min(1, i / 18, (ms*48-1-i) / 290))
    gain = min(11200 / max(map(abs, result)), 121000*level / math.sqrt(sum(x*x for x in result)))
    return struct.pack('<%dh' % len(result), *(round(x*gain) for x in result))


if __name__ == "__main__":
    dest = Path(sys.argv[1])
    dest.mkdir(exist_ok=True, parents=True)
    for name, spec in events.items():
        with wave.open(str(dest / (name + '.wav')), 'wb') as file:
            file.setparams((1, 2, rate, 0, 'NONE', ''))
            file.writeframes(render(name, *spec))
