///|
/// Outcome of comparing one result with the reference.
pub struct Check {
  name : String
  /// Position in the official table; see `computeKey` in zfpChecksums.c.
  key : UInt64
  expected : UInt64?
  actual : UInt64
  /// The input of this check does not exist on this backend. JavaScript engines
  /// replace signaling NaNs by quiet ones as soon as they are stored in an array.
  unavailable : Bool
}

///|
pub fn Check::passed(self : Check) -> Bool {
  !self.unavailable && self.expected == Some(self.actual)
}

///|
/// Which data a check hashes, as numbered in the keys of the official table.
priv enum Stage {
  Input
  Stream
  Output
}

///|
priv struct Suite[S] {
  rank : Int32
  checks : Array[Check]
  scalar : @zfp.ScalarType
  zero : S
}

///|
fn[S] Suite::Suite(
  scalar : @zfp.ScalarType,
  zero : S,
  rank : Int32,
) -> Suite[S] {
  { rank, checks: [], scalar, zero, }
}

///|
/// `scope` is 0 for a full block, 1 for a partial block and 2 for an array.
fn[S] Suite::check(
  self : Suite[S],
  name : String,
  scope~ : Int32,
  stage~ : Stage,
  mode? : @zfp.Mode,
  parameter~ : Int32 = 0,
  unavailable~ : Bool = false,
  actual~ : UInt64,
) -> Unit {
  let stage = match stage {
    Input => 0
    Stream => 1
    Output => 2
  }
  let mode = match mode {
    None => 0
    Some(FixedRate(_)) => 2
    Some(FixedPrecision(_)) => 3
    Some(FixedAccuracy(_)) => 4
    Some(Reversible) => 5
    Some(Expert(_)) => 1
  }
  let key = ((scope << 9) | (stage << 7) | (mode << 4) | parameter).to_uint64()
  let mut expected = None
  for row in reference_checksums(self.scalar, self.rank) {
    if row.0 == key {
      expected = Some(row.2)
    }
  }
  self.checks.push({ name, key, expected, actual, unavailable, })
}

///|
fn cube(rank : Int32, side : Int32) -> @zfp.Shape {
  match rank {
    1 => D1(side)
    2 => D2(side, side)
    3 => D3(side, side, side)
    _ => D4(side, side, side, side)
  }
}

///|
fn[S : Subject] hash_values(values : FixedArray[S]) -> UInt64 {
  let hasher = Hasher()
  for x in values {
    hasher.add(x.bits())
  }
  // the high halves of 32-bit elements are zero and hash to zero
  hasher.finish()
}

///|
/// The checks on single blocks.
fn[S : Subject] Suite::run_blocks(self : Suite[S]) -> Unit raise {
  let rank = self.rank
  let size = 1 << (2 * rank)
  let block : FixedArray[S] = Subject::random_values(size)
  self.check("block input", scope=0, stage=Input, actual=hash_values(block))
  let shape = cube(rank, 4)
  let rate : @zfp.Mode = FixedRate(19)
  let stream = @zfp.encode(block[:], shape, rate)
  self.check(
    "full block",
    scope=0,
    stage=Stream,
    mode=rate,
    actual=hash_stream(stream),
  )
  let back : FixedArray[S] = @zfp.decode(stream, shape, rate)
  self.check(
    "full block",
    scope=0,
    stage=Output,
    mode=rate,
    actual=hash_values(back),
  )
  // a partial block of 1 x 2 x 3 x 4 elements in the corner of a strided one
  let strides = [2, 24, 192, 2304][:rank]
  fn spread(i : Int32) {
    let mut at = 0
    for axis, stride in strides {
      at += ((i >> (2 * axis)) & 3) * stride
    }
    at
  }

  let sparse : FixedArray[S] = FixedArray::make(spread(size - 1) + 1, self.zero)
  for i, x in block {
    sparse[spread(i)] = x
  }
  let corner : @zfp.Shape = match rank {
    1 => D1(1)
    2 => D2(1, 2)
    3 => D3(1, 2, 3)
    _ => D4(1, 2, 3, 4)
  }
  let stream = @zfp.encode(sparse[:], corner, rate, strides~)
  self.check(
    "partial block",
    scope=1,
    stage=Stream,
    mode=rate,
    actual=hash_stream(stream),
  )
  sparse.fill(self.zero)
  @zfp.decode_into(stream, sparse.mut_view(), corner, rate, strides~)
  let back = FixedArray::makei(size, i => sparse[spread(i)])
  self.check(
    "partial block",
    scope=1,
    stage=Output,
    mode=rate,
    actual=hash_values(back),
  )
  for i, bits in S::special_values() {
    let special : S = Subject::from_bits(bits)
    let block = FixedArray::makei(size, i => {
      if i % 4 == 0 {
        special
      } else {
        self.zero
      }
    })
    let stream = @zfp.encode(block[:], shape, Reversible)
    self.check(
      "special values",
      scope=0,
      stage=Stream,
      mode=Reversible,
      parameter=i + 1,
      unavailable=block[0].bits() != bits,
      actual=hash_stream(stream),
    )
    let back : FixedArray[S] = @zfp.decode(stream, shape, Reversible)
    guard hash_values(back) == hash_values(block) else {
      fail("special value \{i} was not recovered")
    }
  }
}

///|
/// The checks on whole arrays.
fn[S : Subject] Suite::run_arrays(self : Suite[S]) -> Unit raise {
  let rank = self.rank
  let (least_elements, amplitude_bits) = S::smooth_parameters()
  let (side, smooth) = smooth_array(rank~, least_elements~, amplitude_bits~)
  let data : FixedArray[S] = smooth.map(Subject::from_smooth)
  self.check("array input", scope=2, stage=Input, actual=hash_values(data))
  let shape = cube(rank, side)
  fn run(name : String, mode : @zfp.Mode, parameter : Int32) raise {
    let stream = @zfp.encode(data[:], shape, mode)
    self.check(
      name,
      scope=2,
      stage=Stream,
      mode~,
      parameter~,
      actual=hash_stream(stream),
    )
    let back : FixedArray[S] = @zfp.decode(stream, shape, mode)
    if mode is Reversible {
      // the table has no entry for this: the output must equal the input
      guard hash_values(back) == hash_values(data) else {
        fail("lossless array was not recovered")
      }
    } else {
      self.check(
        name,
        scope=2,
        stage=Output,
        mode~,
        parameter~,
        actual=hash_values(back),
      )
    }
  }

  for i in 0..<3 {
    run("precision \{8 << i}", FixedPrecision(8 << i), i)
  }
  for i in 0..<3 {
    run("rate \{8 << i}", FixedRate((8 << i).to_double()), i)
  }
  if self.scalar is (Float32 | Float64) {
    for i, tolerance in [0.5, 0.25, 0.0625] {
      run("accuracy \{tolerance}", FixedAccuracy(tolerance), i)
    }
  }
  run("reversible", Reversible, 0)
}

///|
fn[S : Subject] Suite::run(
  self : Suite[S],
  arrays : Bool,
) -> Array[Check] raise {
  if arrays {
    self.run_arrays()
  } else {
    self.run_blocks()
  }
  self.checks
}

///|
/// Runs the official checks for one element type and dimensionality, either those
/// on single blocks or those on whole arrays. Raises if a lossless round trip
/// fails, which the official table does not cover.
pub fn run_checks(
  scalar : @zfp.ScalarType,
  rank : Int32,
  arrays~ : Bool,
) -> Array[Check] raise {
  match scalar {
    Int32 => Suite(scalar, 0, rank).run(arrays)
    Int64 => Suite(scalar, 0L, rank).run(arrays)
    Float32 => Suite(scalar, (0.0 : Float), rank).run(arrays)
    Float64 => Suite(scalar, 0.0, rank).run(arrays)
  }
}
