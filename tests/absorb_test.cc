// E009 measurement and mechanism check, on the CPU.
// Usage (from the repo root): tests/absorb_test.sh
//
// 1. Fingerprints: for 64-byte programs with absorb off, bff_absorb's
//    fingerprint equals E008's (FingerprintOne on bff_noheads).
// 2. Families: a hand-built sample of two running codes, each copy differing
//    from its type in up to 20% of positions, gives 2 families and an
//    effective number of 2.
// 3. Effective number on a known split (1 big family + 3 small ones).
// 4. Multi-part check: a fused program running code in both parts counts; a
//    fused program running code in one part does not.
// 5. Mechanism: absorb keeps both programs (length 128, junction at 64);
//    insert and delete change the right program's length; nothing happens
//    with absorb off.
#include "../bff_absorb.cu"

#include <cstdio>

static int failures = 0;
#define EXPECT(cond, ...)                 \
  do {                                    \
    if (!(cond)) {                        \
      failures++;                         \
      printf("FAIL: " __VA_ARGS__);       \
      printf("\n");                       \
    } else {                              \
      printf("ok:   " __VA_ARGS__);       \
      printf("\n");                       \
    }                                     \
  } while (0)

int main() {
  // 1. Fingerprints match E008's on random 64-byte programs.
  {
    const size_t n = 512;
    std::vector<uint8_t> slots(n * kSlot, 0), flat(n * kSingleTapeSize);
    std::vector<uint16_t> lens(n, 64);
    for (size_t i = 0; i < n * kSingleTapeSize; i++) {
      // Bias towards command bytes so plenty of code runs.
      const char *cmds = "[]+-.,<>{}";
      uint64_t r = SplitMix64(1234 + i);
      flat[i] = (r & 1) ? cmds[(r >> 8) % 10] : (uint8_t)(r >> 16);
    }
    for (size_t i = 0; i < n; i++) {
      memcpy(&slots[i * kSlot], &flat[i * kSingleTapeSize], kSingleTapeSize);
    }
    std::vector<uint8_t> fa(n * 2 * kSlot), fb(n * 2 * kSingleTapeSize);
    RUN(n, 1, AbsorbFingerprints, slots.data(), lens.data(), n, (size_t)1,
        false, fa.data());
    RUN(n, 1, RunFingerprints<Bff>, flat.data(), n, (size_t)1, fb.data());
    size_t mismatched = 0, ran = 0;
    for (size_t i = 0; i < n; i++) {
      for (int p = 0; p < kSingleTapeSize; p++) {
        uint8_t ma = fa[i * 2 * kSlot + p], va = fa[i * 2 * kSlot + kSlot + p];
        uint8_t mb = fb[i * 2 * kSingleTapeSize + p];
        uint8_t vb = fb[i * 2 * kSingleTapeSize + kSingleTapeSize + p];
        mismatched += (ma != mb) || (va != vb);
        ran += ma;
      }
    }
    EXPECT(mismatched == 0 && ran > 0,
           "fingerprints equal E008's on %zu programs (%zu positions ran, "
           "%zu mismatches)", n, ran, mismatched);
  }

  const size_t sample = 2048;
  auto empty_juncs = std::vector<uint16_t>(sample * kJStride, 0);

  // 2. Two running codes of 40 positions; every copy changes up to 8 values.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    for (size_t s = 0; s < sample; s++) {
      uint8_t *fp = &fps[s * 2 * kSlot];
      bool type_b = s % 2;
      for (int k = 0; k < 40; k++) {
        int p = type_b ? 100 + 2 * k : k;  // disjoint positions
        fp[p] = 1;
        fp[kSlot + p] = type_b ? 200 + k : 10 + k;
      }
      // 0 to 8 = up to 20%. The first copy of each type (the family's
      // founder in greedy grouping) is exact; noisy founders can split a
      // family, as in E007/E008's grouping.
      int flips = s < 2 ? 0 : SplitMix64(99 + s) % 9;
      for (int f = 0; f < flips; f++) {
        int k = (SplitMix64(1000 * s + f) % 40);
        int p = type_b ? 100 + 2 * k : k;
        fp[kSlot + p] ^= 0x55;
      }
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), empty_juncs.data(), sample);
    EXPECT(st.families_all == 2, "two types with <=20%% noise: %zu families "
           "(want 2)", st.families_all);
    EXPECT(std::fabs(st.eff_families - 2.0) < 1e-9,
           "effective number %.6f (want 2)", st.eff_families);
    EXPECT(st.sample_fused_share == 0 && st.multi_part_share == 0,
           "no junctions: fused share 0, multi-part share 0");
  }

  // 2b. Same two types but copies differ in 12 of 40 positions (30%): each
  // copy is no longer within 25% of its founder, so many more families.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    for (size_t s = 0; s < sample; s++) {
      uint8_t *fp = &fps[s * 2 * kSlot];
      for (int k = 0; k < 40; k++) {
        fp[k] = 1;
        fp[kSlot + k] = 10 + k;
      }
      for (int f = 0; f < 12; f++) {  // 12 distinct positions, unique values
        int k = (s * 7 + f * 3) % 40;
        fp[kSlot + k] = 100 + (s * 13 + f) % 150;
      }
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), empty_juncs.data(), sample);
    EXPECT(st.families_all > 2, "copies 30%% apart split into %zu families "
           "(want more than 2)", st.families_all);
  }

  // 3. Known split: 1987 copies of one code, 3 codes with 20 copies each,
  // 1 code with 1 copy: shares .9702/.0098x3/.0005.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    for (size_t s = 0; s < sample; s++) {
      int type = s < 1987 ? 0 : s < 2007 ? 1 : s < 2027 ? 2 : s < 2047 ? 3 : 4;
      uint8_t *fp = &fps[s * 2 * kSlot];
      for (int k = 0; k < 10; k++) {
        fp[type * 20 + k] = 1;
        fp[kSlot + type * 20 + k] = 1 + type;
      }
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), empty_juncs.data(), sample);
    double want = 0;
    for (double c : {1987.0, 20.0, 20.0, 20.0, 1.0}) {
      want -= c / sample * std::log(c / sample);
    }
    want = std::exp(want);
    EXPECT(st.families_all == 5 && std::fabs(st.eff_families - want) < 1e-9,
           "known split: %zu families, effective %.4f (want 5, %.4f)",
           st.families_all, st.eff_families, want);
    EXPECT(st.run_families_exact == 1,
           "exact families holding >= 1%%: %zu (want 1: 20 of 2048 is "
           "under 1%%)", st.run_families_exact);
  }

  // 3b. Common families (noise-proof variety). Known split from test 3: only
  // the 1987-copy family holds >= 1% (21 of 2048), so common = 1 family.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    for (size_t s = 0; s < sample; s++) {
      int type = s < 1987 ? 0 : s < 2007 ? 1 : s < 2027 ? 2 : s < 2047 ? 3 : 4;
      uint8_t *fp = &fps[s * 2 * kSlot];
      for (int k = 0; k < 10; k++) {
        fp[type * 20 + k] = 1;
        fp[kSlot + type * 20 + k] = 1 + type;
      }
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), empty_juncs.data(), sample);
    EXPECT(st.common_count == 1 && std::fabs(st.common_families - 1) < 1e-9 &&
               std::fabs(st.common_share - 1987.0 / sample) < 1e-6,
           "common families on known split: %zu, effective %.4f, share %.4f "
           "(want 1, 1, %.4f)", st.common_count, st.common_families,
           st.common_share, 1987.0 / sample);
  }
  // 3c. Every program its own family (a random-like soup): eff_families is
  // the sample size, common_families is 0.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    for (size_t s = 0; s < sample; s++) {
      uint8_t *fp = &fps[s * 2 * kSlot];
      for (int k = 0; k < 8; k++) {
        fp[k] = 1;
        fp[kSlot + k] = (uint8_t)(SplitMix64(s * 8 + k) | 1);
      }
      fp[8] = 1;  // make every code distinct beyond 25%: unique id bytes
      fp[kSlot + 8] = s & 0xFF;
      fp[9] = 1;
      fp[kSlot + 9] = (s >> 8) | 0x80;
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), empty_juncs.data(), sample);
    EXPECT(st.eff_families > 1000 && st.common_count == 0 &&
               st.common_families == 0 && st.common_share == 0,
           "all-unique sample: eff_families %.1f, common families %zu, "
           "effective %.1f (want >1000, 0, 0)", st.eff_families,
           st.common_count, st.common_families);
  }
  // 3d. Four equal kinds of 500 plus 48 one-off programs: common = 4.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    for (size_t s = 0; s < sample; s++) {
      uint8_t *fp = &fps[s * 2 * kSlot];
      if (s < 2000) {
        int type = s / 500;
        for (int k = 0; k < 10; k++) {
          fp[type * 20 + k] = 1;
          fp[kSlot + type * 20 + k] = 1 + type;
        }
      } else {
        for (int k = 0; k < 4; k++) {
          fp[100 + k] = 1;
          fp[kSlot + 100 + k] = (uint8_t)(s * 4 + k);
        }
      }
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), empty_juncs.data(), sample);
    EXPECT(st.common_count == 4 && std::fabs(st.common_families - 4) < 1e-9 &&
               st.eff_families > 4.5,
           "4 kinds + 48 one-offs: common %zu, effective %.4f, eff_families "
           "%.2f (want 4, 4, >4.5)", st.common_count, st.common_families,
           st.eff_families);
  }

  // 4. Multi-part: junction at 64. Sample 0 runs bytes 3-20 and 70-85 (both
  // parts); sample 1 runs only 3-20; the rest are not fused.
  {
    std::vector<uint8_t> fps(sample * 2 * kSlot, 0);
    std::vector<uint16_t> juncs(sample * kJStride, 0);
    for (size_t s = 0; s < sample; s++) {
      uint8_t *fp = &fps[s * 2 * kSlot];
      for (int p = 3; p <= 20; p++) fp[p] = 1, fp[kSlot + p] = '+';
      if (s == 0) {
        for (int p = 70; p <= 85; p++) fp[p] = 1, fp[kSlot + p] = '-';
      }
      if (s < 2) {
        juncs[s * kJStride] = 1;
        juncs[s * kJStride + 1] = 64;
      }
    }
    AbsorbSampleStats st =
        AbsorbComputeSampleStats(fps.data(), juncs.data(), sample);
    EXPECT(std::fabs(st.multi_part_share - 1.0 / sample) < 1e-7,
           "multi-part share %.6f (want 1/2048)", st.multi_part_share);
    EXPECT(std::fabs(st.sample_fused_share - 2.0 / sample) < 1e-7,
           "fused share %.6f (want 2/2048)", st.sample_fused_share);
  }

  // 5. Mechanism.
  size_t last_cross = 0;
  auto meeting = [](const std::vector<uint8_t> &a,
                    const std::vector<uint8_t> &b) {
    Meeting m;
    memset(&m, 0, sizeof(m));
    m.la = a.size();
    m.lb = b.size();
    memcpy(m.tape, a.data(), a.size());
    memcpy(m.tape + a.size(), b.data(), b.size());
    return m;
  };
  std::vector<uint8_t> z64(64, 0);
  {
    std::vector<uint8_t> a = z64;
    a[0] = kAbsorbByte;
    Meeting m = meeting(a, z64);
    RunMeeting(m, true, 512, kAbsorbSteps, &last_cross);
    EXPECT(m.absorbed && m.la + m.lb == 128 && m.n_abs == 1,
           "absorb on: absorbed, strip kept at 128 bytes");
    std::vector<uint16_t> out(kJStride);
    int all[2] = {m.la};
    StoreJunctions(all, 1, 128, out.data());
    EXPECT(out[0] == 1 && out[1] == 64, "junction recorded at byte 64");
    Meeting off = meeting(a, z64);
    RunMeeting(off, false, 512, kAbsorbSteps, &last_cross);
    EXPECT(!off.absorbed && off.la == 64 && off.lb == 64,
           "absorb off: nothing happens");
    Meeting capped = meeting(a, z64);
    RunMeeting(capped, true, 100, kAbsorbSteps, &last_cross);
    EXPECT(!capped.absorbed, "absorb over the length cap: nothing happens");
  }
  {
    std::vector<uint8_t> a = z64;
    a[0] = kInsertByte;  // head0 at 0: duplicates byte 0 of A
    a[1] = '+';
    Meeting m = meeting(a, z64);
    RunMeeting(m, true, 512, kAbsorbSteps, &last_cross);
    EXPECT(m.la == 65 && m.lb == 64 && m.tape[1] == kInsertByte &&
           m.tape[2] == '+',
           "insert: A grows to 65 by duplicating the byte under head0");
    EXPECT(m.tape[0] == kInsertByte + 1,
           "insert: execution continued after the inserted byte ('+' ran)");
  }
  {
    std::vector<uint8_t> a = z64;
    a[0] = '<';  // head0 -> -1 -> wraps to 127 (last byte of B)
    a[1] = kDeleteByte;
    std::vector<uint8_t> b = z64;
    b[63] = 'x';
    Meeting m = meeting(a, b);
    RunMeeting(m, true, 512, kAbsorbSteps, &last_cross);
    EXPECT(m.la == 64 && m.lb == 63, "delete with head0 in B: B shrinks to 63");
    Meeting off = meeting(a, b);
    RunMeeting(off, false, 512, kAbsorbSteps, &last_cross);
    EXPECT(off.la == 64 && off.lb == 64, "delete with absorb off: nothing");
  }
  {
    std::vector<uint8_t> a(1, kDeleteByte);  // a 1-byte program
    Meeting m = meeting(a, z64);
    RunMeeting(m, true, 512, kAbsorbSteps, &last_cross);
    EXPECT(m.la == 1, "delete never shrinks a program below 1 byte");
  }
  // 6. E010: step budget and the last cross-program write. A hand-written
  // bff_noheads replicator that copies itself onto its partner; its last
  // write into the partner is step 962 (worked out by hand simulation).
  {
    const char code[] = "@\0[->+<}]>[-<+>]<.>}.>}[.>}]>]";
    std::vector<uint8_t> a(64, 'a');
    memcpy(a.data(), code, sizeof(code) - 1);
    std::vector<uint8_t> b(64, 'x');
    Meeting m = meeting(a, b);
    RunMeeting(m, false, 512, kAbsorbSteps, &last_cross);
    EXPECT(memcmp(m.tape + 64, a.data(), 64) == 0 && last_cross == 962,
           "full budget: partner becomes a copy, last cross write at step 962");
    Meeting lean = meeting(a, b);
    RunMeeting(lean, false, 512, 800, &last_cross);
    EXPECT(memcmp(lean.tape + 64, a.data(), 64) != 0 && last_cross > 0 &&
               last_cross <= 800,
           "budget 800: copy cut off, last cross write within the budget");
    Meeting idle = meeting(b, b);
    RunMeeting(idle, false, 512, kAbsorbSteps, &last_cross);
    EXPECT(last_cross == 0, "no write command: last cross write is 0");
  }
  printf("\n%s (%d failures)\n", failures ? "FAILED" : "ALL PASSED", failures);
  return failures ? 1 : 0;
}
