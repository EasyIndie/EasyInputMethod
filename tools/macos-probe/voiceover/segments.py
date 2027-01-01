"""Ordered comparisons between pauses in 48 kHz VoiceOver output."""
import numpy as np

from check import LEVEL, RATE, score


def boundaries(audio):
    active = np.flatnonzero(np.abs(audio) >= LEVEL)
    if not active.size:
        return []
    cuts = np.flatnonzero(np.diff(active) > RATE * 45 // 1000) + 1
    return [(int(part[0]), int(part[-1]) + 1) for part in np.split(active, cuts)]


def compare(label, ref, sample):
    left, right = boundaries(ref), boundaries(sample)
    limit = RATE * 0.15
    ok = bool(left) and len(left) == len(right) and abs(len(ref) - len(sample)) <= limit
    for i, ((a, b), (c, d)) in enumerate(zip(left, right), 1):
        corr = score(ref[a:b], sample[c:d])
        if not (corr >= 0.95 and abs((b-a) - (d-c)) <= limit):
            ok = False
            print(f"{label} 差异段 {i} corr={corr:.5f}")
    print(f"{label} 分段={ok} 数量={len(left)}/{len(right)} 采样边界={left}/{right}")
    return ok
