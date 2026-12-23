/* Shows two problems of the reference implementation that this library avoids.
**
**   cc -O2 -I$ZFP/include upstream_checks.c $ZFP/src/zfp.c $ZFP/src/bitstream.c \
**      $ZFP/src/encode??.c $ZFP/src/decode??.c -lm -o upstream_checks
**   ./upstream_checks
*/
#include <stdio.h>
#include <string.h>
#include "zfp.h"

static size_t round_trip(zfp_stream* zfp, void* in, void* out, zfp_type type, size_t n)
{
  static uint64 buffer[1024];
  memset(buffer, 0, sizeof(buffer));
  bitstream* stream = stream_open(buffer, sizeof(buffer));
  zfp_stream_set_bit_stream(zfp, stream);
  zfp_stream_rewind(zfp);
  zfp_field* field = zfp_field_1d(in, type, n);
  size_t size = zfp_compress(zfp, field);
  zfp_stream_rewind(zfp);
  zfp_field_set_pointer(field, out);
  zfp_decompress(zfp, field);
  zfp_field_free(field);
  stream_close(stream);
  return size;
}

int main(void)
{
  zfp_stream* zfp = zfp_stream_open(NULL);

  /* 1. Lossless with a least block size: a block of zeros is written without the
  ** padding that the decoder skips, so everything after it is misread. */
  double in[8] = { 0, 0, 0, 0, 1, 2, 3, 4 }, out[8];
  zfp_stream_set_params(zfp, 200, ZFP_MAX_BITS, ZFP_MAX_PREC, ZFP_MIN_EXP - 1);
  round_trip(zfp, in, out, zfp_type_double, 8);
  printf("lossless, at least 200 bits per block:");
  for (int i = 0; i < 8; i++)
    printf(" %g", out[i]);
  printf("  %s\n", memcmp(in, out, sizeof(in)) ? "WRONG" : "correct");

  /* 2. The scale factor of a block below 2^-98 overflows in single precision. An
  ** infinity is converted to an integer, which is undefined; -fsanitize=undefined
  ** reports it in encodef.c. */
  float tiny[4] = { 1e-30f, 2e-30f, -1e-30f, 0 }, back[4];
  zfp_stream_set_precision(zfp, 32);
  round_trip(zfp, tiny, back, zfp_type_float, 4);
  printf("32 bit planes of 1e-30 2e-30 -1e-30 0:");
  int bad = 0;
  for (int i = 0; i < 4; i++) {
    printf(" %g", back[i]);
    float error = back[i] - tiny[i];
    bad |= error > 1e-36f || error < -1e-36f;
  }
  printf("  %s\n", bad ? "WRONG" : "correct");
  zfp_stream_close(zfp);
  return 0;
}
