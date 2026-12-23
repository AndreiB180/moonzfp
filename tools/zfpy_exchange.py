#!/usr/bin/env python3
"""Exchanges compressed arrays between zfpy and this library.

  zfpy_exchange.py make CASES > from_zfpy.txt     zfpy compresses random arrays
  moon run examples/exchange from_zfpy.txt from_moonbit.txt
                                                  this library reads them, checks the
                                                  values and compresses the same arrays
  zfpy_exchange.py check from_zfpy.txt from_moonbit.txt
                                                  zfpy reads those

  zfpy_exchange.py samples > conformance/zfpy_samples.mbt
                                                  the small fixed set used by the tests

Needs numpy and zfpy 1.0.1. A line of from_zfpy.txt holds, separated by spaces: the
number of the case, the element type, the shape with x first, the mode, its
parameter, the elements as hexadecimal words, the stream without and with header,
and a hash of the elements that zfpy decompresses. A line of from_moonbit.txt holds
the number of the case and the two streams.
"""
import sys

import numpy as np
import zfpy

TYPES = {"int32": np.int32, "int64": np.int64, "float32": np.float32, "float64": np.float64}


def words(array):
    """The elements as unsigned integers, x varying fastest."""
    return np.ascontiguousarray(array).reshape(-1).view(f"u{array.itemsize}")


def digest(array):
    h = 14695981039346656037
    for word in words(array).tolist():
        h = (h ^ word) * 1099511628211 % 2**64
    return h


def options(mode, parameter):
    if mode == "reversible":
        return {}
    return {mode: int(parameter) if mode == "precision" else float(parameter)}


def random_array(rng, name, shape):
    dtype = TYPES[name]
    real = name.startswith("float")
    width = 32 if name.endswith("32") else 64
    kind = rng.integers(4)
    grid = np.indices(shape)
    if kind == 0:  # smooth
        wave = sum(np.sin(axis * rng.uniform(0.05, 0.6) + d) for d, axis in enumerate(grid))
        scale = 10.0 ** rng.integers(-9, 9) if real else 2.0 ** (width - 5)
        return (wave * scale).astype(dtype)
    if kind == 1:  # noise; integers keep the two bits that the transform needs
        if real:
            # below 2^-97 the reference has undefined behaviour in single precision
            return (rng.standard_normal(shape) * 10.0 ** rng.integers(-24, 30)).astype(dtype)
        return rng.integers(-(2 ** (width - 3)), 2 ** (width - 3), shape, dtype=dtype)
    if kind == 2:  # mostly zero
        return (rng.integers(-1000, 1000, shape) * (rng.random(shape) < 0.1)).astype(dtype)
    return (grid.sum(axis=0) * 3 - 7).astype(dtype)  # ramp


def random_parameter(rng, mode, name, rank):
    if mode == "rate":
        # zfpy 1.0.1 ignores rates that leave no room for the exponent of a block
        # (https://github.com/LLNL/zfp/issues/328); see `ignored_rates`
        least = {"float32": 9, "float64": 12}.get(name, 1)
        steps = rng.integers(max(1, -(-8 * least // 4**rank)), 8 * int(name[-2:]))
        return repr(float(steps) / 8)
    if mode == "precision":
        return str(rng.integers(1, int(name[-2:]) + 1))
    if mode == "tolerance":
        return repr(float(rng.choice([0.0, 10.0 ** rng.integers(-12, 4), rng.uniform(0, 1)])))
    return "0"


def line(number, name, array, mode, parameter):
    given = options(mode, parameter)
    plain = zfpy.compress_numpy(array, write_header=False, **given)
    full = zfpy.compress_numpy(array, write_header=True, **given)
    restored = zfpy.decompress_numpy(full)
    shape = ",".join(str(n) for n in reversed(array.shape))
    digits = 2 * array.itemsize
    elements = "".join(f"{word:0{digits}x}" for word in words(array).tolist())
    return (
        f"{number} {name} {shape} {mode} {parameter} {elements} "
        f"{plain.hex()} {full.hex()} {digest(restored):016x}"
    )


def modes_of(name):
    return ["rate", "precision", "reversible"] + ["tolerance"] * name.startswith("float")


def make(count):
    limit = {1: 200, 2: 20, 3: 10, 4: 6}
    for number in range(count):
        rng = np.random.default_rng(number)
        name = list(TYPES)[number % 4]
        rank = 1 + number // 4 % 4
        shape = tuple(int(n) for n in rng.integers(1, limit[rank] + 1, rank))
        array = random_array(rng, name, shape)
        mode = str(rng.choice(modes_of(name)))
        yield line(number, name, array, mode, random_parameter(rng, mode, name, rank))


def samples():
    """Every type, dimensionality and mode once, on shapes with partial blocks."""
    shapes = [(23,), (9, 6), (3, 5, 6), (2, 3, 5, 4)]
    parameters = {"rate": "7.5", "precision": "13", "tolerance": "0.001", "reversible": "0"}
    number = 0
    for name in TYPES:
        for shape in shapes:
            for mode in modes_of(name):
                grid = np.indices(shape)
                wave = sum(np.cos(axis * 0.4 + d) for d, axis in enumerate(grid))
                array = (wave * (1 if name.startswith("float") else 1e8)).astype(TYPES[name])
                yield line(number, name, array, mode, parameters[mode])
                number += 1


def ignored_rates():
    """Rates that zfpy 1.0.1 stores in the header but does not obey."""
    for number, (name, shape) in enumerate(
        [("float32", (13,)), ("float64", (13,)), ("float32", (4, 5, 6)), ("float64", (4, 5, 6))]
    ):
        array = (np.indices(shape).sum(axis=0) * 0.7 - 3).astype(TYPES[name])
        yield line(number, name, array, "rate", "0.05")


def check(sent, received):
    agree = identical = 0
    sent = open(sent).read().splitlines()
    received = open(received).read().splitlines()
    for want, have in zip(sent, received):
        number, name, shape, mode, parameter, _, plain, full, expected = want.split(" ")
        got_number, got_plain, got_full = have.split(" ")
        assert number == got_number
        dims = [int(n) for n in reversed(shape.split(","))]
        a = zfpy.decompress_numpy(bytes.fromhex(got_full))
        ztype = zfpy.dtype_to_ztype(np.dtype(TYPES[name]))
        b = zfpy._decompress(bytes.fromhex(got_plain), ztype, dims, **options(mode, parameter))
        if (
            list(a.shape) == dims
            and a.dtype == TYPES[name]
            and digest(a) == digest(b) == int(expected, 16)
        ):
            agree += 1
        else:
            print(f"DIFFERENT: case {number} {name} {shape} {mode} {parameter}")
        identical += plain == got_plain and full == got_full
    print(f"zfpy reads {agree} of {len(sent)} arrays compressed by this library")
    print(f"{identical} of {len(sent)} are the bytes that zfpy writes")
    if not sent or not agree == identical == len(sent) == len(received):
        sys.exit("FAILED")


if sys.argv[1] == "make":
    for text in make(int(sys.argv[2])):
        print(text)
elif sys.argv[1] == "check":
    check(sys.argv[2], sys.argv[3])
elif sys.argv[1] == "samples":
    print("// Generated by tools/zfpy_exchange.py with zfpy 1.0.1. Do not edit.")
    print("\n///|\n/// Arrays compressed by zfpy, one per line; see tools/zfpy_exchange.py.")
    print("let zfpy_samples : ReadOnlyArray[String] = [")
    for text in samples():
        print(f'  "{text}",')
    print("]")
    print("\n///|\n/// Compressed at a rate that zfpy 1.0.1 writes to the header but ignores.")
    print("let zfpy_ignored_rates : ReadOnlyArray[String] = [")
    for text in ignored_rates():
        print(f'  "{text}",')
    print("]")
