"""Ordered comparisons between pauses in 48 kHz VoiceOver output."""
import numpy as np

from check import LEVEL, RATE, score


def boundaries(audio, gap_ms=45):
    active = np.flatnonzero(np.abs(audio) >= LEVEL)
    if not active.size:
        return []
    cuts = np.flatnonzero(np.diff(active) > RATE * gap_ms // 1000) + 1
    return [(int(part[0]), int(part[-1]) + 1) for part in np.split(active, cuts)]


def refine_first(x, y):
    left, right = boundaries(x, 5), boundaries(y, 5)
    n = min(len(x), len(y), RATE // 10)
    print(f"首尾100ms {score(x[:n], y[:n]):.4f}/{score(x[-n:], y[-n:]):.4f} "
          f"细分 {len(left)}/{len(right)}")
    if len(left) < 2 or len(left) != len(right):
        return False
    return all(abs((b-a) - (d-c)) <= RATE * 0.15 and score(x[a:b], y[c:d]) >= 0.95
               for (a, b), (c, d) in zip(left, right))


def compare(label, ref, sample):
    left, right = boundaries(ref), boundaries(sample)
    limit = RATE * 0.15
    ok = bool(left) and len(left) == len(right) and abs(len(ref) - len(sample)) <= limit
    original = ok
    for i, ((a, b), (c, d)) in enumerate(zip(left, right), 1):
        corr = score(ref[a:b], sample[c:d])
        if not (corr >= 0.95 and abs((b-a) - (d-c)) <= limit):
            original = False
            if i != 1 or abs((b-a) - (d-c)) > limit or not refine_first(ref[a:b], sample[c:d]):
                ok = False
            print(f"{label} 差异段 {i} corr={corr:.5f}")
    print(f"{label} 原分段={original} 分段={ok} 数量={len(left)}/{len(right)} 采样边界={left}/{right}")
    return ok
