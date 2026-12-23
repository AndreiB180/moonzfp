///|
/// Compares this library with all reference checksums of zfp and prints one line
/// per element type and dimensionality.
fn main {
  let mut passed = 0
  let mut total = 0
  for scalar in ([Int32, Int64, Float32, Float64] : Array[@zfp.ScalarType]) {
    let name = match scalar {
      Int32 => "int32 "
      Int64 => "int64 "
      Float32 => "float "
      Float64 => "double"
    }
    for rank in 1..<=4 {
      let checks = [false, true]
        .map(arrays => {
          @suite.run_checks(scalar, rank, arrays~) catch {
            error => {
              println("\{name} \{rank}D  \{error}")
              []
            }
          }
        })
        .flatten()
      let failed = checks.filter(check => !check.passed())
      println(
        "\{name} \{rank}D  \{checks.length() - failed.length()}/\{checks.length()}",
      )
      for check in failed {
        let why = if check.unavailable {
          " (input not representable here)"
        } else {
          ""
        }
        println("  key 0x\{check.key.to_string(radix=16)} \{check.name}\{why}")
      }
      passed += checks.length() - failed.length()
      total += checks.length()
    }
  }
  println(
    "\{passed} of \{total} checksums match; the table has \{@suite.REFERENCE_CHECKSUMS}",
  )
}
