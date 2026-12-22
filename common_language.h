/*
 * Copyright 2024 Google LLC
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include <stdint.h>

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <functional>
#include <type_traits>
#include <unordered_map>
#include <random>
#include <string>
#include <vector>

#include "common.h"
#ifdef __CUDACC__
#include <cuda_device_runtime_api.h>
#include <cuda_runtime_api.h>
#include <driver_types.h>

#define CUCHECK(op)                                                           \
  {                                                                           \
    cudaError_t cudaerr = op;                                                 \
    if (cudaerr != cudaSuccess) {                                             \
      printf("%s failed with error: %s\n", #op, cudaGetErrorString(cudaerr)); \
      exit(1);                                                                \
    }                                                                         \
  }

constexpr size_t kWarpSize = 32;

__inline__ __device__ uint64_t warpReduceSum(uint64_t val) {
  for (int offset = warpSize / 2; offset > 0; offset /= 2)
    val += __shfl_down_sync(~0, val, offset);
  return val;
}

__inline__ __device__ size_t GetIndex() {
  return threadIdx.x + blockIdx.x * blockDim.x;
}

__inline__ __device__ void IncreaseInsnCount(unsigned long long count,
                                             unsigned long long *storage) {
  size_t index = GetIndex();
  size_t warp_ops = warpReduceSum(count);
  if (index % kWarpSize == 0) {
    atomicAdd(storage, warp_ops);
  }
}

inline void Synchronize() { CUCHECK(cudaDeviceSynchronize()); }

template <typename T>
struct DeviceMemory {
  T *data;
  DeviceMemory(size_t size) { CUCHECK(cudaMalloc(&data, size * sizeof(T))); }
  void Write(const T *host, size_t count) {
    CUCHECK(cudaMemcpy(data, host, count * sizeof(T), cudaMemcpyHostToDevice));
  }
  void Read(T *host, size_t count) {
    CUCHECK(cudaMemcpy(host, data, count * sizeof(T), cudaMemcpyDeviceToHost));
  }
  T *Get() { return data; }
  ~DeviceMemory() { CUCHECK(cudaFree(data)); }
  DeviceMemory(DeviceMemory &) = delete;
};

#define RUN(grid, block, fun, ...) fun<<<grid, block>>>(__VA_ARGS__)

#else
#define __device__
#define __host__
#define __global__

inline size_t &IndexThreadLocal() {
  thread_local size_t index;
  return index;
}

inline size_t GetIndex() { return IndexThreadLocal(); }

inline void IncreaseInsnCount(unsigned long long count,
                              unsigned long long *storage) {
  __atomic_add_fetch(storage, count, __ATOMIC_RELAXED);
}

inline void Synchronize() {}

template <typename T>
struct DeviceMemory {
  T *data;
  DeviceMemory(size_t size) { data = (T *)malloc(size * sizeof(T)); }
  void Write(const T *host, size_t count) {
    memcpy(data, host, count * sizeof(T));
  }
  void Read(T *host, size_t count) { memcpy(host, data, count * sizeof(T)); }
  T *Get() { return data; }
  ~DeviceMemory() { free(data); }
  DeviceMemory(DeviceMemory &) = delete;
};

#define RUN(grid, block, fun, ...)                                            \
  _Pragma("omp parallel for") for (size_t _threadcnt = 0;                     \
                                   _threadcnt < grid * block; _threadcnt++) { \
    IndexThreadLocal() = _threadcnt;                                          \
    fun(__VA_ARGS__);                                                         \
  }

#endif

#define CHECK(op)                 \
  if (!(op)) {                    \
    printf("%s is false\n", #op); \
    exit(1);                      \
  }

inline __device__ __host__ uint64_t SplitMix64(uint64_t seed) {
  uint64_t z = seed + 0x9e3779b97f4a7c15;
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
  z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
  return z ^ (z >> 31);
}

// Greedy grouping of a sample of program bodies into families of near-copies.
// Returns the number of families holding at least 1% of the sample and writes
// the share of the largest family to *top_share.
constexpr size_t kFamilySample = 2048;
constexpr size_t kFamilyMaxDiff = 16;
inline size_t CountFamilies(const uint8_t *soup, size_t num_programs,
                            size_t body_len, size_t max_diff,
                            float *top_share) {
  size_t sample = num_programs < kFamilySample ? num_programs : kFamilySample;
  size_t stride = num_programs / sample;
  std::vector<const uint8_t *> founders;
  std::vector<size_t> sizes;
  for (size_t i = 0; i < sample; i++) {
    const uint8_t *prog = soup + i * stride * kSingleTapeSize;
    bool placed = false;
    for (size_t f = 0; f < founders.size() && !placed; f++) {
      size_t diff = 0;
      for (size_t b = 0; b < body_len && diff <= max_diff; b++) {
        diff += prog[b] != founders[f][b];
      }
      if (diff <= max_diff) {
        sizes[f]++;
        placed = true;
      }
    }
    if (!placed) {
      founders.push_back(prog);
      sizes.push_back(1);
    }
  }
  size_t min_count = (sample + 99) / 100;
  size_t families = 0, top = 0;
  for (size_t n : sizes) {
    if (n >= min_count) families++;
    if (n > top) top = n;
  }
  *top_share = top * 1.0 / sample;
  return families;
}

template <typename Language>
__global__ void InitPrograms(size_t seed, size_t num_programs,
                             uint8_t *programs, bool zero_init) {
  size_t index = GetIndex();
  auto prog = programs + index * kSingleTapeSize;
  if (index >= num_programs) return;
  if (zero_init) {
    for (size_t i = 0; i < kSingleTapeSize; i++) {
      prog[i] = 0;
    }
  } else {
    for (size_t i = 0; i < kSingleTapeSize; i++) {
      prog[i] = SplitMix64(kSingleTapeSize * num_programs * seed +
                           kSingleTapeSize * index + i) %
                256;
    }
  }
}

// A language "has fuel" if it defines EvaluateFuel and FuelWants. Only such
// languages are affected by the fuel parameters; every other language runs
// exactly the code it ran before.
template <typename Language, typename = void>
struct HasFuel : std::false_type {};
template <typename Language>
struct HasFuel<Language, std::void_t<decltype(&Language::EvaluateFuel)>>
    : std::true_type {};

// Fuel parameters for one epoch. Thresholds are out of 2^32: a pair wins a
// ticket when its 32-bit lottery number is below the threshold.
struct FuelEpoch {
  int mode = 0;
  uint64_t push_threshold = 1ULL << 32;
  uint64_t pull_threshold = 1ULL << 32;
};

// Counts, over all pairs of this epoch, how many contain the push command,
// the pull command, or either. counters = {push, pull, either}.
template <typename Language>
__global__ void CountFuelDemand(const uint8_t *programs,
                                const uint32_t *shuf_idx, size_t num_programs,
                                size_t num_indices,
                                unsigned long long *counters) {
  size_t index = GetIndex();
  unsigned long long push = 0, pull = 0, either = 0;
  if constexpr (HasFuel<Language>::value) {
    if (index < num_indices && 2 * index < num_programs) {
      uint8_t tape[2 * kSingleTapeSize] = {};
      uint32_t p1 = shuf_idx[2 * index];
      uint32_t p2 = shuf_idx[2 * index + 1];
      for (size_t i = 0; i < kSingleTapeSize; i++) {
        tape[i] = programs[p1 * kSingleTapeSize + i];
        tape[i + kSingleTapeSize] = programs[p2 * kSingleTapeSize + i];
      }
      bool wp = false, wl = false;
      Language::FuelWants(tape, 2 * kSingleTapeSize, wp, wl);
      push = wp;
      pull = wl;
      either = wp || wl;
    }
  }
  IncreaseInsnCount(push, counters);
  IncreaseInsnCount(pull, counters + 1);
  IncreaseInsnCount(either, counters + 2);
}

// A language "has origin tags" if it defines EvaluateTagged (BFF languages
// with the stock EvaluateOne). Only those can run with --origin_tags.
template <typename Language, typename = void>
struct HasTagged : std::false_type {};
template <typename Language>
struct HasTagged<Language, std::void_t<decltype(&Language::EvaluateTagged)>>
    : std::true_type {};

// `tags` (nullptr = off) is the hidden origin label of every soup byte, laid
// out like `programs`. Labels are read and written next to the programs but
// never change them: mutation keeps a byte's label, copies carry it.
template <typename Language>
__global__ void MutateAndRunPrograms(uint8_t *programs,
                                     const uint32_t *shuf_idx, size_t seed,
                                     uint32_t mutation_prob,
                                     unsigned long long *insn_count,
                                     size_t num_programs, size_t num_indices,
                                     FuelEpoch fuel,
                                     unsigned long long *fuel_counts,
                                     uint8_t *tags) {
  size_t index = GetIndex();
  uint8_t tape[2 * kSingleTapeSize] = {};
  uint8_t tag_tape[2 * kSingleTapeSize] = {};
  if (2 * index >= num_programs) return;
  uint32_t p1 = shuf_idx[2 * index];
  uint32_t p2 = shuf_idx[2 * index + 1];
  for (size_t i = 0; i < kSingleTapeSize; i++) {
    tape[i] = programs[p1 * kSingleTapeSize + i];
    tape[i + kSingleTapeSize] = programs[p2 * kSingleTapeSize + i];
  }
  if (tags) {
    for (size_t i = 0; i < kSingleTapeSize; i++) {
      tag_tape[i] = tags[p1 * kSingleTapeSize + i];
      tag_tape[i + kSingleTapeSize] = tags[p2 * kSingleTapeSize + i];
    }
  }
  for (size_t i = 0; i < 2 * kSingleTapeSize; i++) {
    uint64_t rng =
        SplitMix64((num_programs * seed + index) * kSingleTapeSize * 2 + i);
    uint8_t repl = rng & 0xFF;
    uint64_t prob_rng = (rng >> 8) & ((1ULL << 30) - 1);
    if (prob_rng < mutation_prob) {
      tape[i] = repl;
    }
  }
  bool debug = false;
  size_t ops;
  if constexpr (HasFuel<Language>::value) {
    // Ticket lottery. With mode 0 every pair may use both copy commands.
    bool allow_push = true, allow_pull = true;
    if (fuel.mode != 0) {
      uint64_t lottery =
          SplitMix64(SplitMix64(seed ^ 0xF0E1D2C3B4A59687ULL) + index);
      uint64_t ticket_a = lottery & 0xFFFFFFFFULL;
      uint64_t ticket_b = lottery >> 32;
      if (fuel.mode == 1) {
        allow_push = allow_pull = ticket_a < fuel.push_threshold;
      } else {
        allow_push = ticket_a < fuel.push_threshold;
        allow_pull = ticket_b < fuel.pull_threshold;
      }
    }
    unsigned long long npush = 0, npull = 0;
    if (index < num_indices) {
      ops = Language::EvaluateFuel(tape, 8 * 1024, debug, allow_push,
                                   allow_pull, npush, npull);
    } else {
      ops = 0;
    }
    IncreaseInsnCount(npush, fuel_counts);
    IncreaseInsnCount(npull, fuel_counts + 1);
  } else {
    if (index >= num_indices) {
      ops = 0;
    } else if constexpr (HasTagged<Language>::value) {
      ops = tags ? Language::EvaluateTagged(tape, tag_tape, 8 * 1024)
                 : Language::Evaluate(tape, 8 * 1024, debug);
    } else {
      ops = Language::Evaluate(tape, 8 * 1024, debug);
    }
  }
  for (size_t i = 0; i < kSingleTapeSize; i++) {
    programs[p1 * kSingleTapeSize + i] = tape[i];
    programs[p2 * kSingleTapeSize + i] = tape[i + kSingleTapeSize];
  }
  if (tags) {
    for (size_t i = 0; i < kSingleTapeSize; i++) {
      tags[p1 * kSingleTapeSize + i] = tag_tape[i];
      tags[p2 * kSingleTapeSize + i] = tag_tape[i + kSingleTapeSize];
    }
  }
  IncreaseInsnCount(ops, insn_count);
}

// Puts pair `index` side by side on `tape` and applies this epoch's mutations,
// exactly as MutateAndRunPrograms does.
inline __device__ __host__ void LoadAndMutate(
    const uint8_t *programs, const uint32_t *shuf_idx, size_t seed,
    uint32_t mutation_prob, size_t num_programs, size_t index, uint8_t *tape) {
  uint32_t p1 = shuf_idx[2 * index];
  uint32_t p2 = shuf_idx[2 * index + 1];
  for (size_t i = 0; i < kSingleTapeSize; i++) {
    tape[i] = programs[p1 * kSingleTapeSize + i];
    tape[i + kSingleTapeSize] = programs[p2 * kSingleTapeSize + i];
  }
  for (size_t i = 0; i < 2 * kSingleTapeSize; i++) {
    uint64_t rng =
        SplitMix64((num_programs * seed + index) * kSingleTapeSize * 2 + i);
    uint8_t repl = rng & 0xFF;
    uint64_t prob_rng = (rng >> 8) & ((1ULL << 30) - 1);
    if (prob_rng < mutation_prob) {
      tape[i] = repl;
    }
  }
}

// Fuel charged on use. A pair meets, and is charged for the copy command it
// actually used. RunPairsForUse runs every pair with both commands allowed and
// leaves the outcome in `outcome` (laid out by pair, not by program);
// CommitUse then keeps the outcome of the pairs that get their fuel. A pair
// that does not only keeps this epoch's mutations, as if it never met.
template <typename Language, typename = void>
struct HasUseFuel : std::false_type {};
template <typename Language>
struct HasUseFuel<Language, std::void_t<decltype(Language::kUseFuel)>>
    : std::true_type {};

// A meeting counts as copying from this many copy commands on (a full copy
// takes 64), and as using both commands if the rarer one makes up more than a
// quarter of them.
constexpr unsigned long long kUseMinCopies = 16;

template <typename Language>
__global__ void RunPairsForUse(const uint8_t *programs,
                               const uint32_t *shuf_idx, size_t seed,
                               uint32_t mutation_prob,
                               unsigned long long *insn_count,
                               size_t num_programs, size_t num_indices,
                               uint8_t *outcome, uint8_t *use,
                               unsigned long long *tried) {
  size_t index = GetIndex();
  if (2 * index >= num_programs) return;
  size_t ops = 0;
  uint8_t kind = 0;
  if constexpr (HasUseFuel<Language>::value) {
    uint8_t tape[2 * kSingleTapeSize] = {};
    LoadAndMutate(programs, shuf_idx, seed, mutation_prob, num_programs, index,
                  tape);
    unsigned long long npush = 0, npull = 0;
    if (index < num_indices) {
      ops = Language::EvaluateFuel(tape, 8 * 1024, false, true, true, npush,
                                   npull);
    }
    if (npush + npull >= kUseMinCopies) {
      kind = npush >= 3 * npull ? 1 : npull >= 3 * npush ? 2 : 3;
    }
    for (size_t i = 0; i < 2 * kSingleTapeSize; i++) {
      outcome[2 * kSingleTapeSize * index + i] = tape[i];
    }
    use[index] = kind;
  }
  IncreaseInsnCount(ops, insn_count);
  IncreaseInsnCount(kind == 1, tried);
  IncreaseInsnCount(kind == 2, tried + 1);
  IncreaseInsnCount(kind == 3, tried + 2);
}

template <typename Language>
__global__ void CommitUse(uint8_t *programs, const uint32_t *shuf_idx,
                          size_t seed, uint32_t mutation_prob,
                          size_t num_programs, const uint8_t *outcome,
                          const uint8_t *use, FuelEpoch fuel,
                          unsigned long long *served) {
  size_t index = GetIndex();
  if (2 * index >= num_programs) return;
  uint8_t kind = use[index];
  uint64_t lottery =
      SplitMix64(SplitMix64(seed ^ 0xF0E1D2C3B4A59687ULL) + index);
  bool ticket_a = (lottery & 0xFFFFFFFFULL) < fuel.push_threshold;
  bool ticket_b = (lottery >> 32) < fuel.pull_threshold;
  bool ok = true;
  if (kind != 0) {
    ok = fuel.mode == 1 ? ticket_a
                        : (!(kind & 1) || ticket_a) && (!(kind & 2) || ticket_b);
  }
  uint8_t tape[2 * kSingleTapeSize] = {};
  if (ok) {
    for (size_t i = 0; i < 2 * kSingleTapeSize; i++) {
      tape[i] = outcome[2 * kSingleTapeSize * index + i];
    }
  } else {
    LoadAndMutate(programs, shuf_idx, seed, mutation_prob, num_programs, index,
                  tape);
  }
  for (size_t i = 0; i < kSingleTapeSize; i++) {
    programs[shuf_idx[2 * index] * kSingleTapeSize + i] = tape[i];
    programs[shuf_idx[2 * index + 1] * kSingleTapeSize + i] =
        tape[i + kSingleTapeSize];
  }
  IncreaseInsnCount(ok && kind == 1, served);
  IncreaseInsnCount(ok && kind == 2, served + 1);
  IncreaseInsnCount(ok && kind == 3, served + 2);
}

template <typename Language>
__global__ void RunOneProgram(uint8_t *program, size_t stepcount, bool debug) {
  size_t ops = Language::Evaluate(program, stepcount, debug);
  printf("%s", ResetColors());
  printf("ops: %d\n", (int)ops);
  printf("\n");
}

template <typename Language>
__global__ void CheckSelfRep(uint8_t *programs, size_t seed,
                             size_t num_programs, size_t *result, bool debug) {
  size_t index = GetIndex();
  constexpr size_t kNumIters = 13;
  constexpr size_t kNumExtraGens = 4;
  uint8_t tapes[kNumIters][2 * kSingleTapeSize] = {};
  if (index > num_programs) return;
  uint64_t local_seed = SplitMix64(num_programs * seed + index);
  for (size_t i = 0; i < kNumIters; i++) {
    bool eval_debug = false;
    uint8_t noise[kSingleTapeSize];
    for (int j = 0; j < kSingleTapeSize; j++) {
      noise[j] =
          SplitMix64(local_seed ^ SplitMix64((i + 1) * kSingleTapeSize + j)) %
          256;
    }
    uint8_t *tape = &tapes[i][0];
    for (int j = 0; j < kSingleTapeSize; j++) {
      tape[j] = programs[index * kSingleTapeSize + j];
      tape[j + kSingleTapeSize] = noise[j];
    }
    if (debug) {
      size_t separators[1] = {kSingleTapeSize};
      printf("Iteration %lu: before first step\n", i);
      Language::PrintProgram(2 * kSingleTapeSize, tape, 2 * kSingleTapeSize,
                             separators, 1);
    }
    Language::Evaluate(tape, 8 * 1024, eval_debug);
    if (debug) {
      size_t separators[1] = {kSingleTapeSize};
      printf("Iteration %lu: after first step\n", i);
      Language::PrintProgram(2 * kSingleTapeSize, tape, 2 * kSingleTapeSize,
                             separators, 1);
    }

    for (size_t g = 0; g < kNumExtraGens; g++) {
      for (int j = 0; j < kSingleTapeSize; j++) {
        tape[j] = tape[j + kSingleTapeSize];
        tape[j + kSingleTapeSize] = noise[j];
      }
      if (debug) {
        size_t separators[1] = {kSingleTapeSize};
        printf("Iteration %lu: before step %lu\n", i, g + 2);
        Language::PrintProgram(2 * kSingleTapeSize, tape, 2 * kSingleTapeSize,
                               separators, 1);
      }
      Language::Evaluate(tape, 8 * 1024, eval_debug);
      if (debug) {
        size_t separators[1] = {kSingleTapeSize};
        printf("Iteration %lu: after step %lu\n", i, g + 2);
        Language::PrintProgram(2 * kSingleTapeSize, tape, 2 * kSingleTapeSize,
                               separators, 1);
      }
    }
  }
  size_t res[2] = {};
  for (int i = 0; i < 2 * kSingleTapeSize; ++i) {
    for (size_t a = 0; a < kNumIters; a++) {
      size_t count = 1;
      if (i < kSingleTapeSize &&
          tapes[a][i] != programs[index * kSingleTapeSize + i]) {
        continue;
      }
      for (size_t b = a + 1; b < kNumIters; b++) {
        if (tapes[a][i] == tapes[b][i]) count++;
      }
      if (count > kNumIters / 4) {
        res[i / kSingleTapeSize]++;
        break;
      }
    }
  }
  result[index] = res[0] < res[1] ? res[0] : res[1];
}

template <typename Language>
void Simulation<Language>::RunSingleParsedProgram(
    const std::vector<uint8_t> &parsed, size_t stepcount, bool debug) const {
  DeviceMemory<uint8_t> mem(kSingleTapeSize * 2);
  uint8_t zero[2 * kSingleTapeSize] = {};
  memcpy(zero, parsed.data(), parsed.size());
  mem.Write(zero, 2 * kSingleTapeSize);
  Language::PrintProgram(2 * kSingleTapeSize, zero, 2 * kSingleTapeSize,
                         nullptr, 0);

  RUN(1, 1, RunOneProgram<Language>, mem.Get(), stepcount, debug);

  uint8_t final_state[2 * kSingleTapeSize];
  Synchronize();
  mem.Read(final_state, 2 * kSingleTapeSize);
  Language::PrintProgram(2 * kSingleTapeSize, final_state, 2 * kSingleTapeSize,
                         nullptr, 0);
}

template <typename Language>
void Simulation<Language>::RunSingleProgram(std::string program,
                                            size_t stepcount,
                                            bool debug) const {
  RunSingleParsedProgram(Language::Parse(program), stepcount, debug);
}

template <typename Language>
void Simulation<Language>::PrintProgram(size_t pc_pos, const uint8_t *mem,
                                        size_t len, const size_t *separators,
                                        size_t num_separators) const {
  Language::PrintProgram(pc_pos, mem, len, separators, num_separators);
}

template <typename Language>
std::vector<uint8_t> Simulation<Language>::Parse(const std::string& program) {
  return Language::Parse(program);
}


template <typename Language>
size_t Simulation<Language>::EvalSelfrep(std::string program, size_t epoch,
                                         size_t seed, bool debug) {
  std::vector<uint8_t> parsed = Language::Parse(program);
  return EvalParsedSelfrep(parsed, epoch, seed, debug);
}

template <typename Language>
size_t Simulation<Language>::EvalParsedSelfrep(std::vector<uint8_t> &parsed,
                                               size_t epoch, size_t seed,
                                               bool debug) {
  DeviceMemory<uint8_t> mem(kSingleTapeSize);
  uint8_t zero[kSingleTapeSize] = {};
  memcpy(zero, parsed.data(), parsed.size());
  mem.Write(zero, kSingleTapeSize);
  DeviceMemory<size_t> result(1);
  size_t epoch_seed = SplitMix64(SplitMix64(seed) ^ SplitMix64(epoch));
  RUN(1, 1, CheckSelfRep<Language>, mem.Get(), epoch_seed, 1, result.Get(),
      debug);

  Synchronize();
  std::vector<size_t> res(1);
  result.Read(res.data(), 1);
  return res[0];
}

template <typename Language>
void Simulation<Language>::RunSimulation(
    const SimulationParams &params, std::optional<std::string> initial_program,
    std::function<bool(const SimulationState &)> callback) const {
  constexpr size_t kNumThreads = 32;
  size_t num_programs = params.num_programs;

  size_t reset_index = 1;
  size_t epoch = 0;

  FILE *load_file = nullptr;
  if (params.load_from.has_value()) {
    load_file = CheckFopen(params.load_from->c_str(), "r");
    CHECK(fread(&reset_index, sizeof(reset_index), 1, load_file) == 1);
    CHECK(fread(&num_programs, sizeof(num_programs), 1, load_file) == 1);
    CHECK(fread(&epoch, sizeof(epoch), 1, load_file) == 1);
  }

  DeviceMemory<uint8_t> programs(kSingleTapeSize * num_programs);
  DeviceMemory<unsigned long long> insn_count(1);
  DeviceMemory<unsigned long long> fuel_counts(2);
  DeviceMemory<unsigned long long> fuel_demand(3);
  {
    unsigned long long zeros[3] = {0, 0, 0};
    fuel_counts.Write(zeros, 2);
    fuel_demand.Write(zeros, 3);
  }
  const bool fuel_active =
      HasFuel<Language>::value && (params.fuel_mode != 0 || params.fuel_stats);
  unsigned long long last_demand[3] = {0, 0, 0};

  const bool use_fuel = params.use_fuel_mode != 0;
  if (use_fuel && !HasUseFuel<Language>::value) {
    fprintf(stderr, "use_fuel is not supported for this language\n");
    exit(1);
  }
  // Every mode starts with, and mode 3 always holds, the same total.
  const double fuel_total = params.use_fuel_total * (num_programs / 2);
  double fuel_a = fuel_total / 2, fuel_b = fuel_total / 2;
  if (params.use_fuel_mode == 1) {
    fuel_a = fuel_total;
    fuel_b = 0;
  }
  // The recycled stock is part of the world's state: it is saved next to each
  // soup as .fuel and picked up again on --load if that file is there.
  if (params.use_fuel_mode == 3 && params.load_from.has_value()) {
    std::string path = *params.load_from;
    size_t dot = path.rfind(".dat");
    if (dot != std::string::npos) path.resize(dot);
    if (FILE *f = fopen((path + ".fuel").c_str(), "r")) {
      CHECK(fscanf(f, "%lf %lf", &fuel_a, &fuel_b) == 2);
      fclose(f);
    }
  }
  DeviceMemory<uint8_t> use_outcome(use_fuel ? kSingleTapeSize * num_programs
                                             : 1);
  DeviceMemory<uint8_t> use_kind(use_fuel ? num_programs / 2 : 1);
  DeviceMemory<unsigned long long> use_counter(3);
  size_t use_tried[3] = {0, 0, 0}, use_served[3] = {0, 0, 0};

  CHECK(num_programs % 2 == 0);

  auto seed = [&](size_t seed2) {
    return SplitMix64(SplitMix64(params.seed) ^ SplitMix64(seed2));
  };

  RUN((num_programs + kNumThreads - 1) / kNumThreads, kNumThreads,
      InitPrograms<Language>, seed(0), num_programs, programs.Get(),
      params.zero_init);

  if (initial_program.has_value()) {
    std::vector<uint8_t> parsed = Language::Parse(*initial_program);
    programs.Write((const unsigned char *)parsed.data(), parsed.size());
  }

  unsigned long long zero = 0;
  insn_count.Write(&zero, 1);

  unsigned long long total_ops = 0;

  SimulationState state;
  state.soup.reserve(num_programs * kSingleTapeSize + 16);
  state.soup.resize(num_programs * kSingleTapeSize);
  state.replication_per_prog.resize(num_programs);
  state.shuffle_idx.resize(num_programs);
  Language::InitByteColors(state.byte_colors);

  if (params.save_to.has_value()) {
    CHECK(mkdir(params.save_to->c_str(),
                S_IRWXU | S_IRWXG | S_IROTH | S_IXOTH) != -1 ||
          errno == EEXIST);
  }

  if (load_file) {
    CHECK(fread(state.soup.data(), 1, num_programs * kSingleTapeSize,
                load_file) == num_programs * kSingleTapeSize);
    fclose(load_file);
    programs.Write(state.soup.data(), num_programs * kSingleTapeSize);
  }

  // Hidden origin tags (see EvaluateTagged). File format: the same 24-byte
  // header as a soup save, then one bit per soup byte (bit k % 8 of byte
  // k / 8 is the label of soup byte k; 0 = origin A, 1 = origin B).
  std::unique_ptr<DeviceMemory<uint8_t>> tags;
  std::vector<uint8_t> host_tags;
  if (params.origin_tags.has_value()) {
    if constexpr (!HasTagged<Language>::value || HasFuel<Language>::value) {
      fprintf(stderr, "origin_tags is not supported for this language\n");
      exit(1);
    }
    FILE *f = CheckFopen(params.origin_tags->c_str(), "r");
    size_t header[3];
    CHECK(fread(header, sizeof(size_t), 3, f) == 3);
    CHECK(header[1] == num_programs);
    std::vector<uint8_t> packed(num_programs * kSingleTapeSize / 8);
    CHECK(fread(packed.data(), 1, packed.size(), f) == packed.size());
    fclose(f);
    host_tags.resize(num_programs * kSingleTapeSize);
    for (size_t k = 0; k < host_tags.size(); k++) {
      host_tags[k] = (packed[k / 8] >> (k % 8)) & 1;
    }
    tags = std::make_unique<DeviceMemory<uint8_t>>(host_tags.size());
    tags->Write(host_tags.data(), host_tags.size());
  }

  DeviceMemory<uint32_t> shuf_idx(num_programs);

  std::vector<uint32_t> &s = state.shuffle_idx;

  for (size_t i = 0; i < num_programs; i++) {
    s[i] = i;
  }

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
      BrotliEncoderMaxCompressedSize(num_programs * kSingleTapeSize));

  size_t num_runs = 0;
  auto start = std::chrono::high_resolution_clock::now();
  auto simulation_start = std::chrono::high_resolution_clock::now();
  for (;; epoch++) {
    size_t num_indices = num_programs / 2;
    // Shuffle indices.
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
        if (interact.size() <= i || interact[i].empty()) {
          continue;
        }
        size_t idx = seed(seed(epoch) ^ seed(i)) % interact[i].size();
        size_t neigh = interact[i][idx];
        if (used_program[i] || used_program[neigh]) {
          continue;
        }
        used_program[i] = used_program[neigh] = true;
        s[num_indices * 2] = i;
        s[num_indices * 2 + 1] = neigh;
        num_indices++;
      }
      size_t idx = num_indices * 2;
      for (size_t i = 0; i < num_programs; i++) {
        if (!used_program[i]) {
          s[idx++] = i;
        }
      }
    } else if (params.permute_programs) {
      for (size_t i = 0; i < num_programs; i++) {
        s[i] = i;
      }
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
      for (size_t i = 0; i < num_programs; i++) {
        s[i] = i;
      }
    } else {
      for (size_t i = 0; i < num_programs; i++) {
        s[i] = i == 0 ? num_programs - 1 : i - 1;
      }
    }

    shuf_idx.Write(s.data(), num_programs);

    FuelEpoch fuel;
    if (fuel_active) {
      unsigned long long zeros[3] = {0, 0, 0};
      fuel_demand.Write(zeros, 3);
      RUN((num_programs + 2 * kNumThreads - 1) / (2 * kNumThreads),
          kNumThreads, CountFuelDemand<Language>, programs.Get(),
          shuf_idx.Get(), num_programs, num_indices, fuel_demand.Get());
      Synchronize();
      fuel_demand.Read(last_demand, 3);
      auto threshold = [&](double fraction, unsigned long long wanting) {
        double tickets = fraction * num_indices;
        if (wanting == 0 || tickets >= wanting) return 1ULL << 32;
        return (unsigned long long)(tickets / wanting * 4294967296.0);
      };
      fuel.mode = params.fuel_mode;
      if (params.fuel_mode == 1) {
        fuel.push_threshold = threshold(params.fuel_push, last_demand[2]);
        fuel.pull_threshold = fuel.push_threshold;
      } else if (params.fuel_mode == 2) {
        fuel.push_threshold = threshold(params.fuel_push, last_demand[0]);
        fuel.pull_threshold = threshold(params.fuel_pull, last_demand[1]);
      }
    }

    if (use_fuel) {
      const size_t groups =
          (num_programs + 2 * kNumThreads - 1) / (2 * kNumThreads);
      unsigned long long zeros[3] = {0, 0, 0}, tried[3], served[3];
      use_counter.Write(zeros, 3);
      RUN(groups, kNumThreads, RunPairsForUse<Language>, programs.Get(),
          shuf_idx.Get(), seed(epoch), params.mutation_prob, insn_count.Get(),
          num_programs, num_indices, use_outcome.Get(), use_kind.Get(),
          use_counter.Get());
      Synchronize();
      use_counter.Read(tried, 3);
      auto chance = [](double tickets, unsigned long long wanting) {
        if (tickets >= wanting) return 1ULL << 32;
        if (tickets <= 0) return 0ULL;
        return (unsigned long long)(tickets / wanting * 4294967296.0);
      };
      FuelEpoch f;
      f.mode = params.use_fuel_mode;
      f.push_threshold =
          chance(fuel_a, f.mode == 1 ? tried[0] + tried[1] + tried[2]
                                     : tried[0] + tried[2]);
      f.pull_threshold = chance(fuel_b, tried[1] + tried[2]);
      use_counter.Write(zeros, 3);
      RUN(groups, kNumThreads, CommitUse<Language>, programs.Get(),
          shuf_idx.Get(), seed(epoch), params.mutation_prob, num_programs,
          use_outcome.Get(), use_kind.Get(), f, use_counter.Get());
      Synchronize();
      use_counter.Read(served, 3);
      if (f.mode == 3) {
        // A meeting that used both commands burns and makes one of each.
        double a_to_b = (double)served[0] - (double)served[1];
        fuel_a -= a_to_b;
        fuel_b += a_to_b;
      }
      for (int k = 0; k < 3; k++) {
        use_tried[k] += tried[k];
        use_served[k] += served[k];
      }
    } else {
      RUN((num_programs + 2 * kNumThreads - 1) / (2 * kNumThreads), kNumThreads,
          MutateAndRunPrograms<Language>, programs.Get(), shuf_idx.Get(),
          seed(epoch), params.mutation_prob, insn_count.Get(), num_programs,
          num_indices, fuel, fuel_counts.Get(), tags ? tags->Get() : nullptr);
    }
    num_runs += num_indices;

    if (epoch % params.callback_interval == 0) {
      auto stop = std::chrono::high_resolution_clock::now();
      Synchronize();
      unsigned long long insn;
      insn_count.Read(&insn, 1);
      total_ops += insn;
      programs.Read(state.soup.data(), num_programs * kSingleTapeSize);
      Synchronize();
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
      for (auto c : state.soup) {
        counts[c]++;
      }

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

      double brotli_bpb = brotli_size * 8.0 / (num_programs * kSingleTapeSize);

      state.elapsed_s = sim_elapsed_s;
      state.total_ops = total_ops;
      state.mops_s = mops_s;
      state.epoch = epoch + 1;
      state.ops_per_run = insn * 1.0 / num_runs;
      state.brotli_size = brotli_size;
      state.brotli_bpb = brotli_bpb;
      state.bytes_per_prog = brotli_size * 1.0 / num_programs;
      state.h0 = h0;
      state.higher_entropy = h0 - brotli_bpb;

      if (fuel_active && params.fuel_stats) {
        unsigned long long copies[2] = {0, 0};
        fuel_counts.Read(copies, 2);
        unsigned long long zeros[2] = {0, 0};
        fuel_counts.Write(zeros, 2);
        state.push_copies = copies[0];
        state.pull_copies = copies[1];
        state.push_wanting = last_demand[0];
        state.pull_wanting = last_demand[1];
        // Count identical programs; a "common type" holds >= 1% of the soup.
        std::unordered_map<std::string, uint32_t> type_counts;
        type_counts.reserve(num_programs);
        for (size_t i = 0; i < num_programs; i++) {
          type_counts[std::string(
              (const char *)state.soup.data() + i * kSingleTapeSize,
              kSingleTapeSize)]++;
        }
        size_t min_count = (num_programs + 99) / 100;
        size_t top = 0;
        state.common_types = state.push_only_types = state.pull_only_types =
            state.both_types = 0;
        for (const auto &[prog, count] : type_counts) {
          if (count > top) top = count;
          if (count < min_count) continue;
          state.common_types++;
          if constexpr (HasFuel<Language>::value) {
            bool wp = false, wl = false;
            Language::FuelWants((const uint8_t *)prog.data(), kSingleTapeSize,
                                wp, wl);
            if (wp && wl) state.both_types++;
            else if (wp) state.push_only_types++;
            else if (wl) state.pull_only_types++;
          }
        }
        state.top_share = top * 1.0 / num_programs;
      }

      if (use_fuel) {
        for (int k = 0; k < 3; k++) {
          state.use_tried[k] = use_tried[k];
          state.use_served[k] = use_served[k];
          use_tried[k] = use_served[k] = 0;
        }
        state.fuel_a = fuel_a;
        state.fuel_b = fuel_b;
      }

      if (params.lock_stats) {
        const size_t body_len = kSingleTapeSize - 2;
        size_t min_count = (num_programs + 99) / 100;
        std::unordered_map<std::string, uint32_t> body_counts;
        body_counts.reserve(num_programs);
        size_t key_counts[256] = {};
        size_t lock_counts[256] = {};
        for (size_t i = 0; i < num_programs; i++) {
          const uint8_t *prog = state.soup.data() + i * kSingleTapeSize;
          body_counts[std::string((const char *)prog, body_len)]++;
          key_counts[prog[body_len]]++;
          lock_counts[prog[body_len + 1]]++;
        }
        size_t top_body = 0;
        state.body_types = 0;
        for (const auto &[body, count] : body_counts) {
          if (count > top_body) top_body = count;
          if (count >= min_count) state.body_types++;
        }
        state.top_body_share = top_body * 1.0 / num_programs;
        // Families: bodies that are near-copies of one another. Exact matches
        // are too strict a ruler (copies in a soup differ in a few bytes), so
        // a sample of programs is grouped greedily: a body joins the first
        // family whose founder it differs from in at most kFamilyMaxDiff
        // bytes, else it founds a new family.
        state.body_families = CountFamilies(
            state.soup.data(), num_programs, body_len, kFamilyMaxDiff,
            &state.top_family_share);
        if (getenv("CUBFF_FAMILY_DEBUG")) {
          for (size_t d : {2, 4, 8, 12, 16, 24, 32, 40, 48}) {
            float ts;
            size_t f = CountFamilies(state.soup.data(), num_programs, body_len,
                                     d, &ts);
            fprintf(stderr, "epoch %zu maxdiff %zu families %zu top %.3f\n",
                    state.epoch, d, f, ts);
          }
        }
        state.lock_types = state.key_types = 0;
        state.top_lock = state.top_key = 0;
        for (int v = 0; v < 256; v++) {
          if (lock_counts[v] >= min_count) state.lock_types++;
          if (key_counts[v] >= min_count) state.key_types++;
          if (lock_counts[v] > lock_counts[state.top_lock]) state.top_lock = v;
          if (key_counts[v] > key_counts[state.top_key]) state.top_key = v;
        }
        state.top_lock_share = lock_counts[state.top_lock] * 1.0 / num_programs;
        state.top_key_share = key_counts[state.top_key] * 1.0 / num_programs;
      }

      for (size_t i = 0; i < state.frequent_bytes.size(); i++) {
        uint8_t c = sorted[i];
        char chmem[32];
        state.frequent_bytes[i].first = Language::MapChar(c, chmem);
        state.frequent_bytes[i].second =
            counts[(int)c] * 1.0 / state.soup.size();
      }
      for (size_t i = 0; i < state.uncommon_bytes.size(); i++) {
        uint8_t c = sorted[256 - state.uncommon_bytes.size() + i];
        char chmem[32];
        state.uncommon_bytes[i].first = Language::MapChar(c, chmem);
        state.uncommon_bytes[i].second =
            counts[(int)c] * 1.0 / state.soup.size();
      }

      if (params.eval_selfrep) {
        DeviceMemory<size_t> result(num_programs);
        RUN(num_programs / kNumThreads, kNumThreads, CheckSelfRep<Language>,
            programs.Get(), seed(epoch), num_programs, result.Get(), false);
        Synchronize();
        result.Read(state.replication_per_prog.data(), num_programs);
      }
      std::vector<uint8_t> packed_tags;
      if (tags) {
        tags->Read(host_tags.data(), host_tags.size());
        Synchronize();
        packed_tags.assign(host_tags.size() / 8, 0);
        size_t b_bytes = 0, a_progs = 0, b_progs = 0;
        for (size_t p = 0; p < num_programs; p++) {
          size_t b = 0;
          for (size_t j = 0; j < kSingleTapeSize; j++) {
            const size_t k = p * kSingleTapeSize + j;
            b += host_tags[k];
            packed_tags[k / 8] |= host_tags[k] << (k % 8);
          }
          b_bytes += b;
          if (2 * b < kSingleTapeSize) a_progs++;
          if (2 * b > kSingleTapeSize) b_progs++;
        }
        state.origin_b_bytes = b_bytes * 1.0 / host_tags.size();
        state.origin_a_progs = a_progs * 1.0 / num_programs;
        state.origin_b_progs = b_progs * 1.0 / num_programs;
      }
      if (params.save_to.has_value() && (epoch % params.save_interval == 0)) {
        std::vector<char> save_path(params.save_to->size() + 20);
        snprintf(save_path.data(), save_path.size(), "%s/%010zu.dat",
                 params.save_to->c_str(), epoch);
        FILE *f = CheckFopen(save_path.data(), "w");
        size_t epoch_to_save = epoch + 1;
        fwrite(&reset_index, sizeof(reset_index), 1, f);
        fwrite(&num_programs, sizeof(num_programs), 1, f);
        fwrite(&epoch_to_save, sizeof(epoch), 1, f);
        fwrite(state.soup.data(), 1, state.soup.size(), f);
        fclose(f);
        if (params.use_fuel_mode == 3) {
          snprintf(save_path.data(), save_path.size(), "%s/%010zu.fuel",
                   params.save_to->c_str(), epoch);
          f = CheckFopen(save_path.data(), "w");
          fprintf(f, "%.17g %.17g\n", fuel_a, fuel_b);
          fclose(f);
        }
        if (tags) {
          snprintf(save_path.data(), save_path.size(), "%s/%010zu.tag",
                   params.save_to->c_str(), epoch);
          f = CheckFopen(save_path.data(), "w");
          fwrite(&reset_index, sizeof(reset_index), 1, f);
          fwrite(&num_programs, sizeof(num_programs), 1, f);
          fwrite(&epoch_to_save, sizeof(epoch), 1, f);
          fwrite(packed_tags.data(), 1, packed_tags.size(), f);
          fclose(f);
        }
      }
      if (callback(state)) {
        break;
      }
      num_runs = 0;
      start = std::chrono::high_resolution_clock::now();
      insn_count.Write(&zero, 1);
    }

    if (params.reset_interval.has_value() &&
        epoch % *params.reset_interval == 0) {
      RUN(num_programs / kNumThreads, kNumThreads, InitPrograms<Language>,
          seed(reset_index), num_programs, programs.Get(), params.zero_init);
      reset_index++;
    }
  }
}
