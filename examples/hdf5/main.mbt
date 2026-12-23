///|
/// FNV-1a over the values rounded to integers. The program that wrote the sample
/// stored the same hash of its input.
fn digest(data : Array[Double]) -> String {
  let mut hash = 14695981039346656037UL
  for x in data {
    hash = (hash ^ x.round().to_int64().reinterpret_as_uint64()) *
      1099511628211UL
  }
  hash.to_string(radix=16).pad_start(16, '0')
}

///|
/// Reads data sets that HDF5 has written with the zfp filter:
///
///     moon run examples/hdf5
fn main {
  let path = "examples/data/elevation.h5"
  try {
    let file = @h5.Hdf5File::parse(@fs.read_file_to_bytes(path)).with_custom_filter(ZfpFilter::{
      },
    )
    println(path)
    for name in ["accuracy", "rate", "reversible"] {
      let dataset = file.read_dataset(name)
      guard dataset.values is Floats(values) else {
        raise @h5.InvalidField("floating-point numbers expected")
      }
      guard file.read_attribute(name, "fnv1a_of_rounded_values").values
        is Some(Strings([expected])) else {
        raise @h5.InvalidField("no hash to compare with")
      }
      let size = dataset.dataspace.dimensions
        .map(n => n.to_string())
        .join(" x ")
      println("  \{name}: \{size}, first value \{values[0]}")
      if digest(values) == expected {
        println(
          "    all \{values.length()} values, rounded, equal the original",
        )
      } else {
        println("    FAILED: the values differ from the original")
        @env.exit(1)
      }
    }
  } catch {
    error => {
      println("FAILED: \{error}")
      @env.exit(1)
    }
  }
}
