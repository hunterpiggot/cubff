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

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "brotli/encode.h"

#define REGISTER(L)                                                 \
  static void registry_function_foo() __attribute__((constructor)); \
  static void registry_function_foo() {                             \
    RegisterLanguage(L::name(), std::make_unique<Simulation<L>>()); \
  }

#ifdef __CUDACC__
__device__ __host__
#endif
    inline constexpr const char *
    ResetColors() {
  return "\x1b[0;38:5:35;48:5:232m";
}

constexpr int kSingleTapeSize = 64;
constexpr int kSelfrepThreshold = 5;

struct SimulationParams {
  size_t num_programs = 128 * 1024;
  size_t seed = 0;
  uint32_t mutation_prob = 1 << 18;  // denominator 1<<30.
  std::optional<size_t> reset_interval = std::nullopt;
  std::optional<std::string> load_from = std::nullopt;
  std::optional<std::string> save_to = std::nullopt;
  size_t callback_interval = 128;
  size_t save_interval = 0;
  bool permute_programs = true;
  bool fixed_shuffle = false;
  bool zero_init = false;
  bool eval_selfrep = false;
  // Hidden origin tags (soup mixing): file with the starting label of every
  // soup byte (0 = A, 1 = B). Labels ride along with copies but never touch
  // the tape. Logged and saved (.tag next to each .dat) when set.
  std::optional<std::string> origin_tags = std::nullopt;
  std::vector<std::vector<uint32_t>> allowed_interactions;
  // Fuel lottery (only languages that define EvaluateFuel, e.g. bff_fuel).
  // 0 = off, 1 = one shared fuel for both copy commands, 2 = one fuel each.
  int fuel_mode = 0;
  // Tickets per epoch, as a fraction of the number of pairs. In shared mode
  // only fuel_push is used.
  double fuel_push = 1.0;
  double fuel_pull = 1.0;
  // Log copy counts and program-type counts at every callback.
  bool fuel_stats = false;
  // Fuel charged on use (only languages that define kUseFuel, bff_recycle).
  // 0 = off, 1 = one shared fuel, 2 = one fixed supply per copy command,
  // 3 = recycled: a push meeting burns fuel A and makes fuel B, a pull
  // meeting burns B and makes A.
  int use_fuel_mode = 0;
  // All tickets together, as a fraction of the number of pairs.
  double use_fuel_total = 0.5;
  // Log body-type, key and lock statistics at every callback (any language).
  // A program's body is its first kSingleTapeSize - 2 bytes; byte 62 is read
  // as its key and byte 63 as its lock.
  bool lock_stats = false;
};

struct SimulationState {
  std::vector<uint8_t> soup;
  // Origin tags: share of soup bytes labelled B, and share of programs with
  // a majority (more than half) of A or of B bytes.
  float origin_b_bytes = 0;
  float origin_a_progs = 0;
  float origin_b_progs = 0;
  std::vector<uint32_t> shuffle_idx;
  std::array<std::array<uint8_t, 3>, 256> byte_colors;
  float elapsed_s;
  size_t total_ops;
  float mops_s;
  size_t epoch;
  float ops_per_run;
  size_t brotli_size;
  float brotli_bpb;
  float bytes_per_prog;
  float h0;
  float higher_entropy;
  std::array<std::pair<std::string, float>, 16> frequent_bytes;
  std::array<std::pair<std::string, float>, 16> uncommon_bytes;
  std::vector<size_t> replication_per_prog;
  // Filled only when params.fuel_stats is set and the language has fuel.
  size_t push_copies = 0;   // successful push copies since the last callback
  size_t pull_copies = 0;   // successful pull copies since the last callback
  size_t push_wanting = 0;  // pairs containing the push command, last epoch
  size_t pull_wanting = 0;  // pairs containing the pull command, last epoch
  size_t common_types = 0;  // distinct programs each making up >= 1% of soup
  float top_share = 0;      // share of the soup held by the commonest program
  size_t push_only_types = 0;
  size_t pull_only_types = 0;
  size_t both_types = 0;
  // Filled only when params.use_fuel_mode is set. Meetings since the last
  // callback that tried to copy with push, with pull, or with both, and how
  // many of each got the fuel they needed.
  size_t use_tried[3] = {0, 0, 0};
  size_t use_served[3] = {0, 0, 0};
  double fuel_a = 0, fuel_b = 0;  // stock (mode 3) or supply (modes 1, 2)
  // Filled only when params.lock_stats is set.
  size_t body_types = 0;      // distinct bodies each holding >= 1% of soup
  float top_body_share = 0;   // share held by the commonest body
  size_t lock_types = 0;      // distinct lock values each holding >= 1%
  int top_lock = 0;           // commonest lock value
  float top_lock_share = 0;
  size_t key_types = 0;       // distinct key values each holding >= 1%
  int top_key = 0;            // commonest key value
  float top_key_share = 0;
  size_t body_families = 0;    // families of near-copies each holding >= 1%
  float top_family_share = 0;  // share held by the largest family
};

struct LanguageInterface {
  virtual void RunSingleProgram(std::string program, size_t stepcount,
                                bool debug) const = 0;
  virtual void RunSingleParsedProgram(const std::vector<uint8_t> &parsed,
                                      size_t stepcount, bool debug) const = 0;
  virtual void PrintProgram(size_t pc_pos, const uint8_t *mem, size_t len,
                            const size_t *separators,
                            size_t num_separators) const = 0;
  virtual void RunSimulation(
      const SimulationParams &params,
      std::optional<std::string> initial_program,
      std::function<bool(const SimulationState &)> callback) const = 0;
  virtual ~LanguageInterface() {}
  virtual size_t EvalSelfrep(std::string program, size_t epoch, size_t seed,
                             bool debug) = 0;
  virtual size_t EvalParsedSelfrep(std::vector<uint8_t> &parsed, size_t epoch,
                                   size_t seed, bool debug) = 0;
  virtual std::vector<uint8_t> Parse(const std::string& program) = 0;
};

template <typename Language>
struct Simulation : public LanguageInterface {
  void RunSingleProgram(std::string program, size_t stepcount,
                        bool debug) const override;
  void PrintProgram(size_t pc_pos, const uint8_t *mem, size_t len,
                    const size_t *separators,
                    size_t num_separators) const override;
  void RunSingleParsedProgram(const std::vector<uint8_t> &parsed,
                              size_t stepcount, bool debug) const override;
  void RunSimulation(
      const SimulationParams &params,
      std::optional<std::string> initial_program,
      std::function<bool(const SimulationState &)> callback) const override;
  size_t EvalSelfrep(std::string program, size_t epoch, size_t seed,
                     bool debug) override;
  size_t EvalParsedSelfrep(std::vector<uint8_t> &parsed, size_t epoch,
                           size_t seed, bool debug) override;
  std::vector<uint8_t> Parse(const std::string& program) override;
};

void RegisterLanguage(const char *lang,
                      std::unique_ptr<LanguageInterface> interface);

template <typename Language>
void Register() {}

const LanguageInterface *GetLanguage(const std::string &language);

inline FILE *CheckFopen(const char *f, const char *mode) {
  FILE *out = fopen(f, mode);
  char buf[4096];
  if (out == nullptr) {
    fprintf(stderr, "Could not open %s: %s\n", f,
            strerror_r(errno, buf, sizeof(buf)));
    exit(1);
  }
  return out;
}
