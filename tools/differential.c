/* Prints one line per pseudo-random compression case, computed with the
** reference implementation. `moon run cmd/differential` prints the same lines
** computed with this library; tools/compare_differential.py compares the two.
**
**   cc -O2 -I$ZFP/include differential.c $ZFP/src/zfp.c $ZFP/src/bitstream.c \
**      $ZFP/src/encode??.c $ZFP/src/decode??.c -lm -o differential
**   ./differential 20000 > expected.txt
**
** A line ends in " overflow" if the case contains a block for which the reference
** has undefined behaviour: in lossy modes the factor that scales a block of tiny
** numbers to integers overflows, and an infinity is converted to an integer.
*/
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "zfp.h"

static uint64_t state;

static uint64_t next(void)
{
  state = state * UINT64_C(6364136223846793005) + UINT64_C(1442695040888963407);
  return state ^ (state >> 33);
}

static int below(int n) { return (int)((next() >> 8) % (uint64_t)n); }

static uint64_t fnv(uint64_t h, uint64_t word)
{
  return (h ^ word) * UINT64_C(1099511628211);
}

/* Whether 2^(width - 2 - emax) overflows for one of the blocks. `x` holds the
** magnitudes of the elements, x varying fastest. Padding repeats elements of the
** same block, so it cannot change the maximum. */
static int scale_overflows(const double* x, const int n[4], int width)
{
  int largest = width == 32 ? 127 : 1023;
  for (int bw = 0; bw < n[3]; bw += 4)
  for (int bz = 0; bz < n[2]; bz += 4)
  for (int by = 0; by < n[1]; by += 4)
  for (int bx = 0; bx < n[0]; bx += 4) {
    double m = 0;
    for (int w = bw; w < bw + 4 && w < n[3]; w++)
    for (int z = bz; z < bz + 4 && z < n[2]; z++)
    for (int y = by; y < by + 4 && y < n[1]; y++)
    for (int i = bx; i < bx + 4 && i < n[0]; i++)
      m = fmax(m, x[i + n[0] * (y + n[1] * (z + n[2] * w))]);
    int e = 0;
    if (m > 0) {
      frexp(m, &e);
      if (e < 1 - largest)
        e = 1 - largest;
      if (width - 2 - e > largest)
        return 1;
    }
  }
  return 0;
}

int main(int argc, char* argv[])
{
  int cases = argc > 1 ? atoi(argv[1]) : 1000;
  for (int c = 0; c < cases; c++) {
    state = (uint64_t)c;
    next();
    static const int limit[4] = { 50, 14, 9, 6 };
    int type = below(4);
    int rank = 1 + below(4);
    int n[4] = { 1, 1, 1, 1 };
    int total = 1;
    for (int d = 0; d < rank; d++)
      total *= n[d] = 1 + below(limit[rank - 1]);
    int layout = below(4);
    int stride[4] = { 0, 0, 0, 0 };
    int offset = layout == 1 ? total - 1 : 0;
    for (int d = 0, step = 1; d < rank; d++) {
      int axis = layout == 3 ? rank - 1 - d : d;
      stride[axis] = layout == 1 ? -step : layout == 2 ? 2 * step : step;
      step *= n[axis];
    }
    int real = type >= 2;
    int width = type & 1 ? 64 : 32;
    int mode = below(5);
    zfp_stream* zfp = zfp_stream_open(NULL);
    int p0 = 0, p1 = 0, p2 = 0, p3 = 0;
    if (mode == 2 && !real)
      mode = 1;
    switch (mode) {
      case 0:
        p0 = 1 + below(8 * width);
        zfp_stream_set_rate(zfp, p0 / 8.0, (zfp_type)(type + 1), (uint)rank, 0);
        break;
      case 1:
        p0 = 1 + below(64);
        zfp_stream_set_precision(zfp, (uint)p0);
        break;
      case 2:
        p0 = below(50) - 30;
        zfp_stream_set_accuracy(zfp, ldexp(1.5, p0));
        break;
      case 3:
        zfp_stream_set_reversible(zfp);
        break;
      case 4:
        p0 = below(200);
        p1 = p0 + 20 + below(3000);
        p2 = 1 + below(64);
        p3 = below(60) - 40;
        zfp_stream_set_params(zfp, (uint)p0, (uint)p1, (uint)p2, p3);
        break;
    }
    int kind = below(mode == 3 ? 6 : 5);
    size_t bytes = (size_t)(2 * total) * (size_t)(width / 8);
    void* in = calloc(1, bytes);
    void* out = calloc(1, bytes);
    int scale = below(40) - 20;
    double* magnitude = calloc((size_t)total, sizeof(double));
    int64_t a = below(100) - 50, b = below(1000) - 500;
    for (int i = 0; i < total; i++) {
      int at = offset, rest = i;
      for (int d = 0; d < rank; d++) {
        at += rest % n[d] * stride[d];
        rest /= n[d];
      }
      uint64_t r = next();
      int64_t v = 0;
      uint64_t bits = 0;
      switch (kind) {
        case 0: v = a * i * i + b * i; break;
        case 1: v = (int64_t)(r >> 44) - 524288; break;
        case 2: v = (int64_t)r >> (width == 32 ? 34 : 2); break;
        case 3: v = r % 7 == 0 ? (int64_t)(r >> 50) : 0; break;
        case 4: v = -a; break;
        case 5: v = (int64_t)(r >> 48) - 32768; break;
      }
      if (type == 0) {
        int32_t x = (int32_t)v;
        ((int32_t*)in)[at] = x;
      }
      else if (type == 1)
        ((int64_t*)in)[at] = v;
      else if (type == 2) {
        float x = ldexpf((float)(int32_t)v, kind == 5 ? -149 + scale + 20 : scale);
        if (kind == 2) {
          /* any finite bit pattern */
          uint32_t u = (uint32_t)(r >> 32);
          if ((u & 0x7f800000u) == 0x7f800000u)
            u ^= 0x40000000u;
          memcpy(&x, &u, 4);
        }
        ((float*)in)[at] = x;
        magnitude[i] = fabs((double)x);
      }
      else {
        double x = ldexp((double)v, kind == 5 ? -1074 + scale + 20 : scale);
        if (kind == 2) {
          bits = r;
          if ((bits >> 52 & 0x7ff) == 0x7ff)
            bits ^= UINT64_C(1) << 62;
          memcpy(&x, &bits, 8);
        }
        ((double*)in)[at] = x;
        magnitude[i] = fabs(x);
      }
    }
    char* start_in = (char*)in + offset * (width / 8);
    char* start_out = (char*)out + offset * (width / 8);
    zfp_field* field = zfp_field_alloc();
    zfp_field_set_type(field, (zfp_type)(type + 1));
    zfp_field_set_pointer(field, start_in);
    field->nx = (size_t)n[0];
    field->ny = rank > 1 ? (size_t)n[1] : 0;
    field->nz = rank > 2 ? (size_t)n[2] : 0;
    field->nw = rank > 3 ? (size_t)n[3] : 0;
    field->sx = stride[0]; field->sy = stride[1];
    field->sz = stride[2]; field->sw = stride[3];
    size_t capacity = zfp_stream_maximum_size(zfp, field) + 64;
    void* buffer = calloc(1, capacity);
    bitstream* s = stream_open(buffer, capacity);
    zfp_stream_set_bit_stream(zfp, s);
    zfp_stream_rewind(zfp);
    zfp_write_header(zfp, field, ZFP_HEADER_FULL);
    size_t size = zfp_compress(zfp, field);
    uint64_t h1 = UINT64_C(14695981039346656037), h2 = h1;
    for (size_t i = 0; i < size; i++)
      h1 = fnv(h1, ((unsigned char*)buffer)[i]);
    zfp_stream_rewind(zfp);
    zfp_read_header(zfp, field, ZFP_HEADER_FULL);
    field->sx = stride[0]; field->sy = stride[1];
    field->sz = stride[2]; field->sw = stride[3];
    zfp_field_set_pointer(field, start_out);
    zfp_decompress(zfp, field);
    for (int i = 0; i < 2 * total; i++)
      h2 = fnv(h2, width == 32 ? ((uint32_t*)out)[i] : ((uint64_t*)out)[i]);
    printf("%d type%d %dx%dx%dx%d layout%d mode%d %d %d %d %d kind%d %zu %016llx %016llx%s\n",
      c, type, n[0], n[1], n[2], n[3], layout, mode, p0, p1, p2, p3, kind, size,
      (unsigned long long)h1, (unsigned long long)h2,
      real && mode != 3 && scale_overflows(magnitude, n, width) ? " overflow" : "");
    zfp_field_free(field);
    stream_close(s);
    zfp_stream_close(zfp);
    free(buffer); free(in); free(out); free(magnitude);
  }
  return 0;
}
