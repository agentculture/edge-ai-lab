#!/usr/bin/env python3
"""Equivalence sanity: compare a container-enhanced flac against the x86
reference flac for the same input clip. Prints sample-rate, duration, RMS
(each, and the dB delta) and waveform correlation on the overlapping span.
Exact equality is NOT expected (different BLAS kernels); closeness is.

Usage: compare_equiv.py <container.flac> <reference.flac>
"""
import sys

import numpy as np
import soundfile as sf


def main(a_path, b_path):
    a, sr_a = sf.read(a_path)
    b, sr_b = sf.read(b_path)
    print(f"A {a_path} sr={sr_a} frames={len(a)} dur_s={len(a)/sr_a:.3f} rms={np.sqrt(np.mean(a**2)):.6f}")
    print(f"B {b_path} sr={sr_b} frames={len(b)} dur_s={len(b)/sr_b:.3f} rms={np.sqrt(np.mean(b**2)):.6f}")
    print(f"sr_match={sr_a == sr_b} dur_match={abs(len(a)/sr_a - len(b)/sr_b) < 0.01}")
    db = 10 * np.log10(np.mean(a**2) / np.mean(b**2))
    print(f"rms_delta_dB={db:+.2f}")
    n = min(len(a), len(b))
    x, y = a[:n].astype(np.float64), b[:n].astype(np.float64)
    corr = np.corrcoef(x, y)[0, 1]
    print(f"overlap_samples={n} correlation={corr:.6f}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])