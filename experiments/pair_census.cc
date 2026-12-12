// E012 pair-outcome census: run single meetings between programs of a saved
// soup, offline, with the simulator's own interpreter (bff.inc.h), and write
// what each meeting did. No mutation, no soup update.
//
// Build (repo root):
//   g++ -std=c++17 -O3 -xc++ -I. experiments/pair_census.cc -o bin/pair_census
// Usage: pair_census SOUP.dat OUT_PREFIX [PAIRS=100000] [SEED=1]
// Writes OUT_PREFIX.fam.csv (sampled programs and their running-code family,
// same sampling and grouping as common_families) and OUT_PREFIX.meet.csv, one
// row per meeting: first program A, second program B, A' and B' after.
#define BFF_NO_REGISTER
#include "bff.inc.h"

#include <algorithm>
#include <random>
#include <vector>

namespace {
const char *Bff::name() { return "bff_noheads"; }
}  // namespace

static const int T = kSingleTapeSize;
static const size_t kSteps = 8 * 1024;  // as MutateAndRunPrograms
static const size_t kSample = 2048;     // kFamilySample

using Code = std::vector<std::pair<uint16_t, uint8_t>>;

// Running code of a program run alone (second half zeros), as
// AbsorbFingerprints with absorb off.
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
    if (ran && here < T && !seen[here]) {
      seen[here] = true;
      val[here] = byte;
    }
    if (pos < 0) break;
    pos++;
    if (pos >= 2 * T) break;
  }
  Code c;
  for (int p = 0; p < T; p++)
    if (seen[p]) c.push_back({(uint16_t)p, val[p]});
  return c;
}

static size_t Dist(const Code &a, const Code &b, size_t limit) {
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
  return d;
}

static int Same(const uint8_t *a, const uint8_t *b) {  // aligned matches
  int n = 0;
  for (int i = 0; i < T; i++) n += a[i] == b[i];
  return n;
}
// Best match over every cyclic shift, forwards (rev = false) or with b read
// backwards (rev = true). Plateau replicators are near-palindromes that copy
// in reverse, so a copy is usually the mirror image of its source.
static int BestDir(const uint8_t *a, const uint8_t *b, bool rev) {
  int best = 0;
  for (int s = 0; s < T; s++) {
    int n = 0;
    for (int i = 0; i < T; i++)
      n += a[i] == b[rev ? (T - 1 - i + s) % T : (i + s) % T];
    best = std::max(best, n);
  }
  return best;
}
static int Best(const uint8_t *a, const uint8_t *b) {
  return std::max(BestDir(a, b, false), BestDir(a, b, true));
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: %s SOUP.dat OUT_PREFIX [PAIRS] [SEED]\n", argv[0]);
    return 1;
  }
  const size_t pairs = argc > 3 ? strtoull(argv[3], nullptr, 10) : 100000;
  const size_t seed = argc > 4 ? strtoull(argv[4], nullptr, 10) : 1;
  FILE *f = fopen(argv[1], "rb");
  if (!f) return perror(argv[1]), 1;
  size_t header[3];
  if (fread(header, sizeof(size_t), 3, f) != 3) return 1;
  const size_t n = header[1];
  std::vector<uint8_t> soup(n * T);
  if (fread(soup.data(), 1, soup.size(), f) != soup.size()) {
    fprintf(stderr, "short soup file (is this a %d-byte build?)\n", T);
    return 1;
  }
  fclose(f);
  const size_t sample = std::min(n, kSample), stride = n / sample;

  std::vector<Code> codes(sample);
  std::vector<int> fam(sample);
  std::vector<size_t> founders;
  for (size_t s = 0; s < sample; s++) {
    codes[s] = RunningCode(&soup[s * stride * T]);
    bool placed = false;
    for (size_t k = 0; k < founders.size() && !placed; k++) {
      const Code &a = codes[s], &b = codes[founders[k]];
      size_t limit = std::max(a.size(), b.size()) / 4;
      if (Dist(a, b, limit) <= limit) fam[s] = k, placed = true;
    }
    if (!placed) fam[s] = founders.size(), founders.push_back(s);
  }
  std::string p = argv[2];
  FILE *ff = fopen((p + ".fam.csv").c_str(), "w");
  fprintf(ff, "s,index,family,run_len,has_push,has_pull\n");
  for (size_t s = 0; s < sample; s++) {
    bool push = false, pull = false;
    for (auto [pos, v] : codes[s]) push |= v == '.', pull |= v == ',';
    fprintf(ff, "%zu,%zu,%d,%zu,%d,%d\n", s, s * stride, fam[s],
            codes[s].size(), push, pull);
  }
  fclose(ff);

  FILE *fm = fopen((p + ".meet.csv").c_str(), "w");
  // kind: pair = two sampled programs; self = a program and an exact copy;
  // noiseB / noiseA = sampled program first / second, random partner.
  // a, b = sample ids (-1 = random program). *_al aligned matches of 64,
  // *_best best cyclic shift, forwards or mirrored; *_fwd forwards only. a2/b2 = programs after the meeting.
  fprintf(fm, "kind,a,b,ops,chg_a,chg_b,ab_best,a2a_best,b2b_best,a2b_best,"
              "b2a_best,a2b_al,b2a_al,a2b_fwd,b2a_fwd\n");
  std::mt19937_64 rng(seed);
  auto meet = [&](const char *kind, long a, long b, const uint8_t *A,
                  const uint8_t *B) {
    uint8_t tape[2 * T];
    memcpy(tape, A, T);
    memcpy(tape + T, B, T);
    size_t ops = Bff::Evaluate(tape, kSteps, false);
    const uint8_t *A2 = tape, *B2 = tape + T;
    fprintf(fm, "%s,%ld,%ld,%zu,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n", kind, a, b, ops,
            T - Same(A, A2), T - Same(B, B2), Best(A, B), Best(A2, A),
            Best(B2, B), Best(A2, B), Best(B2, A), Same(A2, B), Same(B2, A),
            BestDir(A2, B, false), BestDir(B2, A, false));
  };
  auto prog = [&](size_t s) { return &soup[s * stride * T]; };
  for (size_t i = 0; i < pairs; i++) {
    size_t a = rng() % sample, b = rng() % (sample - 1);
    if (b >= a) b++;
    meet("pair", a, b, prog(a), prog(b));
  }
  uint8_t noise[T];
  for (size_t s = 0; s < sample; s++) {
    meet("self", s, s, prog(s), prog(s));
    for (int r = 0; r < 2; r++) {
      for (int i = 0; i < T; i++) noise[i] = rng() & 0xFF;
      meet("noiseB", s, -1, prog(s), noise);
      for (int i = 0; i < T; i++) noise[i] = rng() & 0xFF;
      meet("noiseA", -1, s, noise, prog(s));
    }
  }
  fclose(fm);
  fprintf(stderr, "%s: %zu programs, %zu sampled, %zu families, %zu pairs\n",
          argv[1], n, sample, founders.size(), pairs);
  return 0;
}
