///|
/// Generates the smooth random arrays of the zfp test suite: a coarse checkered
/// array is refined by halving the grid spacing until it has at least
/// `least_elements` elements. New points interpolate their surroundings with
/// slightly randomized weights; the randomness fades with every refinement.
///
/// The original spells out all sixteen combinations of four dimensions. Here a
/// point is described by the set of axes along which it lies between old points.
/// Returns the side length and the elements.
fn smooth_array(
  rank~ : Int32,
  least_elements~ : Int32,
  amplitude_bits~ : Int32,
) -> (Int32, FixedArray[Int64]) {
  let amplitude = (1L << amplitude_bits) - 1
  let profile : FixedArray[Int64] = [0, 1, 0, -1, 0]
  let mut side = 5
  let mut grid = FixedArray::makei(power(side, rank), i => {
    let mut sign = 1L
    for rest = i, axis = 0; axis < rank; axis = axis + 1, rest = rest / side {
      sign *= profile[rest % side]
    }
    sign * amplitude
  })
  let random = Random64()
  let mut noise = { int: 7, frac: 0, }
  while grid.length() < least_elements {
    grid = refine(grid, side, rank, amplitude, noise, random)
    side = 2 * side - 1
    noise = noise * { int: 0, frac: 0xaaaaaaaa, }
  }
  (side, grid)
}

///|
fn power(base : Int32, exponent : Int32) -> Int32 {
  let mut result = 1
  for _ in 0..<exponent {
    result *= base
  }
  result
}

///|
fn refine(
  coarse : FixedArray[Int64],
  side : Int32,
  rank : Int32,
  amplitude : Int64,
  noise : Fixed,
  random : Random64,
) -> FixedArray[Int64] {
  // surround the coarse array with zeros
  let wide = side + 2
  let padded : FixedArray[Int64] = FixedArray::make(power(wide, rank), 0)
  for i in 0..<coarse.length() {
    let mut to = 0
    for rest = i, axis = 0; axis < rank; axis = axis + 1, rest = rest / side {
      to += (rest % side + 1) * power(wide, axis)
    }
    padded[to] = coarse[i]
  }
  let strides = FixedArray::makei(rank, axis => power(wide, axis))
  let fine_side = 2 * side - 1
  let between : Array[Int32] = []
  let weights : FixedArray[Fixed] = FixedArray::make(256, { int: 0, frac: 0, })
  FixedArray::makei(power(fine_side, rank), i => {
    between.clear()
    let mut at = 0
    for rest = i, axis = 0
        axis < rank
        axis = axis + 1, rest = rest / fine_side {
      let position = rest % fine_side
      if position % 2 == 0 {
        at += (position / 2 + 1) * strides[axis]
      } else {
        at += position / 2 * strides[axis]
        between.push(strides[axis])
      }
    }
    if between.is_empty() {
      padded[at]
    } else {
      fill_weights(weights, between.length(), noise, random)
      let sum = weighted_sum(padded, at, between, weights)
      reflect(sum, amplitude).clamp(min=-amplitude, max=amplitude)
    }
  })
}

///|
/// Draws four weights close to those of cubic interpolation, (-1, 9, 9, -1) / 16,
/// that add up to one, and takes their tensor product over `axes` axes.
fn fill_weights(
  weights : FixedArray[Fixed],
  axes : Int32,
  noise : Fixed,
  random : Random64,
) -> Unit {
  let half = { int: 0, frac: 0x80000000, }
  let sixteenth = { int: 0, frac: 0x10000000, }
  fn draw() -> Fixed {
    ({ int: 0, frac: (random.next() >> 31).to_uint(), } - half) * noise
  }

  let a = (draw() - { int: 1, frac: 0, }) * sixteenth
  let b = (draw() + { int: 9, frac: 0, }) * sixteenth
  let c = (draw() + { int: 9, frac: 0, }) * sixteenth
  let line : FixedArray[Fixed] = [a, b, c, { int: 1, frac: 0, } - a - b - c]
  line.blit_to(weights, len=4)
  // Multiplication truncates, so the order of the factors matters. Filling from
  // the end keeps the lower-dimensional product intact while it is needed.
  let mut size = 4
  for _ in 1..<axes {
    for j = 3; j >= 0; j = j - 1 {
      for i in 0..<size {
        weights[j * size + i] = weights[i] * line[j]
      }
    }
    size *= 4
  }
}

///|
fn weighted_sum(
  data : FixedArray[Int64],
  start : Int32,
  strides : Array[Int32],
  weights : FixedArray[Fixed],
) -> Int64 {
  let mut sum = { int: 0, frac: 0, }
  for i in 0..<(1 << (2 * strides.length())) {
    let mut at = start
    for axis, stride in strides {
      at += ((i >> (2 * axis)) & 3) * stride
    }
    let weight = weights[i]
    let value = data[at]
    sum = sum +
      { int: value * weight.int, frac: 0, } +
      scale_down(value, weight.frac)
  }
  sum.round()
}

///|
/// Mirrors values beyond the amplitude back into range.
fn reflect(value : Int64, amplitude : Int64) -> Int64 {
  if value > amplitude {
    value - 2 * (value - amplitude)
  } else if value < -amplitude {
    value + 2 * (-amplitude - value)
  } else {
    value
  }
}
