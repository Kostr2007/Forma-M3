#!/usr/bin/env python3
"""Build Forma's offline browser sample pack from the bundled CC0 stems."""
from base64 import b64encode
from hashlib import sha256
from pathlib import Path
import argparse
import math
import struct
import wave

ROOT = Path(__file__).resolve().parents[2]
SOURCES = Path(__file__).with_name('sources')
MODULE = ROOT / 'prototype/workspace-sound.js'
RATE = 24000
START, END = '  // BEGIN GENERATED CUES\n', '  // END GENERATED CUES\n'
STEMS = {
    'finger-tap': '63302279bd23a2e7b1525f981a452c2fe74a25d4e02dc905d2e9af42f980c46f',
    'cabinet-slide': '2e26d51b44b83cd0c3c2bb20d9fe5f9a5937b0719ea02b35ed5663fe89292c67',
    'cabinet-stop': '166df26e89d163307d13034229b986a867d903f235ebeb661c2ffe27923377da',
    'pen-slide': 'f7ef39ae814862f654a936572728a4eadbc11a436183154b33297a034aa59492',
}
# (stem, target offset, source offset, used duration, rate, fade-in,
# fade-out, highpass Hz, lowpass Hz, normalized layer peak)
RECIPES = {
    'panel': (.152, .087, [
        ('finger-tap', 0, 0, .112, 1.06, .005, .045, 120, 3300, .78),
        ('cabinet-slide', .010, .015, .110, 1.14, .024, .058, 240, 2800, .31),
        ('finger-tap', .018, .010, .127, .64, .011, .074, 100, 1050, .28),
    ]),
    'snap': (.133, .116, [
        ('finger-tap', 0, .002, .078, 1.26, .004, .032, 280, 4900, .46),
        ('cabinet-stop', .016, .002, .112, 1.09, .004, .055, 110, 4200, 1),
        ('cabinet-stop', .022, .013, .108, .75, .010, .059, 85, 1400, .40),
    ]),
    'space': (.254, .101, [
        ('pen-slide', 0, .035, .210, .98, .032, .086, 280, 4800, .67),
        ('cabinet-slide', .008, .015, .235, 1.25, .037, .092, 175, 3200, .38),
        ('finger-tap', .112, .005, .121, .79, .009, .060, 115, 2300, .46),
        ('pen-slide', .133, .149, .120, 1.43, .021, .055, 690, 4800, .15),
    ]),
}


def read_stem(name):
    file = SOURCES / (name + '.wav')
    if sha256(file.read_bytes()).hexdigest() != STEMS[name]:
        raise ValueError(f'Unrecognized source: {file.name}; check provenance and update checksum.')
    with wave.open(str(file), 'rb') as wav:
        if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, RATE):
            raise ValueError(f'Unexpected format: {file.name}')
        return [s[0] / 32768 for s in struct.iter_unpack('<h', wav.readframes(wav.getnframes()))]


def ease(t):
    return .5 - .5 * math.cos(math.pi * max(0, min(1, t)))


def peak(samples):
    return max(map(abs, samples))


def layer(source, start, duration, rate, fade_in, fade_out, highpass, lowpass):
    layer = []
    ah = 1 - math.exp(-2 * math.pi * highpass / RATE)
    al = 1 - math.exp(-2 * math.pi * lowpass / RATE)
    low = high = 0
    for i in range(round(duration * RATE)):
        pos = start * RATE + i * rate
        j = int(pos)
        x = source[j] + (source[j+1] - source[j]) * (pos-j) if j+1 < len(source) else 0
        low += ah * (x-low)
        high += al * (x-low-high)
        t = i / RATE
        layer.append(high * ease(t / fade_in) * ease((duration-t) / fade_out))
    return layer


def render():
    stems = {n: read_stem(n) for n in STEMS}
    packs = {}
    for cue, (duration, target, recipe) in RECIPES.items():
        samples = [0.] * round(duration * RATE)
        for name, offset, start, dur, speed, fin, fout, hp, lp, level in recipe:
            part = layer(stems[name], start, dur, speed, fin, fout, hp, lp)
            amplitude = level / peak(part)
            j = round(offset * RATE)
            if j + len(part) > len(samples):
                raise ValueError(f'Layer exceeds {cue} duration')
            for i, x in enumerate(part, j):
                samples[i] += x * amplitude
        dc = sum(samples) / len(samples)
        for i in range(len(samples)):
            samples[i] = (samples[i]-dc)*ease(i/(.003*RATE))*ease((len(samples)-1-i)/(.012*RATE))
        scale = target/peak(samples)
        pcm = struct.pack('<' + 'h'*len(samples), *(round(x*scale*32767) for x in samples))
        packs[cue] = pcm
    return packs


def js_block(packs):
    lines = [START, '  const RATE = 24000;\n', '  const CUES = Object.freeze({\n']
    for name, pcm in packs.items():
        encoded = b64encode(pcm).decode('ascii')
        parts = [encoded[i:i+100] for i in range(0, len(encoded), 100)]
        lines.append('    ' + name + ':\n      ' + ' +\n      '.join(map(repr, parts)) + ',\n')
    return ''.join(lines) + '  });\n' + END


def audition(packs, path):
    with wave.open(str(path), 'wb') as out:
        out.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
        serial = bytearray(round(RATE*3.5)*2)
        for offset, cue in zip((.25, 1.20, 2.25), ('panel','snap','space')):
            i = round(offset*RATE)*2
            serial[i:i+len(packs[cue])] = packs[cue]
        out.writeframes(serial)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument('--write', action='store_true', help='regenerate the JS asset data')
    action.add_argument('--check', action='store_true', help='fail if bundled cues differ')
    parser.add_argument('--audition', type=Path, help='optional 3.5 s PCM WAV')
    args = parser.parse_args()
    packs = render()
    before = MODULE.read_text()
    prefix, block = before.split(START)
    _, suffix = block.split(END)
    expected = prefix + js_block(packs) + suffix
    if args.check and before != expected:
        parser.exit(1, 'Generated pack is stale: rerun with --write.\n')
    if args.write:
        MODULE.write_text(expected)
    if args.audition:
        audition(packs, args.audition)
    print(f'{len(packs)} cues, {sum(map(len,packs.values()))} PCM bytes at {RATE} Hz')


if __name__ == '__main__':
    main()
