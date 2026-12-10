// E009 Absorb: BFF with variable-length programs that can absorb a whole
// partner and insert or delete single bytes.
//
// Starts from bff_noheads (heads start at 0, execution at byte 0) and adds
// three instruction bytes, active only with --absorb:
//   '@' absorb  if it runs during a meeting, the strip is not cut back: the
//               first program keeps all of it (A's code, then B's), if the
//               total fits in --max_len. B's slot is then refilled with a
//               copy of a random other program (a separate pass after all
//               meetings of the epoch), so the soup size stays fixed.
//   '^' insert  duplicates the byte under head0. The new byte belongs to the
//               program whose part head0 is in; nothing happens if that
//               program is already --max_len long.
//   '~' delete  removes the byte under head0 (from either program). Nothing
//               happens if that program is 1 byte long.
// Without --absorb these bytes are no-ops, as in bff_noheads, and every
// program stays 64 bytes long: the run is byte-for-byte stock bff_noheads.
//
// Every program keeps a list of junctions: positions where an absorbed part
// starts. Insert and delete shift them. They feed the "code runs in more than
// one original part" measure. At most 15 are kept per program.
//
// Programs live in fixed slots of kSlot bytes (build flag ABSORB_SLOT,
// default 512) with a length each. The soup handed to the statistics is the
// programs' bytes back to back, so with every length at 64 it is exactly the
// stock soup.

#define BFF_NO_REGISTER
#include "bff.inc.h"

#include <cmath>

#if CUBFF_TAPE_SIZE == 64  // only in the stock-length build

#ifndef CUBFF_ABSORB_SLOT
#define CUBFF_ABSORB_SLOT 512
#endif

namespace {

constexpr int kSlot = CUBFF_ABSORB_SLOT;
constexpr int kBaseLen = kSingleTapeSize;  // starting length, 64
constexpr int kMaxJunctions = 15;
constexpr int kJStride = kMaxJunctions + 1;  // [0] = count, then positions
static_assert(kSlot >= kBaseLen && kSlot <= 4096, "bad ABSORB_SLOT");
constexpr size_t kAbsorbSteps = 8 * 1024;  // as MutateAndRunPrograms

constexpr uint8_t kAbsorbByte = '@';
constexpr uint8_t kInsertByte = '^';
constexpr uint8_t kDeleteByte = '~';

// Counter slots.
constexpr int kStepBuckets = 14;  // floor(log2(step)), steps 1 to 8,192
enum {
  kCInsn, kCAbsorb, kCInsert, kCDelete, kCJOver,
  kCStepHist,  // E010: kStepBuckets slots, then one for "no cross write"
  kNumCounters = kCStepHist + kStepBuckets + 1
};

struct BffAbsorb : Bff {
  static const char *name() { return "bff_absorb"; }
};

__device__ __host__ inline int Wrap(int h, int len) {
  int r = h % len;
  return r < 0 ? r + len : r;
}

// Stock bff_noheads EvaluateOne with the strip length `len` in place of
// 2 * kSingleTapeSize.
__device__ __host__ inline bool StockStep(uint8_t *tape, int len, int &head0,
                                          int &head1, int &pc) {
  char cmd = tape[pc];
  switch (Bff::GetOpKind(cmd)) {
    case BffOp::kDec0:
      head0--;
      break;
    case BffOp::kInc0:
      head0++;
      break;
    case BffOp::kDec1:
      head1--;
      break;
    case BffOp::kInc1:
      head1++;
      break;
    case BffOp::kPlus:
      tape[head0]++;
      break;
    case BffOp::kMinus:
      tape[head0]--;
      break;
    case BffOp::kCopy01:
      tape[head1] = tape[head0];
      break;
    case BffOp::kCopy10:
      tape[head0] = tape[head1];
      break;
    case BffOp::kLoopStart:
      if (Bff::GetOpKind(tape[head0]) == BffOp::kNull) {
        size_t scanclosed = 1;
        pc++;
        for (; pc < len && scanclosed > 0; pc++) {
          if (Bff::GetOpKind(tape[pc]) == BffOp::kLoopEnd) scanclosed--;
          if (Bff::GetOpKind(tape[pc]) == BffOp::kLoopStart) scanclosed++;
        }
        pc--;
        if (scanclosed != 0) {
          pc = len;
        }
      }
      break;
    case BffOp::kLoopEnd:
      if (Bff::GetOpKind(tape[head0]) != BffOp::kNull) {
        size_t scanopen = 1;
        pc--;
        for (; pc >= 0 && scanopen > 0; pc--) {
          if (Bff::GetOpKind(tape[pc]) == BffOp::kLoopEnd) scanopen++;
          if (Bff::GetOpKind(tape[pc]) == BffOp::kLoopStart) scanopen--;
        }
        pc++;
        if (scanopen != 0) {
          pc = -1;
        }
      }
      break;
    default:
      return false;
  }
  return true;
}

// One meeting: A (la bytes) then B (lb bytes) on one strip.
struct Meeting {
  uint8_t tape[2 * kSlot];
  int la, lb;
  // Junctions in strip coordinates: A's (all < la) and B's (all >= la).
  int ja[kMaxJunctions], jb[kMaxJunctions];
  int nja, njb;
  bool absorbed;
  unsigned long long n_abs, n_ins, n_del;
};

__device__ __host__ inline void ShiftJunctions(int *j, int n, int at,
                                               int delta) {
  for (int k = 0; k < n; k++) {
    if (j[k] > at) j[k] += delta;
  }
}

// Runs the strip. Returns the number of steps that ran a command, as stock
// Evaluate does.
// `budget` is the step limit (stock: kAbsorbSteps; E010 lean seasons pass
// less). *last_cross gets the 1-based step of the last write command that
// ran in one program's part and wrote into the other's (0 = none); it is a
// read-out only and does not change the run.
__device__ __host__ inline size_t RunMeeting(Meeting &m, bool on,
                                             int max_len, size_t budget,
                                             size_t *last_cross) {
  size_t nskip = 0;
  int pos = 0, head0 = 0, head1 = 0;
  size_t i = 0;
  *last_cross = 0;
  for (; i < budget; i++) {
    const int len = m.la + m.lb;
    head0 = Wrap(head0, len);
    head1 = Wrap(head1, len);
    const uint8_t c = m.tape[pos];
    {
      const BffOp k = Bff::GetOpKind(c);
      int target = -1;
      if (k == BffOp::kPlus || k == BffOp::kMinus || k == BffOp::kCopy10) {
        target = head0;
      } else if (k == BffOp::kCopy01) {
        target = head1;
      }
      if (target >= 0 && (pos < m.la) != (target < m.la)) *last_cross = i + 1;
    }
    bool ran = true;
    bool stay = false;  // the delete removed the byte at pos: do not advance
    if (on && c == kAbsorbByte) {
      if (!m.absorbed && len <= max_len) {
        m.absorbed = true;
        m.n_abs++;
      }
    } else if (on && c == kInsertByte) {
      const int h = head0;
      const bool in_a = h < m.la;
      const int part = in_a ? m.la : m.lb;
      const bool fits = part < max_len && (!m.absorbed || len < max_len);
      if (fits) {
        for (int k = len; k > h; k--) m.tape[k] = m.tape[k - 1];
        if (in_a) m.la++; else m.lb++;
        ShiftJunctions(m.ja, m.nja, h, 1);
        ShiftJunctions(m.jb, m.njb, h, 1);
        if (pos >= h) pos++;
        if (head1 > h) head1++;
        m.n_ins++;
      }
    } else if (on && c == kDeleteByte) {
      const int h = head0;
      const bool in_a = h < m.la;
      const int part = in_a ? m.la : m.lb;
      if (part > 1) {
        for (int k = h; k < len - 1; k++) m.tape[k] = m.tape[k + 1];
        m.tape[len - 1] = 0;
        if (in_a) m.la--; else m.lb--;
        ShiftJunctions(m.ja, m.nja, h, -1);
        ShiftJunctions(m.jb, m.njb, h, -1);
        if (pos > h) {
          pos--;
        } else if (pos == h) {
          stay = true;
        }
        if (head1 > h) head1--;
        m.n_del++;
      }
    } else {
      ran = StockStep(m.tape, len, head0, head1, pos);
    }
    if (!ran) nskip++;
    if (pos < 0) {
      i++;
      break;
    }
    if (!stay) pos++;
    if (pos >= m.la + m.lb) {
      i++;
      break;
    }
  }
  return i - nskip;
}

// Keeps the junctions that are strictly inside (0, len), sorted and distinct,
// writes at most kMaxJunctions of them to out and returns how many it dropped.
__device__ __host__ inline int StoreJunctions(const int *j, int n, int len,
                                              uint16_t *out) {
  int tmp[2 * kMaxJunctions + 1];
  int cnt = 0;
  for (int k = 0; k < n; k++) {
    if (j[k] > 0 && j[k] < len) tmp[cnt++] = j[k];
  }
  // Insertion sort (at most 31 entries) and dedupe.
  for (int a = 1; a < cnt; a++) {
    int v = tmp[a], b = a - 1;
    while (b >= 0 && tmp[b] > v) {
      tmp[b + 1] = tmp[b];
      b--;
    }
    tmp[b + 1] = v;
  }
  int kept = 0, dropped = 0;
  for (int a = 0; a < cnt; a++) {
    if (a > 0 && tmp[a] == tmp[a - 1]) continue;
    if (kept < kMaxJunctions) {
      out[1 + kept++] = tmp[a];
    } else {
      dropped++;
    }
  }
  out[0] = kept;
  return dropped;
}

__global__ void AbsorbRunPairs(uint8_t *programs, uint16_t *lens,
                               uint16_t *juncs, const uint32_t *shuf_idx,
                               size_t seed, uint32_t mutation_prob,
                               unsigned long long *counters,
                               size_t num_programs, size_t num_indices,
                               bool on, int max_len, uint8_t *refill,
                               size_t budget, bool step_stats) {
  size_t index = GetIndex();
  if (2 * index >= num_programs) return;
  Meeting m;
  uint32_t p1 = shuf_idx[2 * index];
  uint32_t p2 = shuf_idx[2 * index + 1];
  m.la = lens[p1];
  m.lb = lens[p2];
  const int len = m.la + m.lb;
  for (int i = 0; i < m.la; i++) m.tape[i] = programs[(size_t)p1 * kSlot + i];
  for (int i = 0; i < m.lb; i++) {
    m.tape[m.la + i] = programs[(size_t)p2 * kSlot + i];
  }
  for (int i = len; i < 2 * kSlot; i++) m.tape[i] = 0;
  m.nja = juncs[(size_t)p1 * kJStride];
  m.njb = juncs[(size_t)p2 * kJStride];
  for (int k = 0; k < m.nja; k++) m.ja[k] = juncs[(size_t)p1 * kJStride + 1 + k];
  for (int k = 0; k < m.njb; k++) {
    m.jb[k] = m.la + juncs[(size_t)p2 * kJStride + 1 + k];
  }
  m.absorbed = false;
  m.n_abs = m.n_ins = m.n_del = 0;
  // Mutation. The first 128 positions use stock's random numbers, so with
  // two 64-byte programs this is exactly stock's mutation.
  for (int i = 0; i < len; i++) {
    uint64_t rng =
        i < 2 * kSingleTapeSize
            ? SplitMix64((num_programs * seed + index) * kSingleTapeSize * 2 +
                         i)
            : SplitMix64(SplitMix64(seed ^ 0xAB50AB50AB50AB50ULL) +
                         index * 2 * kSlot + i);
    uint8_t repl = rng & 0xFF;
    uint64_t prob_rng = (rng >> 8) & ((1ULL << 30) - 1);
    if (prob_rng < mutation_prob) {
      m.tape[i] = repl;
    }
  }
  size_t ops = 0;
  if (index < num_indices) {
    size_t last_cross = 0;
    ops = RunMeeting(m, on, max_len, budget, &last_cross);
    if (step_stats) {
      int b = kStepBuckets;  // no cross write
      if (last_cross > 0) {
        b = 0;
        while ((last_cross >> (b + 1)) != 0) b++;
        if (b >= kStepBuckets) b = kStepBuckets - 1;
      }
      IncreaseInsnCount(1, counters + kCStepHist + b);
    }
  }
  unsigned long long dropped = 0;
  const int nlen = m.la + m.lb;
  if (m.absorbed) {
    for (int i = 0; i < nlen; i++) programs[(size_t)p1 * kSlot + i] = m.tape[i];
    lens[p1] = nlen;
    int all[2 * kMaxJunctions + 1];
    int n = 0;
    for (int k = 0; k < m.nja; k++) all[n++] = m.ja[k];
    all[n++] = m.la;
    for (int k = 0; k < m.njb; k++) all[n++] = m.jb[k];
    dropped += StoreJunctions(all, n, nlen, juncs + (size_t)p1 * kJStride);
    refill[p2] = 1;
  } else {
    for (int i = 0; i < m.la; i++) programs[(size_t)p1 * kSlot + i] = m.tape[i];
    for (int i = 0; i < m.lb; i++) {
      programs[(size_t)p2 * kSlot + i] = m.tape[m.la + i];
    }
    lens[p1] = m.la;
    lens[p2] = m.lb;
    dropped += StoreJunctions(m.ja, m.nja, m.la, juncs + (size_t)p1 * kJStride);
    for (int k = 0; k < m.njb; k++) m.jb[k] -= m.la;
    dropped += StoreJunctions(m.jb, m.njb, m.lb, juncs + (size_t)p2 * kJStride);
  }
  IncreaseInsnCount(ops, counters + kCInsn);
  IncreaseInsnCount(m.n_abs, counters + kCAbsorb);
  IncreaseInsnCount(m.n_ins, counters + kCInsert);
  IncreaseInsnCount(m.n_del, counters + kCDelete);
  IncreaseInsnCount(dropped, counters + kCJOver);
}

// Refills the slot of every absorbed program with a copy of a random program
// that was not absorbed this epoch (those are not written here, so the pass
// has no races and gives the same result on CPU and GPU).
__global__ void AbsorbRefill(uint8_t *programs, uint16_t *lens,
                             uint16_t *juncs, const uint8_t *refill,
                             size_t num_programs, size_t seed) {
  size_t i = GetIndex();
  if (i >= num_programs || !refill[i]) return;
  size_t src = i;
  bool found = false;
  for (size_t k = 0; k < 64 && !found; k++) {
    src = SplitMix64(SplitMix64(seed ^ 0x5EEDF111ULL) + i * 64 + k) %
          num_programs;
    found = !refill[src];
  }
  if (!found) {  // practically never: a fresh random 64-byte program
    for (int j = 0; j < kBaseLen; j++) {
      programs[i * kSlot + j] =
          SplitMix64(SplitMix64(seed ^ 0xF111ULL) + i * kBaseLen + j) & 0xFF;
    }
    lens[i] = kBaseLen;
    juncs[i * kJStride] = 0;
    return;
  }
  const int l = lens[src];
  for (int j = 0; j < l; j++) programs[i * kSlot + j] = programs[src * kSlot + j];
  lens[i] = l;
  for (int k = 0; k < kJStride; k++) {
    juncs[i * kJStride + k] = juncs[src * kJStride + k];
  }
}

__global__ void AbsorbClearRefill(uint8_t *refill, size_t num_programs) {
  size_t i = GetIndex();
  if (i < num_programs) refill[i] = 0;
}

// Running-code fingerprint, as E008's FingerprintOne: the program is run
// alone against a blank partner of its own length, with no mutation, for the
// soup's step budget. fp[p] = 1 and fp[kSlot + p] = the byte's value when it
// first ran, for each of its own positions p that ran a command. With --absorb
// the three new bytes count as commands but do nothing here.
__global__ void AbsorbFingerprints(const uint8_t *programs,
                                   const uint16_t *lens, size_t sample,
                                   size_t stride, bool on, uint8_t *out) {
  size_t index = GetIndex();
  if (index >= sample) return;
  const size_t p = index * stride;
  uint8_t *fp = out + index * 2 * kSlot;
  for (int i = 0; i < 2 * kSlot; i++) fp[i] = 0;
  const int l = lens[p];
  const int len = 2 * l;
  uint8_t tape[2 * kSlot];
  for (int i = 0; i < len; i++) tape[i] = i < l ? programs[p * kSlot + i] : 0;
  int pos = 0, head0 = 0, head1 = 0;
  for (size_t i = 0; i < kAbsorbSteps; i++) {
    head0 = Wrap(head0, len);
    head1 = Wrap(head1, len);
    const int here = pos;
    const uint8_t byte = tape[pos];
    bool ran;
    if (on && (byte == kAbsorbByte || byte == kInsertByte ||
               byte == kDeleteByte)) {
      ran = true;
    } else {
      ran = StockStep(tape, len, head0, head1, pos);
    }
    if (ran && here < l && !fp[here]) {
      fp[here] = 1;
      fp[kSlot + here] = byte;
    }
    if (pos < 0) break;
    pos++;
    if (pos >= len) break;
  }
}

// One sampled program's running code: (position, value) for each position
// that ran, in position order.
using RunCode = std::vector<std::pair<uint16_t, uint8_t>>;

// Positions that ran in only one of the two, or ran with different values,
// counted up to limit + 1.
inline size_t RunCodeDistance(const RunCode &a, const RunCode &b,
                              size_t limit) {
  size_t i = 0, j = 0, d = 0;
  while ((i < a.size() || j < b.size()) && d <= limit) {
    if (j >= b.size() || (i < a.size() && a[i].first < b[j].first)) {
      d++;
      i++;
    } else if (i >= a.size() || b[j].first < a[i].first) {
      d++;
      j++;
    } else {
      d += a[i].second != b[j].second;
      i++;
      j++;
    }
  }
  return d;
}

}  // namespace

// E009 measures over the sampled fingerprints. Exposed (not in the anonymous
// namespace) so the measurement test can call it.
struct AbsorbSampleStats {
  double eff_families = 0;
  size_t families_all = 0;
  float top_family25_share = 0;
  size_t run_families_exact = 0;
  float multi_part_share = 0;
  float sample_fused_share = 0;
  // Noise-proof variety (after E009): families holding >= 1% of the sample
  // are "common". common_families = exp(Shannon entropy) of the common
  // families' shares among themselves (0 when there are none), so junk
  // singletons and random programs add nothing.
  double common_families = 0;
  size_t common_count = 0;
  float common_share = 0;  // share of the sample in common families
};

// fps: sample * 2 * kSlot bytes from AbsorbFingerprints. juncs: the sampled
// programs' junction records (kJStride entries each), in sample order.
AbsorbSampleStats AbsorbComputeSampleStats(const uint8_t *fps,
                                           const uint16_t *juncs,
                                           size_t sample);

AbsorbSampleStats AbsorbComputeSampleStats(const uint8_t *fps,
                                           const uint16_t *juncs,
                                           size_t sample) {
  AbsorbSampleStats st;
  if (sample == 0) return st;
  std::vector<RunCode> codes(sample);
  for (size_t s = 0; s < sample; s++) {
    const uint8_t *fp = fps + s * 2 * kSlot;
    for (int p = 0; p < kSlot; p++) {
      if (fp[p]) codes[s].push_back({(uint16_t)p, fp[kSlot + p]});
    }
  }
  // Length-fair families: greedy first fit against each family's founder;
  // a program joins when it differs in at most 25% of the larger running
  // code's positions.
  std::vector<size_t> founders, sizes;
  for (size_t s = 0; s < sample; s++) {
    bool placed = false;
    for (size_t f = 0; f < founders.size() && !placed; f++) {
      const RunCode &a = codes[s], &b = codes[founders[f]];
      size_t limit = std::max(a.size(), b.size()) / 4;
      if (RunCodeDistance(a, b, limit) <= limit) {
        sizes[f]++;
        placed = true;
      }
    }
    if (!placed) {
      founders.push_back(s);
      sizes.push_back(1);
    }
  }
  double h = 0;
  size_t top = 0;
  for (size_t n : sizes) {
    double q = n * 1.0 / sample;
    h -= q * std::log(q);
    top = std::max(top, n);
  }
  st.eff_families = std::exp(h);
  st.families_all = sizes.size();
  st.top_family25_share = top * 1.0 / sample;
  {
    const size_t min_size = (sample + 99) / 100;
    size_t in_common = 0;
    for (size_t n : sizes) {
      if (n >= min_size) {
        st.common_count++;
        in_common += n;
      }
    }
    if (in_common > 0) {
      double hc = 0;
      for (size_t n : sizes) {
        if (n < min_size) continue;
        double q = n * 1.0 / in_common;
        hc -= q * std::log(q);
      }
      st.common_families = std::exp(hc);
    }
    st.common_share = in_common * 1.0 / sample;
    // Calibration aid: CUBFF_FAMILY_DUMP=1 prints every family size (largest
    // first) to stderr. Measurement only; the simulation is unchanged.
    if (getenv("CUBFF_FAMILY_DUMP")) {
      std::vector<size_t> sorted_sizes = sizes;
      std::sort(sorted_sizes.rbegin(), sorted_sizes.rend());
      fprintf(stderr, "family_sizes");
      for (size_t n : sorted_sizes) fprintf(stderr, " %zu", n);
      fprintf(stderr, "\n");
    }
  }
  // E008-style: identical running code, groups holding >= 1% of the sample.
  std::unordered_map<std::string, size_t> exact;
  for (size_t s = 0; s < sample; s++) {
    std::string key;
    for (auto [p, v] : codes[s]) {
      key.push_back(p & 0xFF);
      key.push_back(p >> 8);
      key.push_back(v);
    }
    exact[key]++;
  }
  size_t min_count = (sample + 99) / 100;
  for (const auto &[k, n] : exact) {
    if (n >= min_count) st.run_families_exact++;
  }
  // Fused programs, and fused programs whose running code spans two or more
  // of their original parts.
  size_t fused = 0, multi = 0;
  for (size_t s = 0; s < sample; s++) {
    const uint16_t *j = juncs + s * kJStride;
    if (j[0] == 0) continue;
    fused++;
    int first_part = -1;
    bool spans = false;
    for (auto [p, v] : codes[s]) {
      int part = 0;
      while (part < j[0] && j[1 + part] <= p) part++;
      if (first_part < 0) {
        first_part = part;
      } else if (part != first_part) {
        spans = true;
        break;
      }
    }
    multi += spans;
  }
  st.sample_fused_share = fused * 1.0 / sample;
  st.multi_part_share = multi * 1.0 / sample;
  return st;
}

template <>
void Simulation<BffAbsorb>::RunSimulation(
    const SimulationParams &params, std::optional<std::string> initial_program,
    std::function<bool(const SimulationState &)> callback) const {
  constexpr size_t kNumThreads = 32;
  size_t num_programs = params.num_programs;

  if (params.reset_interval.has_value() || params.eval_selfrep ||
      params.lock_stats || params.fuel_stats || params.room_stats) {
    fprintf(stderr,
            "bff_absorb does not support reset_interval, eval_selfrep, "
            "lock_stats, fuel_stats or room_stats\n");
    exit(1);
  }
  // Checkpoints (added for E010's saved soups) use the stock file format, so
  // they need every program at 64 bytes: absorb must be off.
  if (params.save_to.has_value() && params.absorb_on) {
    fprintf(stderr, "bff_absorb: checkpoint_dir needs absorb off\n");
    exit(1);
  }
  if (params.save_to.has_value()) {
    CHECK(mkdir(params.save_to->c_str(),
                S_IRWXU | S_IRWXG | S_IROTH | S_IXOTH) != -1 ||
          errno == EEXIST);
  }
  if (params.max_len < (size_t)kBaseLen || params.max_len > (size_t)kSlot) {
    fprintf(stderr, "max_len must be from %d to %d (build with ABSORB_SLOT=N "
                    "for more)\n", kBaseLen, kSlot);
    exit(1);
  }
  const bool on = params.absorb_on;
  const int max_len = params.max_len;
  // E010 lean seasons: from epoch season_start on, seasons of season_len
  // epochs alternate, lean first. lean_budget == 0 turns it off (stock).
  if (params.lean_budget > kAbsorbSteps ||
      (params.lean_budget != 0 && params.season_len == 0)) {
    fprintf(stderr, "lean_budget must be at most %zu and season_len at least "
                    "1\n", kAbsorbSteps);
    exit(1);
  }

  size_t reset_index = 1;
  size_t epoch = 0;

  FILE *load_file = nullptr;
  if (params.load_from.has_value()) {
    load_file = CheckFopen(params.load_from->c_str(), "r");
    CHECK(fread(&reset_index, sizeof(reset_index), 1, load_file) == 1);
    CHECK(fread(&num_programs, sizeof(num_programs), 1, load_file) == 1);
    CHECK(fread(&epoch, sizeof(epoch), 1, load_file) == 1);
  }
  CHECK(num_programs % 2 == 0);

  // Same seed function as stock; a nonzero stream changes the base seed.
  const size_t base_seed =
      params.stream == 0
          ? params.seed
          : SplitMix64(params.seed ^ SplitMix64(0x57EA3000ULL + params.stream));
  auto seed = [&](size_t seed2) {
    return SplitMix64(SplitMix64(base_seed) ^ SplitMix64(seed2));
  };

  // Starting soup in the stock 64-byte layout, exactly as stock builds it.
  std::vector<uint8_t> stock(num_programs * kSingleTapeSize);
  {
    DeviceMemory<uint8_t> init(kSingleTapeSize * num_programs);
    RUN((num_programs + kNumThreads - 1) / kNumThreads, kNumThreads,
        InitPrograms<BffAbsorb>, seed(0), num_programs, init.Get(),
        params.zero_init);
    Synchronize();
    init.Read(stock.data(), stock.size());
  }
  if (initial_program.has_value()) {
    std::vector<uint8_t> parsed = BffAbsorb::Parse(*initial_program);
    memcpy(stock.data(), parsed.data(), std::min(parsed.size(), stock.size()));
  }
  if (load_file) {
    CHECK(fread(stock.data(), 1, stock.size(), load_file) == stock.size());
    fclose(load_file);
  }

  std::vector<uint8_t> host_programs(num_programs * kSlot, 0);
  std::vector<uint16_t> host_lens(num_programs, kBaseLen);
  std::vector<uint16_t> host_juncs(num_programs * kJStride, 0);
  for (size_t i = 0; i < num_programs; i++) {
    memcpy(&host_programs[i * kSlot], &stock[i * kSingleTapeSize],
           kSingleTapeSize);
  }

  DeviceMemory<uint8_t> programs(kSlot * num_programs);
  DeviceMemory<uint16_t> lens(num_programs);
  DeviceMemory<uint16_t> juncs(num_programs * kJStride);
  DeviceMemory<uint8_t> refill(num_programs);
  DeviceMemory<unsigned long long> counters(kNumCounters);
  programs.Write(host_programs.data(), host_programs.size());
  lens.Write(host_lens.data(), host_lens.size());
  juncs.Write(host_juncs.data(), host_juncs.size());
  {
    std::vector<uint8_t> zeros(num_programs, 0);
    refill.Write(zeros.data(), num_programs);
    unsigned long long cz[kNumCounters] = {};
    counters.Write(cz, kNumCounters);
  }

  unsigned long long total_ops = 0;

  SimulationState state;
  state.soup.reserve(num_programs * kSlot + 16);
  state.soup.resize(num_programs * kSingleTapeSize);
  state.replication_per_prog.resize(num_programs);
  state.shuffle_idx.resize(num_programs);
  BffAbsorb::InitByteColors(state.byte_colors);

  DeviceMemory<uint32_t> shuf_idx(num_programs);
  std::vector<uint32_t> &s = state.shuffle_idx;
  for (size_t i = 0; i < num_programs; i++) s[i] = i;
  std::vector<uint32_t> shuffle_tmp_buf(num_programs);
  std::vector<char> used_program(num_programs);

  Synchronize();

  auto do_shuffle = [&](uint32_t *begin, uint32_t *end, uint64_t base_seed) {
    size_t len = end - begin;
    for (size_t i = len; i-- > 0;) {
      size_t j = SplitMix64(seed(epoch * len + i)) % (i + 1);
      std::swap(begin[i], begin[j]);
    }
  };

  std::vector<uint8_t> brotlified_data(
      BrotliEncoderMaxCompressedSize(num_programs * kSlot));

  const size_t sample =
      num_programs < kFamilySample ? num_programs : kFamilySample;
  const size_t stride = num_programs / sample;

  size_t num_runs = 0;
  auto start = std::chrono::high_resolution_clock::now();
  auto simulation_start = std::chrono::high_resolution_clock::now();

  // Fills `state` from the device and calls back. Returns true to stop.
  auto report = [&](size_t epochs_done) {
    auto stop = std::chrono::high_resolution_clock::now();
    Synchronize();
    unsigned long long cnt[kNumCounters];
    counters.Read(cnt, kNumCounters);
    unsigned long long insn = cnt[kCInsn];
    total_ops += insn;
    programs.Read(host_programs.data(), host_programs.size());
    lens.Read(host_lens.data(), host_lens.size());
    juncs.Read(host_juncs.data(), host_juncs.size());
    Synchronize();
    size_t total_len = 0, len_max = 0, over64 = 0, fused = 0;
    for (size_t i = 0; i < num_programs; i++) {
      total_len += host_lens[i];
      len_max = std::max<size_t>(len_max, host_lens[i]);
      over64 += host_lens[i] > kBaseLen;
      fused += host_juncs[i * kJStride] > 0;
    }
    state.soup.resize(total_len);
    {
      size_t o = 0;
      for (size_t i = 0; i < num_programs; i++) {
        memcpy(&state.soup[o], &host_programs[i * kSlot], host_lens[i]);
        o += host_lens[i];
      }
    }
    size_t brotli_size = brotlified_data.size();
    BrotliEncoderCompress(2, 24, BROTLI_MODE_GENERIC, state.soup.size(),
                          state.soup.data(), &brotli_size,
                          brotlified_data.data());
    float elapsed_s =
        std::chrono::duration_cast<std::chrono::microseconds>(stop - start)
            .count() *
        1e-6;
    float mops_s = insn * 1.0 / elapsed_s * 1e-6;
    float sim_elapsed_s =
        std::chrono::duration_cast<std::chrono::microseconds>(
            stop - simulation_start)
            .count() *
        1e-6;

    size_t counts[256] = {};
    for (auto c : state.soup) counts[c]++;
    std::vector<uint8_t> sorted(256);
    double h0 = 0;
    for (size_t i = 0; i < 256; i++) {
      sorted[i] = i;
      double frac = counts[i] * 1.0 / state.soup.size();
      h0 -= counts[i] ? frac * std::log2(frac) : 0.0;
    }
    std::sort(sorted.begin(), sorted.end(), [&](uint8_t a, uint8_t b) {
      return std::make_pair(counts[b], b) < std::make_pair(counts[a], a);
    });
    double brotli_bpb = brotli_size * 8.0 / state.soup.size();

    state.elapsed_s = sim_elapsed_s;
    state.total_ops = total_ops;
    state.mops_s = mops_s;
    state.epoch = epochs_done;
    state.ops_per_run = insn * 1.0 / num_runs;
    state.brotli_size = brotli_size;
    state.brotli_bpb = brotli_bpb;
    state.bytes_per_prog = brotli_size * 1.0 / num_programs;
    state.h0 = h0;
    state.higher_entropy = h0 - brotli_bpb;

    if (params.absorb_stats) {
      DeviceMemory<uint8_t> fps(sample * 2 * kSlot);
      RUN((sample + kNumThreads - 1) / kNumThreads, kNumThreads,
          AbsorbFingerprints, programs.Get(), lens.Get(), sample, stride, on,
          fps.Get());
      Synchronize();
      std::vector<uint8_t> host_fps(sample * 2 * kSlot);
      fps.Read(host_fps.data(), host_fps.size());
      std::vector<uint16_t> sample_juncs(sample * kJStride);
      for (size_t k = 0; k < sample; k++) {
        memcpy(&sample_juncs[k * kJStride],
               &host_juncs[k * stride * kJStride],
               kJStride * sizeof(uint16_t));
      }
      AbsorbSampleStats st = AbsorbComputeSampleStats(
          host_fps.data(), sample_juncs.data(), sample);
      state.eff_families = st.eff_families;
      state.families_all = st.families_all;
      state.common_families = st.common_families;
      state.common_count = st.common_count;
      state.common_share = st.common_share;
      state.top_family25_share = st.top_family25_share;
      state.run_families_exact = st.run_families_exact;
      state.multi_part_share = st.multi_part_share;
      state.sample_fused_share = st.sample_fused_share;
      state.fused_share = fused * 1.0 / num_programs;
      state.len_mean = total_len * 1.0 / num_programs;
      state.len_max = len_max;
      state.share_over64 = over64 * 1.0 / num_programs;
      state.absorbs = cnt[kCAbsorb];
      state.inserts = cnt[kCInsert];
      state.deletes = cnt[kCDelete];
      state.junction_overflow = cnt[kCJOver];
    }
    for (int b = 0; b <= kStepBuckets; b++) {
      state.step_hist[b] = cnt[kCStepHist + b];
    }

    for (size_t i = 0; i < state.frequent_bytes.size(); i++) {
      uint8_t c = sorted[i];
      char chmem[32];
      state.frequent_bytes[i].first = BffAbsorb::MapChar(c, chmem);
      state.frequent_bytes[i].second =
          counts[(int)c] * 1.0 / state.soup.size();
    }
    for (size_t i = 0; i < state.uncommon_bytes.size(); i++) {
      uint8_t c = sorted[256 - state.uncommon_bytes.size() + i];
      char chmem[32];
      state.uncommon_bytes[i].first = BffAbsorb::MapChar(c, chmem);
      state.uncommon_bytes[i].second =
          counts[(int)c] * 1.0 / state.soup.size();
    }
    // Same timing and file as stock: the soup after loop epoch E is saved as
    // E.dat with header epoch E + 1 (= epochs_done).
    if (params.save_to.has_value() &&
        (epochs_done - 1) % params.save_interval == 0) {
      CHECK(state.soup.size() == num_programs * kSingleTapeSize);
      std::vector<char> save_path(params.save_to->size() + 20);
      snprintf(save_path.data(), save_path.size(), "%s/%010zu.dat",
               params.save_to->c_str(), epochs_done - 1);
      FILE *f = CheckFopen(save_path.data(), "w");
      fwrite(&reset_index, sizeof(reset_index), 1, f);
      fwrite(&num_programs, sizeof(num_programs), 1, f);
      fwrite(&epochs_done, sizeof(epochs_done), 1, f);
      fwrite(state.soup.data(), 1, state.soup.size(), f);
      fclose(f);
    }
    if (callback(state)) return true;
    num_runs = 0;
    start = std::chrono::high_resolution_clock::now();
    unsigned long long cz[kNumCounters] = {};
    counters.Write(cz, kNumCounters);
    return false;
  };

  // With absorb_stats, one extra row describes the starting soup (for a
  // loaded soup: the saved soup itself, before any further epoch).
  if (params.absorb_stats && report(epoch)) return;

  for (;; epoch++) {
    size_t num_indices = num_programs / 2;
    // Shuffle indices (stock code).
    if (!params.allowed_interactions.empty()) {
      for (size_t i = 0; i < num_programs; i++) {
        shuffle_tmp_buf[i] = i;
        used_program[i] = false;
      }
      do_shuffle(shuffle_tmp_buf.data(),
                 shuffle_tmp_buf.data() + shuffle_tmp_buf.size(), epoch);
      num_indices = 0;
      for (size_t i : shuffle_tmp_buf) {
        auto &interact = params.allowed_interactions;
        if (interact.size() <= i || interact[i].empty()) continue;
        size_t idx = seed(seed(epoch) ^ seed(i)) % interact[i].size();
        size_t neigh = interact[i][idx];
        if (used_program[i] || used_program[neigh]) continue;
        used_program[i] = used_program[neigh] = true;
        s[num_indices * 2] = i;
        s[num_indices * 2 + 1] = neigh;
        num_indices++;
      }
      size_t idx = num_indices * 2;
      for (size_t i = 0; i < num_programs; i++) {
        if (!used_program[i]) s[idx++] = i;
      }
    } else if (params.permute_programs) {
      for (size_t i = 0; i < num_programs; i++) s[i] = i;
      if (params.fixed_shuffle) {
        size_t flip = epoch & 1;
        size_t max_pow2 = 31 - __builtin_clz(num_programs);
        size_t offset = (1 << (epoch % max_pow2 + 1)) - 1;
        for (size_t i = 0; i < num_programs; i++) {
          s[i] = ((i * offset) % num_programs) ^ flip;
        }
      } else {
        do_shuffle(s.data(), s.data() + s.size(), epoch);
      }
    } else if (epoch % 2 == 1) {
      for (size_t i = 0; i < num_programs; i++) s[i] = i;
    } else {
      for (size_t i = 0; i < num_programs; i++) {
        s[i] = i == 0 ? num_programs - 1 : i - 1;
      }
    }

    shuf_idx.Write(s.data(), num_programs);

    size_t budget = kAbsorbSteps;
    if (params.lean_budget != 0 && epoch >= params.season_start &&
        ((epoch - params.season_start) / params.season_len) % 2 == 0) {
      budget = params.lean_budget;
    }

    RUN((num_programs + 2 * kNumThreads - 1) / (2 * kNumThreads), kNumThreads,
        AbsorbRunPairs, programs.Get(), lens.Get(), juncs.Get(),
        shuf_idx.Get(), seed(epoch), params.mutation_prob, counters.Get(),
        num_programs, num_indices, on, max_len, refill.Get(), budget,
        params.step_stats);
    if (on) {
      RUN((num_programs + kNumThreads - 1) / kNumThreads, kNumThreads,
          AbsorbRefill, programs.Get(), lens.Get(), juncs.Get(), refill.Get(),
          num_programs, seed(epoch ^ 0xF111F111ULL));
      RUN((num_programs + kNumThreads - 1) / kNumThreads, kNumThreads,
          AbsorbClearRefill, refill.Get(), num_programs);
    }
    num_runs += num_indices;

    if (epoch % params.callback_interval == 0) {
      if (report(epoch + 1)) break;
    }
  }
}

namespace {
REGISTER(BffAbsorb);
}  // namespace

#endif  // CUBFF_TAPE_SIZE == 64
