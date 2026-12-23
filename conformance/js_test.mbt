///|
/// Inputs per dimensionality that JavaScript cannot represent: signaling NaNs.
fn missing_inputs(scalar : @zfp.ScalarType) -> Int32 {
  if scalar is (Float32 | Float64) {
    1
  } else {
    0
  }
}
