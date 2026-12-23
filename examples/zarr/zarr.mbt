///|
suberror ZarrError {
  ZarrError(String)
}

///|
/// The part of the metadata of a two-dimensional Zarr array that is needed to find
/// and place its chunks.
struct ZarrArray {
  folder : String
  version : Int32
  rows : Int32
  columns : Int32
  chunk_rows : Int32
  chunk_columns : Int32
  // what stands between and before the numbers in the name of a chunk
  prefix : String
  separator : String
  fill : Float
  attributes : Json
}

///|
/// Opens an array of single precision numbers whose only codec is zfp. Both
/// versions of the format are supported: `.zarray` and `.zattrs` of version 2, and
/// `zarr.json` of version 3.
fn ZarrArray::open(folder : String) -> ZarrArray raise {
  if @fs.path_exists("\{folder}/zarr.json") {
    let metadata = @json.parse(@fs.read_file_to_string("\{folder}/zarr.json"))
    guard metadata
      is {
        "zarr_format": 3,
        "node_type": "array",
        "shape": [Number(rows, ..), Number(columns, ..)],
        "data_type": "float32",
        "chunk_grid": {
          "name": "regular",
          "configuration": {
            "chunk_shape": [Number(chunk_rows, ..), Number(chunk_columns, ..)],
            ..
          },
          ..
        },
        "chunk_key_encoding": { "name": "default", .. } as encoding,
        "codecs": [{ "name": "numcodecs.zfpy", .. }],
        "fill_value": Number(fill, ..),
        ..
      } else {
      raise ZarrError("\{folder} is not a 2D float32 array compressed by zfp")
    }
    let separator = match encoding {
      { "configuration": { "separator": String(separator), .. }, .. } =>
        separator
      _ => "/"
    }
    let attributes = match metadata {
      { "attributes": attributes, .. } => attributes
      _ => Json::empty_object()
    }
    {
      folder,
      version: 3,
      rows: rows.to_int(),
      columns: columns.to_int(),
      chunk_rows: chunk_rows.to_int(),
      chunk_columns: chunk_columns.to_int(),
      prefix: "c" + separator,
      separator,
      fill: Float::from_double(fill),
      attributes,
    }
  } else {
    let metadata = @json.parse(@fs.read_file_to_string("\{folder}/.zarray"))
    guard metadata
      is {
        "zarr_format": 2,
        "shape": [Number(rows, ..), Number(columns, ..)],
        "chunks": [Number(chunk_rows, ..), Number(chunk_columns, ..)],
        "dtype": "<f4",
        "order": "C",
        "compressor": { "id": "zfpy", .. },
        "filters": Null
        | [],
        "fill_value": Number(fill, ..),
        ..
      } else {
      raise ZarrError("\{folder} is not a 2D float32 array compressed by zfp")
    }
    let attributes = if @fs.path_exists("\{folder}/.zattrs") {
      @json.parse(@fs.read_file_to_string("\{folder}/.zattrs"))
    } else {
      Json::empty_object()
    }
    {
      folder,
      version: 2,
      rows: rows.to_int(),
      columns: columns.to_int(),
      chunk_rows: chunk_rows.to_int(),
      chunk_columns: chunk_columns.to_int(),
      prefix: "",
      separator: match metadata {
        { "dimension_separator": String(separator), .. } => separator
        _ => "."
      },
      fill: Float::from_double(fill),
      attributes,
    }
  }
}

///|
fn ZarrArray::attribute(self : ZarrArray, name : String) -> String? {
  match self.attributes {
    Object(fields) if fields.get(name) is Some(String(text)) => Some(text)
    _ => None
  }
}

///|
/// Decompresses all chunks. `report` receives the name, the compressed size and the
/// header of each.
fn ZarrArray::read(
  self : ZarrArray,
  report : (String, Int32, @zfp.Header) -> Unit,
) -> FixedArray[Float] raise {
  let data = FixedArray::make(self.rows * self.columns, self.fill)
  // Zarr varies the last index fastest, zfp calls that one x
  let shape : @zfp.Shape = D2(self.chunk_columns, self.chunk_rows)
  for top = 0; top < self.rows; top = top + self.chunk_rows {
    for left = 0; left < self.columns; left = left + self.chunk_columns {
      let row = top / self.chunk_rows
      let column = left / self.chunk_columns
      let name = "\{self.prefix}\{row}\{self.separator}\{column}"
      let path = "\{self.folder}/\{name}"
      // a chunk that was never written consists of the fill value
      guard @fs.path_exists(path) else { continue }
      let bytes = @fs.read_file_to_bytes(path)
      report(name, bytes.length(), @zfp.read_header(bytes))
      let chunk : @zfp.Decompressed[Float] = @zfp.decompress(bytes)
      guard chunk.shape == shape else {
        raise ZarrError("chunk \{name} does not have the shape of the metadata")
      }
      // chunks at the border are stored whole; the array ends inside of them
      for y in 0..<self.chunk_rows.min(self.rows - top) {
        for x in 0..<self.chunk_columns.min(self.columns - left) {
          data[(top + y) * self.columns + left + x] = chunk.data[y *
            self.chunk_columns +
            x]
        }
      }
    }
  }
  data
}
