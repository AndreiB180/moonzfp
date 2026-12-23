///|
/// FNV-1a over the values rounded to integers. The program that wrote the sample
/// stored the same hash of its input.
fn digest(data : FixedArray[Float]) -> String {
  let mut hash = 14695981039346656037UL
  for x in data {
    hash = (hash ^ x.to_double().round().to_int64().reinterpret_as_uint64()) *
      1099511628211UL
  }
  hash.to_string(radix=16).pad_start(16, '0')
}

///|
/// Draws the terrain with characters, high ground dense.
fn draw(data : FixedArray[Float], rows : Int32, columns : Int32) -> Unit {
  let shades = " .:-=+*#%@"
  let mut low = data[0]
  let mut high = data[0]
  for x in data {
    if x < low {
      low = x
    }
    if x > high {
      high = x
    }
  }
  println("heights from \{low} to \{high}")
  guard high > low else { return }
  for r in 0..<20 {
    let line = StringBuilder()
    for c in 0..<64 {
      let x = data[r * rows / 20 * columns + c * columns / 64]
      let shade = ((x - low) / (high - low) * 9.99).to_int()
      line.write_string(shades[shade:shade + 1].to_owned())
    }
    println(line.to_string())
  }
}

///|
/// Reads an array that zarr-python has written with the zfp codec of numcodecs:
///
///     moon run examples/zarr [folder of a Zarr array]
fn main {
  let folder = match @env.args() {
    [.., last] if last.has_suffix(".zarr") => last
    _ => "examples/data/elevation_v3.zarr"
  }
  try {
    let array = ZarrArray::open(folder)
    println("\{folder}: Zarr version \{array.version}")
    println(
      "\{array.rows} x \{array.columns} in chunks of \{array.chunk_rows} x \{array.chunk_columns}",
    )
    if array.attribute("title") is Some(title) {
      println(title)
    }
    let mut size = 0
    let data = array.read((name, bytes, header) => {
      let tolerance = header.limits.min_exponent
      println("  \{name}: \{bytes} bytes, error at most 2^\{tolerance}")
      size += bytes
    })
    println("\{data.length() * 4} bytes from \{size}")
    draw(data, array.rows, array.columns)
    match array.attribute("fnv1a_of_rounded_values") {
      Some(expected) if expected == digest(data) =>
        println("all \{data.length()} values, rounded, equal the original")
      Some(_) => {
        println("FAILED: the values differ from the original")
        @env.exit(1)
      }
      None => println("the file has no hash to compare with")
    }
  } catch {
    error => {
      println("FAILED: \{error}")
      @env.exit(1)
    }
  }
}
