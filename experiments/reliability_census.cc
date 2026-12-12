// Reliability census (scout, Dec 12 2026): one fitness-like score per saved
// soup, from single meetings run offline with the simulator's interpreter.
//
// For each of PAIRS draws: programs A (first), B (second) and C are picked
// at random from the whole soup. Four numbers are counted:
//   first        A replaces B                       (clean meeting)
//   fertile      ... and the copy then replaces C when it goes first
//   m_first      same as first, after ONE random byte of A was changed
//   m_fertile    same as fertile, for the mutated A
// "Replaces" = class "first" of experiments/pair_census_summary.py (75% =
// 48 of 64 bytes, best cyclic shift, forwards or mirrored).
// score = fertile share at the simulator's mutation rate:
//   (1-U) * fertile + U * m_fertile,  U = 1 - (1 - 1/4096)^64
//
// Build (repo root):
//   g++ -std=c++17 -O3 -fopenmp -xc++ -I. experiments/reliability_census.cc \
//       -o bin/reliability_census
// Usage: reliability_census [PAIRS=2000000] [SEED=1] SOUP.dat [SOUP.dat ...]
//   (PAIRS and SEED are read from the environment: PAIRS=..., SEED=...)
// Prints one CSV row per soup. Results do not depend on the thread count.
#define BFF_NO_REGISTER
#include "bff.inc.h"

#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace {
const char *Bff::name() { return "bff_noheads"; }
}  // namespace

static const int T = kSingleTapeSize;
static const size_t kSteps = 8 * 1024;  // as MutateAndRunPrograms
static const int kCut = 48;

static uint64_t Mix(uint64_t x) {
  x += 0x9E3779B97F4A7C15ULL;
  x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9ULL;
  x = (x ^ (x >> 27)) * 0x94D049BB133111EBULL;
  return x ^ (x >> 31);
}

static int Same(const uint8_t *a, const uint8_t *b) {
  int n = 0;
  for (int i = 0; i < T; i++) n += a[i] == b[i];
  return n;
}
static int Best(const uint8_t *a, const uint8_t *b) {
  int best = 0;
  for (int rev = 0; rev < 2; rev++)
    for (int s = 0; s < T; s++) {
      int n = 0;
      for (int i = 0; i < T; i++)
        n += a[i] == b[rev ? (T - 1 - i + s) % T : (i + s) % T];
      best = std::max(best, n);
    }
  return best;
}

enum Cls { kUnchanged, kFirst, kSecond, kBoth, kMinor, kDamage, kNumCls };

// Runs A (first) with B (second); returns the class and the new second half.
static Cls Meet(const uint8_t *A, const uint8_t *B, uint8_t *B2out) {
  uint8_t tape[2 * T];
  memcpy(tape, A, T);
  memcpy(tape + T, B, T);
  Bff::Evaluate(tape, kSteps, false);
  const uint8_t *A2 = tape, *B2 = tape + T;
  if (B2out) memcpy(B2out, B2, T);
  const int ca = T - Same(A, A2), cb = T - Same(B, B2);
  if (ca == 0 && cb == 0) return kUnchanged;
  const int ab = Best(A, B);
  const int a2a = Best(A2, A), b2b = Best(B2, B);
  bool first = false, second = false;
  if (cb > 0 && a2a >= kCut) {
    const int b2a = Best(B2, A);
    first = b2a >= kCut && b2a > ab;
  }
  if (ca > 0 && b2b >= kCut) {
    const int a2b = Best(A2, B);
    second = a2b >= kCut && a2b > ab;
  }
  if (first && second) return kBoth;
  if (first) return kFirst;
  if (second) return kSecond;
  if (a2a >= kCut && b2b >= kCut) return kMinor;
  return kDamage;
}

int main(int argc, char **argv) {
  const char *ep = getenv("PAIRS"), *es = getenv("SEED");
  const long pairs = ep ? atol(ep) : 2000000;
  const uint64_t seed = es ? strtoull(es, nullptr, 10) : 1;
  if (argc < 2) {
    fprintf(stderr, "usage: [PAIRS=N] [SEED=S] %s SOUP.dat ...\n", argv[0]);
    return 1;
  }
  const double U = 1 - std::pow(1 - 1.0 / 4096, T);
  printf("soup,programs,pairs,seed,unchanged,first,second,both,minor,damage,"
         "fertile,m_unchanged,m_first,m_second,m_both,m_minor,m_damage,"
         "m_fertile,first_pct,fertile_pct,m_first_pct,m_fertile_pct,"
         "score_pct\n");
  for (int f = 1; f < argc; f++) {
    FILE *fp = fopen(argv[f], "rb");
    if (!fp) return perror(argv[f]), 1;
    size_t header[3];
    if (fread(header, sizeof(size_t), 3, fp) != 3) return 1;
    const size_t n = header[1];
    std::vector<uint8_t> soup(n * T);
    if (fread(soup.data(), 1, soup.size(), fp) != soup.size()) {
      fprintf(stderr, "%s: short soup file\n", argv[f]);
      return 1;
    }
    fclose(fp);
    long c[kNumCls] = {}, m[kNumCls] = {}, fert = 0, mfert = 0;
#pragma omp parallel for schedule(dynamic, 4096) \
    reduction(+ : c[:kNumCls], m[:kNumCls], fert, mfert)
    for (long i = 0; i < pairs; i++) {
      const uint64_t base = Mix(seed * 0x100000001B3ULL + i);
      size_t a = Mix(base + 1) % n, b = Mix(base + 2) % (n - 1);
      if (b >= a) b++;
      const size_t k = Mix(base + 3) % n;
      const uint8_t *A = &soup[a * T], *B = &soup[b * T], *C = &soup[k * T];
      uint8_t child[T];
      Cls r = Meet(A, B, child);
      c[r]++;
      if (r == kFirst && Meet(child, C, nullptr) == kFirst) fert++;
      uint8_t Am[T];
      memcpy(Am, A, T);
      const uint64_t mu = Mix(base + 4);
      Am[mu % T] ^= 1 + (mu >> 8) % 255;  // always a different byte value
      r = Meet(Am, B, child);
      m[r]++;
      if (r == kFirst && Meet(child, C, nullptr) == kFirst) mfert++;
    }
    const double P = pairs;
    printf("%s,%zu,%ld,%llu", argv[f], n, pairs, (unsigned long long)seed);
    for (int j = 0; j < kNumCls; j++) printf(",%ld", c[j]);
    printf(",%ld", fert);
    for (int j = 0; j < kNumCls; j++) printf(",%ld", m[j]);
    printf(",%ld", mfert);
    printf(",%.4f,%.4f,%.4f,%.4f,%.4f\n", 100 * c[kFirst] / P, 100 * fert / P,
           100 * m[kFirst] / P, 100 * mfert / P,
           100 * ((1 - U) * fert / P + U * mfert / P));
    fflush(stdout);
  }
  return 0;
}
