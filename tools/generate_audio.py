#!/usr/bin/env python3
"""Generate SIGNAL 112's procedural audio with the Python standard library.

Every sound is synthesized from scratch (sine partials, filtered noise and
envelopes) and written as mono 16-bit PCM WAV at 22050 Hz, so the project ships
no licensed audio assets. Amplitudes stay below 0.7 peak and one-shot sounds get
short fades, which keeps playback click-free. The two loop files are built to be
seamless: the siren's phase and the ambience's noise tail are continuous across
the loop point.

Usage:
    python tools/generate_audio.py [--seed 112] [--out audio]
"""

from __future__ import annotations

import argparse
import math
import random
import wave
from pathlib import Path

SAMPLE_RATE = 22050
MAX_PEAK = 0.7
DEFAULT_SEED = 112
REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = REPO_ROOT / "audio"


def _count(seconds: float) -> int:
    """Number of samples in a duration."""
    return int(round(seconds * SAMPLE_RATE))


def _fade(samples: list[float], fade_in: float = 0.005, fade_out: float = 0.01) -> list[float]:
    """Raised-cosine fade in/out (in seconds) so one-shots start and end at zero."""
    total = len(samples)
    fade_in_samples = min(_count(fade_in), total)
    fade_out_samples = min(_count(fade_out), total)
    for i in range(fade_in_samples):
        gain = 0.5 - 0.5 * math.cos(math.pi * i / max(fade_in_samples, 1))
        samples[i] *= gain
    for i in range(fade_out_samples):
        gain = 0.5 - 0.5 * math.cos(math.pi * i / max(fade_out_samples, 1))
        samples[total - 1 - i] *= gain
    return samples


def _normalize(samples: list[float], peak: float) -> list[float]:
    """Scale so the loudest sample sits at ``peak`` (never above MAX_PEAK)."""
    current = max((abs(sample) for sample in samples), default=0.0)
    if current <= 1e-9:
        return samples
    scale = min(peak, MAX_PEAK) / current
    return [sample * scale for sample in samples]


def _to_pcm16(samples: list[float]) -> bytes:
    """Convert floats to clamped little-endian 16-bit PCM."""
    frames = bytearray()
    for sample in samples:
        value = int(round(max(-MAX_PEAK, min(MAX_PEAK, sample)) * 32767))
        value = max(-32768, min(32767, value))
        frames += value.to_bytes(2, "little", signed=True)
    return bytes(frames)


def _write_wav(path: Path, samples: list[float]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SAMPLE_RATE)
        handle.writeframes(_to_pcm16(samples))


def synth_dispatch_beep() -> list[float]:
    """Two-tone radio dispatch beep (~0.6 s)."""
    out = [0.0] * _count(0.6)
    tones = ((0.02, 0.18, 880.0), (0.24, 0.18, 1174.66))
    for start, length, frequency in tones:
        first = _count(start)
        count = _count(length)
        for i in range(count):
            t = i / SAMPLE_RATE
            attack = min(1.0, t / 0.008)
            release = min(1.0, (length - t) / 0.03)
            envelope = min(attack, release)
            value = math.sin(2 * math.pi * frequency * t)
            value += 0.25 * math.sin(4 * math.pi * frequency * t)
            out[first + i] += value * envelope * 0.5
    _fade(out, 0.003, 0.01)
    return _normalize(out, 0.6)


def synth_radio_squelch(rng: random.Random) -> list[float]:
    """Short radio squelch / noise burst (~0.4 s)."""
    total = _count(0.4)
    out: list[float] = []
    low_pass = 0.0
    smoother = 0.0
    for i in range(total):
        t = i / SAMPLE_RATE
        white = rng.uniform(-1.0, 1.0)
        low_pass += 0.45 * (white - low_pass)
        smoother += 0.18 * (low_pass - smoother)
        band = low_pass - smoother
        envelope = math.exp(-t * 9.0)
        gate = 0.6 + 0.4 * math.sin(2 * math.pi * 23.0 * t)
        click = math.exp(-t * 120.0)
        out.append(band * envelope * gate + click * 0.35)
    _fade(out, 0.002, 0.03)
    return _normalize(out, 0.5)


def synth_siren_loop() -> list[float]:
    """Wailing siren, exactly 2 s, seamless.

    The instantaneous frequency is ``base + deviation * sin(2*pi*t/T)``. Its
    phase integral returns to the start after one loop because ``base * T`` is a
    whole number of cycles, so the last sample flows into the first one.
    """
    duration = 2.0
    total = _count(duration)
    base = 650.0
    deviation = 180.0
    out: list[float] = []
    for i in range(total):
        t = i / SAMPLE_RATE
        phase = 2 * math.pi * base * t
        phase += deviation * duration * (1.0 - math.cos(2 * math.pi * t / duration))
        amplitude = 0.85 + 0.15 * math.sin(2 * math.pi * 2.0 * t / duration - math.pi / 2)
        value = math.sin(phase)
        value += 0.22 * math.sin(2.0 * phase)
        value += 0.08 * math.sin(3.0 * phase)
        out.append(value * amplitude)
    return _normalize(out, 0.55)


def synth_alarm_chime() -> list[float]:
    """Three-note alarm chime with bell-like partials (~0.8 s)."""
    duration = 0.8
    total = _count(duration)
    out = [0.0] * total
    notes = ((0.0, 659.25), (0.16, 783.99), (0.32, 1046.5))
    partials = ((1.0, 1.0), (2.0, 0.35), (3.01, 0.12))
    for start, frequency in notes:
        first = _count(start)
        for i in range(total - first):
            t = i / SAMPLE_RATE
            envelope = min(1.0, t / 0.006) * math.exp(-t * 5.5)
            value = 0.0
            for ratio, amplitude in partials:
                value += amplitude * math.sin(2 * math.pi * frequency * ratio * t)
            out[first + i] += value * envelope
    _fade(out, 0.002, 0.04)
    return _normalize(out, 0.6)


def _tone_sequence(duration: float, notes: list[tuple[float, float, float]], partial: float = 0.2) -> list[float]:
    """Pluck-like note sequence: (start, length, frequency) with a soft decay."""
    out = [0.0] * _count(duration)
    for start, length, frequency in notes:
        first = _count(start)
        count = min(_count(length), len(out) - first)
        for i in range(count):
            t = i / SAMPLE_RATE
            attack = min(1.0, t / 0.006)
            release = min(1.0, (length - t) / 0.04)
            envelope = min(attack, release) * math.exp(-t * 2.2)
            value = math.sin(2 * math.pi * frequency * t)
            value += partial * math.sin(4 * math.pi * frequency * t)
            out[first + i] += value * envelope
    _fade(out, 0.002, 0.02)
    return out


def synth_call_alert() -> list[float]:
    """Urgent two-pulse incoming-call alert (~0.9 s)."""
    notes = ((0.0, 0.16, 740.0), (0.18, 0.16, 987.77), (0.44, 0.16, 740.0), (0.62, 0.16, 987.77))
    return _normalize(_tone_sequence(0.9, notes, 0.25), 0.6)


def synth_unit_arrived() -> list[float]:
    """Short rising confirmation when a unit reaches the scene (~0.35 s)."""
    return _normalize(_tone_sequence(0.35, ((0.0, 0.1, 659.25), (0.12, 0.16, 880.0)), 0.15), 0.45)


def synth_action_success() -> list[float]:
    """Ascending three-note success motif (~0.5 s)."""
    return _normalize(_tone_sequence(0.5, ((0.0, 0.1, 523.25), (0.1, 0.1, 659.25), (0.2, 0.2, 783.99)), 0.2), 0.45)


def synth_action_fail() -> list[float]:
    """Descending muted buzz for a rejected order (~0.4 s)."""
    return _normalize(_tone_sequence(0.4, ((0.0, 0.12, 311.13), (0.12, 0.2, 233.08)), 0.3), 0.4)


def synth_call_resolved() -> list[float]:
    """Warm major arpeggio for a resolved call (~1 s)."""
    notes = ((0.0, 0.2, 523.25), (0.15, 0.2, 659.25), (0.3, 0.2, 783.99), (0.45, 0.5, 1046.5))
    return _normalize(_tone_sequence(1.0, notes, 0.2), 0.5)


def synth_call_failed() -> list[float]:
    """Low descending phrase for a failed call (~0.9 s)."""
    notes = ((0.0, 0.25, 392.0), (0.22, 0.25, 311.13), (0.44, 0.4, 207.65))
    return _normalize(_tone_sequence(0.9, notes, 0.3), 0.45)


def synth_hospital_arrival() -> list[float]:
    """Warm two-note bell when a casualty reaches hospital (~0.75 s)."""
    total = _count(0.75)
    out = [0.0] * total
    notes = ((0.0, 880.0), (0.22, 1318.51))
    partials = ((1.0, 1.0), (2.0, 0.25), (3.01, 0.08))
    for start, frequency in notes:
        first = _count(start)
        for i in range(total - first):
            t = i / SAMPLE_RATE
            envelope = min(1.0, t / 0.008) * math.exp(-t * 4.2)
            value = 0.0
            for ratio, amplitude in partials:
                value += amplitude * math.sin(2 * math.pi * frequency * ratio * t)
            out[first + i] += value * envelope
    _fade(out, 0.002, 0.06)
    return _normalize(out, 0.5)


def synth_city_ambience(rng: random.Random) -> list[float]:
    """Soft city bed: filtered brown noise plus a faint low hum (~4 s, seamless).

    A tail of extra noise is crossfaded into the head of the buffer, so the end
    of the loop flows into its beginning without a click. The hum frequencies
    complete whole cycles in 4 s (55 Hz * 4 s = 220 cycles), which keeps them
    seamless too.
    """
    duration = 4.0
    crossfade = 0.5
    total = _count(duration)
    extra = _count(crossfade)
    raw: list[float] = []
    brown = 0.0
    low_pass = 0.0
    for _ in range(total + extra):
        white = rng.uniform(-1.0, 1.0)
        brown = brown * 0.996 + white * 0.04
        low_pass += 0.08 * (brown - low_pass)
        raw.append(low_pass)

    out = raw[:total]
    for i in range(extra):
        mix = i / extra
        out[i] = raw[i] * mix + raw[total + i] * (1.0 - mix)

    mean = sum(out) / len(out)
    for i in range(total):
        t = i / SAMPLE_RATE
        hum = 0.05 * math.sin(2 * math.pi * 55.0 * t)
        hum += 0.02 * math.sin(2 * math.pi * 110.0 * t)
        out[i] = out[i] - mean + hum
    return _normalize(out, 0.3)


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate SIGNAL 112's WAV assets.")
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED, help="noise seed (default 112)")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="output directory (default audio/)")
    args = parser.parse_args()

    rng = random.Random(args.seed)
    sounds: list[tuple[str, list[float]]] = [
        ("sfx/dispatch_beep.wav", synth_dispatch_beep()),
        ("sfx/radio_squelch.wav", synth_radio_squelch(rng)),
        ("sfx/siren_loop.wav", synth_siren_loop()),
        ("sfx/alarm_chime.wav", synth_alarm_chime()),
        ("ambience/city_ambience.wav", synth_city_ambience(rng)),
        # Appended after the rng-driven sounds so regenerating keeps the
        # original assets byte-identical.
        ("sfx/call_alert.wav", synth_call_alert()),
        ("sfx/unit_arrived.wav", synth_unit_arrived()),
        ("sfx/action_success.wav", synth_action_success()),
        ("sfx/action_fail.wav", synth_action_fail()),
        ("sfx/call_resolved.wav", synth_call_resolved()),
        ("sfx/call_failed.wav", synth_call_failed()),
        ("sfx/hospital_arrival.wav", synth_hospital_arrival()),
    ]
    for relative, samples in sounds:
        path = args.out / relative
        _write_wav(path, samples)
        duration = len(samples) / SAMPLE_RATE
        print(f"{relative:32s} {duration:5.2f} s  {path.stat().st_size:7d} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
