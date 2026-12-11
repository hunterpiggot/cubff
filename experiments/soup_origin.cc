// Soup-mixing scout (B6): where do the programs of a mixed soup come from?
// For each saved soup, every sampled program is compared with reference
// samples of the two source soups A and B, using the same matching as the
// fixed kind counter (running code of the program or of its offspring,
// 25% tolerance). Prints the share that matches only A's kinds, only B's,
// both, or neither.
// Build: g++ -std=c++17 -O3 -xc++ -I. experiments/soup_origin.cc -o bin/soup_origin
// Usage: soup_origin A.dat B.dat SOUP.dat [SOUP.dat ...]
#define BFF_NO_REGISTER
#include "bff.inc.h"

#include <algorithm>
#include <cmath>
#include <vector>

namespace {
const char *Bff::name() { return "bff_noheads"; }
}  // namespace

static const int T = kSingleTapeSize;
static const size_t kSteps = 8 * 1024, kSample = 2048;
using Code = std::vector<std::pair<uint16_t, uint8_t>>;

static Code RunningCode(const uint8_t *prog) {
  uint8_t tape[2 * T];
  bool seen[T] = {};
  uint8_t val[T] = {};
  for (int i = 0; i < 2 * T; i++) tape[i] = i < T ? prog[i] : 0;
  int pos = 0, h0 = 0, h1 = 0;
  for (size_t i = 0; i < kSteps; i++) {
    h0 &= 2 * T - 1;
    h1 &= 2 * T - 1;
    const int here = pos;
    const uint8_t byte = tape[pos];
    bool ran = Bff::EvaluateOne(tape, h0, h1, pos);
    if (ran && here < T && !seen[here]) seen[here] = true, val[here] = byte;
    if (pos < 0) break;
    pos++;
    if (pos >= 2 * T) break;
  }
  Code c;
  for (int p = 0; p < T; p++)
    if (seen[p]) c.push_back({(uint16_t)p, val[p]});
  return c;
}

static bool Near(const Code &a, const Code &b) {
  const size_t limit = std::max(a.size(), b.size()) / 4;
  size_t i = 0, j = 0, d = 0;
  while ((i < a.size() || j < b.size()) && d <= limit) {
    if (j >= b.size() || (i < a.size() && a[i].first < b[j].first)) {
      d++, i++;
    } else if (i >= a.size() || b[j].first < a[i].first) {
      d++, j++;
    } else {
      d += a[i].second != b[j].second;
      i++, j++;
    }
  }
  return d <= limit;
}


struct Soup {
  std::vector<Code> fwd, rev;
  size_t epoch = 0;
};

static bool Load(const char *path, size_t want, Soup *out) {
  FILE *f = fopen(path, "rb");
  if (!f) return perror(path), false;
  size_t header[3];
  if (fread(header, sizeof(size_t), 3, f) != 3) return false;
  const size_t n = header[1];
  std::vector<uint8_t> soup(n * T);
  if (fread(soup.data(), 1, soup.size(), f) != soup.size()) return false;
  fclose(f);
  out->epoch = header[2];
  const size_t sample = std::min(n, want), stride = n / sample;
  uint8_t partner[T];
  uint64_t x = 0x9E3779B97F4A7C15ull;
  for (int i = 0; i < T; i++) {
    x ^= x << 13, x ^= x >> 7, x ^= x << 17;
    partner[i] = x & 0xFF;
  }
  out->fwd.resize(sample), out->rev.resize(sample);
  for (size_t s = 0; s < sample; s++) {
    const uint8_t *p = &soup[s * stride * T];
    uint8_t tape[2 * T];
    memcpy(tape, p, T);
    memcpy(tape + T, partner, T);
    Bff::Evaluate(tape, kSteps, false);
    out->fwd[s] = RunningCode(p);
    out->rev[s] = RunningCode(tape + T);
  }
  return true;
}

static bool Matches(const Soup &ref, const Code &f, const Code &r) {
  for (size_t k = 0; k < ref.fwd.size(); k++)
    if (Near(f, ref.fwd[k]) || Near(r, ref.fwd[k]) || Near(f, ref.rev[k]))
      return true;
  return false;
}

int main(int argc, char **argv) {
  if (argc < 4) return fprintf(stderr, "usage: soup_origin A B SOUP...\n"), 1;
  Soup a, b;
  if (!Load(argv[1], 512, &a) || !Load(argv[2], 512, &b)) return 1;
  printf("soup,epoch,only_a,only_b,both,neither\n");
  for (int i = 3; i < argc; i++) {
    Soup s;
    if (!Load(argv[i], kSample, &s)) return 1;
    size_t c[4] = {};
    for (size_t k = 0; k < s.fwd.size(); k++) {
      const bool ma = Matches(a, s.fwd[k], s.rev[k]);
      const bool mb = Matches(b, s.fwd[k], s.rev[k]);
      c[ma && mb ? 2 : ma ? 0 : mb ? 1 : 3]++;
    }
    const double n = s.fwd.size();
    printf("%s,%zu,%.4f,%.4f,%.4f,%.4f\n", argv[i], s.epoch, c[0] / n,
           c[1] / n, c[2] / n, c[3] / n);
  }
  return 0;
}
