#!/usr/bin/env python3
"""Writes the sample files in examples/data with zarr-python, numcodecs and HDF5.

usage: make_samples.py jacksboro_fault_dem.npz examples/data

The input is a terrain model from the Shuttle Radar Topography Mission (NASA, public
domain) that matplotlib ships as sample data:
https://github.com/matplotlib/matplotlib/blob/v3.9.0/lib/matplotlib/mpl-data/sample_data/jacksboro_fault_dem.npz

Needs numpy, zarr 3.4, numcodecs 0.17, zfpy 1.0.1, h5py and hdf5plugin. None of this
library is involved, which is the point of the samples.
"""
import pathlib
import shutil
import sys

import h5py
import hdf5plugin
import numcodecs.zfpy
import numpy as np
import zarr
import zarr.codecs.numcodecs
import zfpy

source, folder = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
metres = np.load(source, allow_pickle=False)["elevation"]
elevation = metres.astype(np.float32)
# with an error below half a metre, rounding restores the original integers
TOLERANCE = 0.25
CHUNKS = (128, 128)


def digest(values):
    """FNV-1a over the original heights, for the examples to compare with."""
    h = 14695981039346656037
    for value in values.reshape(-1).tolist():
        h = (h ^ (value % 2**64)) * 1099511628211 % 2**64
    return f"{h:016x}"


about = {
    "title": "Terrain near Jacksboro, Tennessee",
    "units": "m",
    "source": "Shuttle Radar Topography Mission, NASA",
    "fnv1a_of_rounded_values": digest(metres),
}

for version in (2, 3):
    path = folder / f"elevation_v{version}.zarr"
    shutil.rmtree(path, ignore_errors=True)
    if version == 2:
        codec = numcodecs.zfpy.ZFPY(mode=zfpy.mode_fixed_accuracy, tolerance=TOLERANCE)
        how = {"compressors": codec, "filters": None}
    else:
        codec = zarr.codecs.numcodecs.ZFPY(mode=zfpy.mode_fixed_accuracy, tolerance=TOLERANCE)
        how = {"serializer": codec, "compressors": None, "filters": None}
    array = zarr.create_array(
        path,
        shape=elevation.shape,
        chunks=CHUNKS,
        dtype="float32",
        zarr_format=version,
        fill_value=0.0,
        attributes=about,
        **how,
    )
    array[:] = elevation
    assert (np.rint(zarr.open_array(path)[:]) == metres).all()

path = folder / "elevation.h5"
path.unlink(missing_ok=True)
with h5py.File(path, "w") as file:
    for name, how in {
        "accuracy": hdf5plugin.Zfp(accuracy=TOLERANCE),
        "rate": hdf5plugin.Zfp(rate=10),
        "reversible": hdf5plugin.Zfp(reversible=True),
    }.items():
        # a part is enough for each
        part = elevation[:96, :160]
        dataset = file.create_dataset(name, data=part, chunks=(48, 64), **how)
        dataset.attrs["fnv1a_of_rounded_values"] = digest(metres[:96, :160])
        restored = dataset[:]
        assert (np.rint(restored) == part).all(), name
