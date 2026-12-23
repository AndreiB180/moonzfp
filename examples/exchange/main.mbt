///|
/// Reads arrays compressed by zfpy, compares the values, and compresses the same
/// arrays for zfpy to read. See tools/zfpy_exchange.py.
fn main raise {
  guard @env.args() is [.., from_zfpy, from_moonbit] else {
    println("usage: exchange <from_zfpy.txt> <from_moonbit.txt>")
    @env.exit(2)
  }
  let mut total = 0
  let mut read = 0
  let mut same = 0
  let replies = StringBuilder()
  for line in @fs.read_file_to_string(from_zfpy).split("\n") {
    if line.is_empty() {
      continue
    }
    let result = @conformance.exchange(line.to_owned())
    total += 1
    if result.reads_plain && result.reads_full {
      read += 1
    }
    if result.same_bytes {
      same += 1
    }
    if !result.passed() {
      println("DIFFERENT: case \{result.case}")
    }
    replies.write_string(result.reply + "\n")
  }
  @fs.write_string_to_file(from_moonbit, replies.to_string())
  println("this library reads \{read} of \{total} arrays compressed by zfpy")
  println("\{same} of \{total} are compressed to the bytes that zfpy writes")
  if total == 0 || read != total || same != total {
    @env.exit(1)
  }
}
