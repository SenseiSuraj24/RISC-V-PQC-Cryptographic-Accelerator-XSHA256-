/* Freestanding runtime for RV32I without the M extension.
 * Provides what compilers emit calls to: mem*, 32/64-bit multiply, 64-bit divide.
 * These are NOT used inside the timed hash paths of the benchmarks (SHA-256 code
 * uses only add/shift/logic), but must exist for linking. */
#include <stdint.h>
#include <stddef.h>

void *memcpy(void *d, const void *s, size_t n)
{
  unsigned char *p = d;
  const unsigned char *q = s;
  if ((((uintptr_t)p | (uintptr_t)q | n) & 3) == 0)
  {
    uint32_t *pw = (uint32_t *)d;
    const uint32_t *qw = (const uint32_t *)s;
    n >>= 2;
    while (n--) *pw++ = *qw++;
    return d;
  }
  while (n--) *p++ = *q++;
  return d;
}

void *memmove(void *d, const void *s, size_t n)
{
  unsigned char *p = d;
  const unsigned char *q = s;
  if (p < q) { while (n--) *p++ = *q++; }
  else { p += n; q += n; while (n--) *--p = *--q; }
  return d;
}

void *memset(void *d, int c, size_t n)
{
  unsigned char *p = d;
  while (n--) *p++ = (unsigned char)c;
  return d;
}

int memcmp(const void *a, const void *b, size_t n)
{
  const unsigned char *p = a, *q = b;
  while (n--) { if (*p != *q) return *p - *q; p++; q++; }
  return 0;
}

size_t strlen(const char *s)
{
  size_t n = 0;
  while (s[n]) n++;
  return n;
}

uint32_t __mulsi3(uint32_t a, uint32_t b)
{
  uint32_t r = 0;
  while (b) { if (b & 1) r += a; a <<= 1; b >>= 1; }
  return r;
}

uint64_t __muldi3(uint64_t a, uint64_t b)
{
  uint64_t r = 0;
  while (b) { if (b & 1) r += a; a <<= 1; b >>= 1; }
  return r;
}

static uint64_t divmod64(uint64_t n, uint64_t d, uint64_t *rem)
{
  uint64_t q = 0, r = 0;
  int i;
  for (i = 63; i >= 0; i--)
  {
    r = (r << 1) | ((n >> i) & 1);
    if (r >= d) { r -= d; q |= (uint64_t)1 << i; }
  }
  if (rem) *rem = r;
  return q;
}

uint64_t __udivdi3(uint64_t n, uint64_t d) { return divmod64(n, d, 0); }
uint64_t __umoddi3(uint64_t n, uint64_t d) { uint64_t r; divmod64(n, d, &r); return r; }
uint32_t __udivsi3(uint32_t n, uint32_t d) { return (uint32_t)divmod64(n, d, 0); }
uint32_t __umodsi3(uint32_t n, uint32_t d) { uint64_t r; divmod64(n, d, &r); return (uint32_t)r; }

int strcmp(const char *a, const char *b)
{
  while (*a && *a == *b) { a++; b++; }
  return (unsigned char)*a - (unsigned char)*b;
}

/* 64-bit shifts (emitted by GCC at -Os on RV32) */
uint64_t __ashldi3(uint64_t a, int b)
{
  uint32_t lo = (uint32_t)a, hi = (uint32_t)(a >> 32);
  if (b == 0) return a;
  if (b >= 32) { hi = lo << (b - 32); lo = 0; }
  else { hi = (hi << b) | (lo >> (32 - b)); lo <<= b; }
  return ((uint64_t)hi << 32) | lo;
}
uint64_t __lshrdi3(uint64_t a, int b)
{
  uint32_t lo = (uint32_t)a, hi = (uint32_t)(a >> 32);
  if (b == 0) return a;
  if (b >= 32) { lo = hi >> (b - 32); hi = 0; }
  else { lo = (lo >> b) | (hi << (32 - b)); hi >>= b; }
  return ((uint64_t)hi << 32) | lo;
}
int64_t __ashrdi3(int64_t a, int b)
{
  uint32_t lo = (uint32_t)a; int32_t hi = (int32_t)(a >> 32);
  if (b == 0) return a;
  if (b >= 32) { lo = (uint32_t)(hi >> (b - 32)); hi = hi < 0 ? -1 : 0; }
  else { lo = (lo >> b) | ((uint32_t)hi << (32 - b)); hi >>= b; }
  return ((int64_t)hi << 32) | lo;
}
