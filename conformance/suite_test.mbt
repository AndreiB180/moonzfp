///|
fn verify(
  scalar : @zfp.ScalarType,
  rank : Int32,
  arrays~ : Bool,
) -> Int32 raise {
  let checks = @conformance.run_checks(scalar, rank, arrays~)
  let failed = checks.filter(check => !check.passed() && !check.unavailable)
  if !failed.is_empty() {
    let names = failed.map(check => check.name).join(", ")
    fail("\{failed.length()} of \{checks.length()} differ: \{names}")
  }
  let unavailable = checks.filter(check => check.unavailable).length()
  assert_eq(unavailable, if arrays { 0 } else { missing_inputs(scalar) })
  checks.length()
}

///|
test "blocks of 32-bit integers" {
  let mut count = 0
  for rank in 1..<=4 {
    count += verify(Int32, rank, arrays=false)
  }
  assert_eq(count, 20)
}

///|
test "blocks of 64-bit integers" {
  let mut count = 0
  for rank in 1..<=4 {
    count += verify(Int64, rank, arrays=false)
  }
  assert_eq(count, 20)
}

///|
test "blocks of single precision numbers" {
  let mut count = 0
  for rank in 1..<=4 {
    count += verify(Float32, rank, arrays=false)
  }
  assert_eq(count, 60)
}

///|
test "blocks of double precision numbers" {
  let mut count = 0
  for rank in 1..<=4 {
    count += verify(Float64, rank, arrays=false)
  }
  assert_eq(count, 60)
}

///|
test "arrays of 32-bit integers" {
  let mut count = 0
  for rank in 1..<=4 {
    count += verify(Int32, rank, arrays=true)
  }
  assert_eq(count, 56)
}

///|
test "arrays of 64-bit integers" {
  let mut count = 0
  for rank in 1..<=4 {
    count += verify(Int64, rank, arrays=true)
  }
  assert_eq(count, 56)
}

///|
test "arrays compressed by zfpy" {
  let results = @conformance.exchange_samples()
  assert_eq(results.length(), 56)
  for result in results {
    if !result.passed() {
      fail("\{result.case} differs")
    }
  }
}

///|
test "arrays whose rate zfpy 1.0.1 has ignored" {
  let results = @conformance.exchange_ignored_rates()
  assert_eq(results.length(), 4)
  for result in results {
    assert_true(result.reads_full)
    // the stream is far larger than the rate allows
    assert_true(!result.same_bytes)
  }
}
