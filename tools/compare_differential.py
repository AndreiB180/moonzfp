#!/usr/bin/env python3
"""Compares the output of tools/differential.c with that of cmd/differential.

usage: compare_differential.py <expected.txt> <actual.txt>

Cases marked "overflow" may differ, because the reference has undefined behaviour
there. Every other case must agree in size, compressed bytes and decompressed values.
"""
import sys

MARK = " overflow"
expected, actual = (open(path).read().splitlines() for path in sys.argv[1:3])
same = excused = 0
wrong = []
for want, have in zip(expected, actual):
    if want.removesuffix(MARK) == have:
        same += 1
    elif want.endswith(MARK):
        excused += 1
    else:
        wrong.append((want, have))
marked = sum(line.endswith(MARK) for line in expected)
print(f"{same} of {len(expected)} cases agree")
print(f"{excused} differ among the {marked} cases where the reference is undefined")
for want, have in wrong[:10]:
    print(f"DIFFERENT\n  reference {want}\n  this      {have}")
if wrong or not expected or len(expected) != len(actual):
    sys.exit(f"FAILED: {len(wrong)} differ, {len(expected)} and {len(actual)} lines")
