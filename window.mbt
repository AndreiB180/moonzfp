///|
/// The part of an array that one block covers: up to four elements along each
/// dimension, fewer at the far edges.
priv struct Window {
  layout : Layout
  mut x : Int32
  mut y : Int32
  mut z : Int32
  mut w : Int32
}

///|
/// Visits all blocks, x fastest. The same window object is reused.
fn for_each_block(
  layout : Layout,
  visit : (Window) -> Unit raise ZfpError,
) -> Unit raise ZfpError {
  let (nx, ny, nz, nw) = layout.extents
  let window = { layout, x: 0, y: 0, z: 0, w: 0, }
  for w = 0; w < nw; w = w + 4 {
    window.w = w
    for z = 0; z < nz; z = z + 4 {
      window.z = z
      for y = 0; y < ny; y = y + 4 {
        window.y = y
        for x = 0; x < nx; x = x + 4 {
          window.x = x
          visit(window)
        }
      }
    }
  }
}

///|
/// Index of the first element of the window.
fn Window::origin(self : Window) -> Int32 {
  let (sx, sy, sz, sw) = self.layout.strides
  self.layout.offset + self.x * sx + self.y * sy + self.z * sz + self.w * sw
}

///|
/// Which of the `count` elements available along one dimension stands in for
/// position `i` of a block. Partial blocks are padded such that the result is
/// smooth and cheap to encode: `a` becomes `aaaa`, `ab` becomes `abba`, `abc`
/// becomes `abca`.
fn padded(i : Int32, count : Int32) -> Int32 {
  if i < count {
    i
  } else if i == 2 {
    count - 1
  } else {
    0
  }
}

///|
/// Copies the window into a dense block, padding partial ones.
fn[S, L] Window::gather(
  self : Window,
  data : ArrayView[S],
  block : FixedArray[L],
  convert : (S) -> L,
) -> Unit {
  let (nx, ny, nz, nw) = self.layout.extents
  let (sx, sy, sz, sw) = self.layout.strides
  let rank = self.layout.rank
  let origin = self.origin()
  let mut to = 0
  for w in 0..<(if rank > 3 { 4 } else { 1 }) {
    let at_w = origin + padded(w, nw - self.w) * sw
    for z in 0..<(if rank > 2 { 4 } else { 1 }) {
      let at_z = at_w + padded(z, nz - self.z) * sz
      for y in 0..<(if rank > 1 { 4 } else { 1 }) {
        let at_y = at_z + padded(y, ny - self.y) * sy
        for x in 0..<4 {
          block[to] = convert(data[at_y + padded(x, nx - self.x) * sx])
          to += 1
        }
      }
    }
  }
}

///|
/// Copies a dense block into the window, dropping the padding of partial ones.
fn[S, L] Window::scatter(
  self : Window,
  block : FixedArray[L],
  data : MutArrayView[S],
  convert : (L) -> S,
) -> Unit {
  let (nx, ny, nz, nw) = self.layout.extents
  let (sx, sy, sz, sw) = self.layout.strides
  let origin = self.origin()
  let columns = (nx - self.x).min(4)
  for w in 0..<(nw - self.w).min(4) {
    for z in 0..<(nz - self.z).min(4) {
      for y in 0..<(ny - self.y).min(4) {
        let from = 4 * (y + 4 * (z + 4 * w))
        let at = origin + y * sy + z * sz + w * sw
        for x in 0..<columns {
          data[at + x * sx] = convert(block[from + x])
        }
      }
    }
  }
}
