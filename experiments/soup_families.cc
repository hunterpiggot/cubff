// Mirror-proof kind counter (after E012). Reads a saved soup and prints the
// variety measure two ways for the same 2,048-program sample:
//   common_families  as the simulator logs it (running code, tied to byte
//                    positions; counts a copier and its mirror image as two)
//   mirror_families  the same grouping, except that a program also joins a
//                    family when its MIRROR IMAGE's running code matches the
//                    founder's (or the founder's mirror matches it)
// Plateau replicators copy in reverse, so each kind lives as two mirror forms.
//
// Build: g++ -std=c++17 -O3 -xc++ -I. experiments/soup_families.cc -o bin/soup_families
// Usage: soup_families SOUP.dat [SOUP.dat ...]   (one CSV row per soup)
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

struct Stat {
  double common = 0, eff = 0, share = 0;
  size_t count = 0, all = 0;
};

static Stat Score(const std::vector<size_t> &sizes, size_t sample) {
  Stat s;
  s.all = sizes.size();
  const size_t min_size = (sample + 99) / 100;
  size_t in = 0;
  double h = 0;
  for (size_t n : sizes) {
    double q = n * 1.0 / sample;
    h -= q * std::log(q);
    if (n >= min_size) s.count++, in += n;
  }
  s.eff = std::exp(h);
  if (in) {
    double hc = 0;
    for (size_t n : sizes)
      if (n >= min_size) hc -= (n * 1.0 / in) * std::log(n * 1.0 / in);
    s.common = std::exp(hc);
  }
  s.share = in * 1.0 / sample;
  return s;
}

int main(int argc, char **argv) {
  printf("soup,programs,common_families,common_count,common_share,"
         "families_all,mirror_families,mirror_count,mirror_share,"
         "mirror_families_all\n");
  for (int a = 1; a < argc; a++) {
    FILE *f = fopen(argv[a], "rb");
    if (!f) return perror(argv[a]), 1;
    size_t header[3];
    if (fread(header, sizeof(size_t), 3, f) != 3) return 1;
    const size_t n = header[1];
    std::vector<uint8_t> soup(n * T);
    if (fread(soup.data(), 1, soup.size(), f) != soup.size()) return 1;
    fclose(f);
    const size_t sample = std::min(n, kSample), stride = n / sample;
    std::vector<Code> fwd(sample), rev(sample);
    for (size_t s = 0; s < sample; s++) {
      const uint8_t *p = &soup[s * stride * T];
      uint8_t m[T];
      for (int i = 0; i < T; i++) m[i] = p[T - 1 - i];
      fwd[s] = RunningCode(p);
      rev[s] = RunningCode(m);
    }
    std::vector<size_t> f1, s1, f2, s2;
    for (size_t s = 0; s < sample; s++) {
      bool placed = false;
      for (size_t k = 0; k < f1.size() && !placed; k++)
        if (Near(fwd[s], fwd[f1[k]])) s1[k]++, placed = true;
      if (!placed) f1.push_back(s), s1.push_back(1);
      placed = false;
      for (size_t k = 0; k < f2.size() && !placed; k++)
        if (Near(fwd[s], fwd[f2[k]]) || Near(rev[s], fwd[f2[k]]) ||
            Near(fwd[s], rev[f2[k]]))
          s2[k]++, placed = true;
      if (!placed) f2.push_back(s), s2.push_back(1);
    }
    Stat o = Score(s1, sample), m = Score(s2, sample);
    printf("%s,%zu,%.2f,%zu,%.3f,%zu,%.2f,%zu,%.3f,%zu\n", argv[a], n,
           o.common, o.count, o.share, o.all, m.common, m.count, m.share,
           m.all);
  }
  return 0;
}
