// E008 measurement check (CPU only). Builds a hand-written BFF self-replicator,
// checks that it copies itself onto a blank partner, and checks the running-
// code fingerprint:
//   1. scrambling the replicator's never-run bytes leaves the fingerprint the
//      same (scrambled with random non-zero bytes: a zero byte would end the
//      copy loop early, which really is different behaviour);
//   2. a different replicator gets a different fingerprint;
//   3. a sample made of scrambled copies of A and B counts as 2 running-code
//      families, while the byte rulers see many more.
// Build and run: tests/fingerprint_test.sh
#include "../bff.inc.h"

#include <random>

namespace {
const char *Bff::name() { return "bff_noheads_fingerprint_test"; }

// Copier: byte 0 holds size/2. It is copied to the far end of the tape and
// counted down to move head 1 forward by size; then [.>}] copies the program
// onto the partner and keeps going round until the step budget runs out, so
// every byte after the loop never runs.
std::vector<uint8_t> Replicator(bool variant) {
  std::string code = variant ? "{.<}[}-}]>[.>}.>}]" : "{.<}[-}}]>[.>}]";
  std::vector<uint8_t> p;
  p.push_back(kSingleTapeSize / 2);
  for (char c : code) p.push_back(c);
  while (p.size() < kSingleTapeSize) p.push_back('a' + p.size() % 26);
  return p;
}

size_t CodeLen(bool variant) { return variant ? 19 : 16; }

std::vector<uint8_t> Fingerprint(const std::vector<uint8_t> &prog) {
  std::vector<uint8_t> fp(2 * kSingleTapeSize);
  FingerprintOne<Bff>(prog.data(), fp.data());
  return fp;
}

bool Copies(const std::vector<uint8_t> &prog) {
  uint8_t tape[2 * kSingleTapeSize] = {};
  for (size_t i = 0; i < kSingleTapeSize; i++) tape[i] = prog[i];
  Bff::Evaluate(tape, kFingerprintSteps, false);
  for (size_t i = 0; i < kSingleTapeSize; i++)
    if (tape[kSingleTapeSize + i] != prog[i]) return false;
  return true;
}

std::vector<uint8_t> Scramble(std::vector<uint8_t> p, size_t from,
                              std::mt19937 &rng) {
  for (size_t i = from; i < p.size(); i++) p[i] = 1 + rng() % 255;
  return p;
}
}  // namespace

int main() {
  int failures = 0;
  auto check = [&](bool ok, const char *what) {
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
  };
  printf("program length %d bytes\n", kSingleTapeSize);
  std::mt19937 rng(8);
  auto a = Replicator(false), b = Replicator(true);
  check(Copies(a), "replicator A copies itself onto a blank partner");
  check(Copies(b), "replicator B copies itself onto a blank partner");
  auto fa = Fingerprint(a), fb = Fingerprint(b);
  size_t ran = 0;
  for (size_t i = 0; i < kSingleTapeSize; i++) ran += fa[i];
  printf("      A: %zu of %d bytes ran\n", ran, kSingleTapeSize);
  check(ran == CodeLen(false) - 1 && fa[0] == 0,
        "A: exactly its 15 command bytes ran (byte 0 is data, the junk never ran)");
  bool same = true;
  for (int t = 0; t < 1000; t++) {
    auto s = Scramble(a, CodeLen(false), rng);
    same &= Copies(s) && Fingerprint(s) == fa;
  }
  check(same, "1000 junk scrambles of A: still copies, same fingerprint");
  check(fa != fb, "A and B have different fingerprints");

  // A sample of 2048 programs: 1024 scrambled A, 1024 scrambled B.
  const size_t n = 2048;
  std::vector<uint8_t> soup(n * kSingleTapeSize);
  for (size_t i = 0; i < n; i++) {
    auto p = i % 2 ? Scramble(b, CodeLen(true), rng)
                   : Scramble(a, CodeLen(false), rng);
    std::copy(p.begin(), p.end(), soup.begin() + i * kSingleTapeSize);
  }
  std::vector<uint8_t> fps(n * 2 * kSingleTapeSize);
  for (size_t i = 0; i < n; i++) {
    IndexThreadLocal() = i;
    RunFingerprints<Bff>(soup.data(), n, 1, fps.data());
  }
  float top, empty, rtop, ftop;
  size_t run = CountRunFamilies(fps.data(), n, &top, &empty);
  size_t ruler = CountFamilies(soup.data(), n, kSingleTapeSize,
                               kSingleTapeSize / 4, &rtop);
  size_t fixed16 = CountFamilies(soup.data(), n, kSingleTapeSize, 16, &ftop);
  printf("      sample: running-code families %zu (top share %.3f), "
         "ruler-%d families %zu, fixed-16 families %zu\n",
         run, top, kSingleTapeSize / 4, ruler, fixed16);
  check(run == 2 && top == 0.5f && empty == 0.0f,
        "sample of scrambled A and B: 2 running-code families");
  // Every program differs from the others in most of its junk bytes, so the
  // length-scaled ruler finds no family reaching 1% of the sample. (At 32
  // bytes the fixed 16-byte ruler is wider than the junk, so it still groups.)
  check(ruler == 0, "length-scaled byte ruler counts no family at 1% (junk splits them)");
  printf("%s\n", failures ? "SOME CHECKS FAILED" : "ALL CHECKS PASSED");
  return failures ? 1 : 0;
}
