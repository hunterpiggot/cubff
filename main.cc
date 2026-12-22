// Copyright 2024 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

#include <assert.h>

#include <cmath>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <optional>
#include <string>
#include <type_traits>
#include <vector>

#include "common.h"

namespace flags {
class BaseFlag {
 public:
  static std::unordered_map<std::string, BaseFlag *> *reg() {
    static std::unordered_map<std::string, BaseFlag *> r;
    return &r;
  }

  virtual size_t Parse(int argc, char **argv) = 0;
  virtual const char *Description() = 0;
  virtual void PrintValue() = 0;
  virtual bool ShouldPrintDescription(const std::string &flag) = 0;

  virtual ~BaseFlag() {}

  static void ParseCommandLine(int argc, char **argv) {
    auto help_and_exit = [&]() {
      fprintf(stderr, "%s flags\n\n", argv[0]);
      std::vector<std::string> all_flags;
      for (const auto &[f, _] : *reg()) {
        all_flags.push_back(f);
      }
      std::sort(all_flags.begin(), all_flags.end());
      for (const auto &f : all_flags) {
        if (!(*reg())[f]->ShouldPrintDescription(f)) {
          continue;
        }
        fprintf(stderr, "     %s: %s; default: ", f.c_str(),
                (*reg())[f]->Description());
        (*reg())[f]->PrintValue();
        fprintf(stderr, "\n");
      }
      std::exit(1);
    };

    for (int pos = 1; pos < argc; pos++) {
      if (argv[pos] == std::string("--help") ||
          argv[pos] == std::string("-h")) {
        help_and_exit();
      }

      auto iter = (*reg()).find(argv[pos]);
      if (iter == (*reg()).end()) {
        fprintf(stderr, "Unknown flag %s\n", argv[pos]);
        help_and_exit();
      }
      BaseFlag *parser = iter->second;
      pos += parser->Parse(argc - pos, argv + pos);
    }
  }
};

template <typename T>
struct Types;

template <>
struct Types<std::string> {
  static std::string Parse(const char *v) { return v; }
  static void Print(const std::string &v) { fprintf(stderr, "%s", v.c_str()); }
};

template <>
struct Types<double> {
  static double Parse(const char *v) { return std::stod(v); }
  static void Print(const double &v) { fprintf(stderr, "%8.5f", v); }
};

template <>
struct Types<size_t> {
  static size_t Parse(const char *v) { return std::stoul(v); }
  static void Print(const size_t &v) { fprintf(stderr, "%zu", v); }
};

template <typename T>
struct Types<std::optional<T>> {
  static std::optional<T> Parse(const char *v) { return Types<T>::Parse(v); }
  static void Print(const std::optional<T> &v) {
    if (v.has_value()) {
      Types<T>::Print(*v);
    } else {
      fprintf(stderr, "<no value>");
    }
  }
};

template <typename T>
class Flag : public BaseFlag {
 public:
  Flag(const char *opt, const char *noopt, T default_value,
       const char *description)
      : opt_(opt),
        noopt_(noopt),
        value_(std::move(default_value)),
        description_(description) {
    (*reg())[opt] = this;
    if constexpr (std::is_same_v<bool, T>) {
      (*reg())[noopt] = this;
    }
  }

  const T &Get() const { return value_; }

  size_t Parse(int argc, char **argv) override {
    if constexpr (std::is_same_v<bool, T>) {
      value_ = (argv[0] == std::string(opt_));
      return 0;
    } else {
      if (argc < 2) {
        fprintf(stderr, "missing argument for flag %s\n", argv[0]);
        std::exit(1);
      }
      value_ = Types<T>::Parse(argv[1]);
      return 1;
    }
  }
  const char *Description() override { return description_; }
  bool ShouldPrintDescription(const std::string &flag) override {
    return flag == opt_;
  }
  void PrintValue() override {
    if constexpr (std::is_same_v<bool, T>) {
      fprintf(stderr, "%s", value_ ? "true" : "false");
    } else {
      Types<T>::Print(value_);
    }
  }

 private:
  const char *opt_;
  const char *noopt_;
  T value_;
  const char *description_;
};

#define FLAG(type, name, default_value, description)                      \
  flags::Flag<type> FLAGS_##name("--" #name, "--no" #name, default_value, \
                                 description);

template <typename T>
const T &GetFlag(const Flag<T> &flag) {
  return flag.Get();
}

void ParseCommandLine(int argc, char **argv) {
  BaseFlag::ParseCommandLine(argc, argv);
}

}  // namespace flags

FLAG(std::optional<std::string>, run, std::nullopt, "run a program");
FLAG(size_t, run_steps, 32 * 1024, "max number of steps for running a program");
FLAG(bool, debug, false, "print execution step by step");
FLAG(size_t, num, 128 * 1024, "number of programs to evolve");
FLAG(std::optional<size_t>, max_epochs, std::nullopt, "max epochs");
FLAG(size_t, seed, 0, "seed");
FLAG(double, mutation_prob, 1.0 / (256 * 16), "mutation_prob");
FLAG(std::optional<double>, stopping_bpb, std::nullopt,
     "bits per byte below which to stop execution");
FLAG(std::optional<std::string>, initial_program, std::nullopt,
     "program to seed the soup with");
FLAG(std::optional<std::string>, log, std::nullopt, "log file");
FLAG(std::optional<std::string>, load, std::nullopt, "load a previous save");
FLAG(std::optional<std::string>, checkpoint_dir, std::nullopt,
     "directory to store checkpoints");
FLAG(std::optional<size_t>, reset_interval, std::nullopt, "reset interval");
FLAG(std::string, lang, "", "language to run");
FLAG(std::string, interaction_pattern, "",
     "file containing the allowed interactions, with two integers `a b` per "
     "line, representing that program `a` is allowed to interact with `b` (in "
     "that order).");
FLAG(bool, permute_programs, true,
     "do not shuffle programs between runs (cyclic interactions)");
FLAG(bool, fixed_shuffle, false, "deterministic shuffling pattern");
FLAG(bool, zero_init, false, "zero init");
FLAG(bool, eval_selfrep, false, "evaluate self replication in every epoch");
FLAG(size_t, print_interval, 64, "interval between prints");
FLAG(size_t, save_interval, 256, "interval between saves");
FLAG(size_t, clear_interval, 2048, "interval between clears");
FLAG(std::string, draw_to, "",
     "directory to save 1d-drawn frames to (must exist)");
FLAG(std::string, draw_to_2d, "",
     "directory to save 2d-drawn frames to (must exist, and num must "
     "be a square number)");
FLAG(size_t, grid_width_2d, 0, "width of the 2d grid");
FLAG(bool, disable_output, false, "disable printing to stdout");
FLAG(std::string, fuel_mode, "off",
     "fuel lottery for the copy commands (bff_fuel only): off, shared (one "
     "fuel for both commands) or split (one fuel each)");
FLAG(double, fuel_push, 1.0,
     "push-fuel tickets per epoch as a fraction of pairs (in shared mode: "
     "the shared fuel)");
FLAG(double, fuel_pull, 1.0,
     "pull-fuel tickets per epoch as a fraction of pairs (split mode only)");
FLAG(std::string, use_fuel, "off",
     "fuel charged on use (bff_recycle only): off, shared (one supply), split "
     "(one fixed supply per copy command) or recycle (push burns A and makes "
     "B, pull burns B and makes A)");
FLAG(double, use_fuel_total, 0.5,
     "all use_fuel tickets together, as a fraction of pairs");
FLAG(bool, lock_stats, false,
     "log body-type, key and lock statistics (any language; byte 62 is read "
     "as the key and byte 63 as the lock)");
FLAG(bool, fuel_stats, false,
     "log copy counts and program-type counts (bff_fuel only)");
FLAG(std::optional<size_t>, stopping_selfrep_count, std::nullopt,
     "stop when that many programs appear to be self-replicators");
FLAG(std::optional<std::string>, origin_tags, std::nullopt,
     "hidden origin tags for soup mixing: a .tag file (written by "
     "experiments/mix_starts.py) labelling every byte of the --load soup as "
     "origin A or B. Labels follow copies, never change the soup, are logged "
     "and are saved as .tag next to each checkpoint (BFF languages)");

int main(int argc, char **argv) {
  flags::ParseCommandLine(argc, argv);

  bool debug = GetFlag(FLAGS_debug);

  SimulationParams params;
  params.num_programs = GetFlag(FLAGS_num);
  params.reset_interval = GetFlag(FLAGS_reset_interval);
  params.seed = GetFlag(FLAGS_seed);
  params.load_from = GetFlag(FLAGS_load);
  params.mutation_prob = std::round(GetFlag(FLAGS_mutation_prob) * (1 << 30));
  params.permute_programs = GetFlag(FLAGS_permute_programs);
  params.fixed_shuffle = GetFlag(FLAGS_fixed_shuffle);
  params.zero_init = GetFlag(FLAGS_zero_init);
  params.eval_selfrep = GetFlag(FLAGS_eval_selfrep);
  {
    std::string fuel_mode = GetFlag(FLAGS_fuel_mode);
    if (fuel_mode == "off") {
      params.fuel_mode = 0;
    } else if (fuel_mode == "shared") {
      params.fuel_mode = 1;
    } else if (fuel_mode == "split") {
      params.fuel_mode = 2;
    } else {
      fprintf(stderr, "fuel_mode must be off, shared or split\n");
      return 1;
    }
    params.fuel_push = GetFlag(FLAGS_fuel_push);
    params.fuel_pull = GetFlag(FLAGS_fuel_pull);
    params.fuel_stats = GetFlag(FLAGS_fuel_stats);
    if ((params.fuel_mode != 0 || params.fuel_stats) &&
        GetFlag(FLAGS_lang) != "bff_fuel") {
      fprintf(stderr, "fuel_mode and fuel_stats need --lang bff_fuel\n");
      return 1;
    }
    if (params.fuel_mode != 0) params.fuel_stats = true;
    const std::string use_fuel = GetFlag(FLAGS_use_fuel);
    const std::vector<std::string> modes = {"off", "shared", "split",
                                            "recycle"};
    auto mode = std::find(modes.begin(), modes.end(), use_fuel);
    if (mode == modes.end()) {
      fprintf(stderr, "use_fuel must be off, shared, split or recycle\n");
      return 1;
    }
    params.use_fuel_mode = mode - modes.begin();
    params.use_fuel_total = GetFlag(FLAGS_use_fuel_total);
    if (params.use_fuel_mode != 0 &&
        (GetFlag(FLAGS_lang) != "bff_recycle" || GetFlag(FLAGS_eval_selfrep) ||
         GetFlag(FLAGS_lock_stats))) {
      fprintf(stderr, "use_fuel needs --lang bff_recycle, without eval_selfrep "
                      "or lock_stats\n");
      return 1;
    }
    params.lock_stats = GetFlag(FLAGS_lock_stats);
    if (params.lock_stats && params.fuel_stats) {
      fprintf(stderr, "lock_stats and fuel_stats cannot be combined\n");
      return 1;
    }
  }
  params.save_to = GetFlag(FLAGS_checkpoint_dir);
  params.save_interval = GetFlag(FLAGS_save_interval);
  if (params.fixed_shuffle &&
      (params.num_programs & (params.num_programs - 1)) != 0) {
    fprintf(stderr, "#programs must be a power of two for fixed shuffle\n");
    return 1;
  }
  std::string interaction_pattern = GetFlag(FLAGS_interaction_pattern);
  if (params.fixed_shuffle && !interaction_pattern.empty()) {
    fprintf(stderr, "fixed shuffle and interaction pattern are incompatible\n");
    return 1;
  }

  constexpr size_t kColumnPadding1d = 4;
  size_t programs_per_column_1d = 0;
  size_t num_columns_1d = 0;
  std::string draw_to_1d = GetFlag(FLAGS_draw_to);
  if (!draw_to_1d.empty()) {
    programs_per_column_1d =
        params.num_programs /
        std::ceil(std::sqrt(params.num_programs /
                            (kSingleTapeSize + kColumnPadding1d)));
    num_columns_1d = (params.num_programs + programs_per_column_1d - 1) /
                     programs_per_column_1d;
  }
  std::vector<uint8_t> draw_buf_1d(
      programs_per_column_1d * 3 *
      (num_columns_1d * (kSingleTapeSize + kColumnPadding1d) -
       kColumnPadding1d));

  size_t grid_width_2d = 0;
  std::string draw_to_2d = GetFlag(FLAGS_draw_to_2d);
  if (!draw_to_2d.empty()) {
    if (GetFlag(FLAGS_grid_width_2d)) {
      grid_width_2d = GetFlag(FLAGS_grid_width_2d);
      if (params.num_programs % grid_width_2d != 0) {
        fprintf(stderr, "grid width must divide num_programs\n");
        return 1;
      }
    } else {
      grid_width_2d = std::sqrt(params.num_programs);
      if (grid_width_2d * grid_width_2d != params.num_programs) {
        fprintf(stderr, "number of programs must be a square\n");
        return 1;
      }
    }
  }
  static_assert(kSingleTapeSize == 64, "fix drawing if tapes are not 64 bytes");
  std::vector<uint8_t> draw_buf_2d(params.num_programs * 3 * kSingleTapeSize);

  if (!interaction_pattern.empty()) {
    FILE *f = fopen(interaction_pattern.c_str(), "r");
    if (!f) {
      fprintf(stderr, "could not open interaction pattern file\n");
      return 1;
    }
    params.allowed_interactions.resize(params.num_programs);
    long long a, b;
    while (fscanf(f, "%lld%lld", &a, &b) == 2) {
      if (static_cast<size_t>(a) >= params.num_programs ||
          static_cast<size_t>(b) >= params.num_programs) {
        fprintf(stderr,
                "invalid interaction pattern: programs not in [0, n) range.\n");
        return 1;
      }
      params.allowed_interactions[a].push_back(b);
    }
    fclose(f);
  }

  std::optional<std::string> log_to = GetFlag(FLAGS_log);
  uint32_t print_interval = GetFlag(FLAGS_print_interval);
  uint32_t clear_interval = GetFlag(FLAGS_clear_interval);
  std::optional<size_t> max_epochs = GetFlag(FLAGS_max_epochs);
  std::optional<size_t> stopping_bpb = GetFlag(FLAGS_stopping_bpb);
  std::optional<size_t> stopping_selfrep_count =
      GetFlag(FLAGS_stopping_selfrep_count);

  if (stopping_selfrep_count.has_value() && !params.eval_selfrep) {
    fprintf(stderr, "stopping_selfrep_count requires eval_selfrep\n");
    return 1;
  }

  if (params.save_interval % print_interval != 0) {
    fprintf(stderr, "save interval must be divisible by print interval\n");
    return 1;
  }

  if (clear_interval % print_interval != 0) {
    fprintf(stderr, "clear interval must be divisible by print interval\n");
    return 1;
  }

  params.callback_interval = print_interval;
  params.origin_tags = GetFlag(FLAGS_origin_tags);
  if (params.origin_tags.has_value() &&
      (!params.load_from.has_value() || params.lock_stats ||
       params.fuel_stats || params.eval_selfrep ||
       params.reset_interval.has_value() ||
       (GetFlag(FLAGS_lang) != "bff_noheads" && GetFlag(FLAGS_lang) != "bff"))) {
    fprintf(stderr, "origin_tags needs --lang bff_noheads or bff and --load, "
                    "and cannot be combined with lock_stats, fuel_stats, "
                    "eval_selfrep or reset_interval\n");
    return 1;
  }

  auto run_flag = GetFlag(FLAGS_run);
  auto lang = GetFlag(FLAGS_lang);
  const LanguageInterface *language = GetLanguage(lang);
  if (run_flag.has_value()) {
    printf("%s", ResetColors());
    language->RunSingleProgram(run_flag.value(), GetFlag(FLAGS_run_steps),
                               debug);
  } else {
    FILE *logfile = nullptr;
    if (log_to.has_value()) {
      logfile = CheckFopen(log_to->c_str(), "w");
      if (params.use_fuel_mode != 0) {
        fprintf(logfile,
                "epoch,brotli_size,soup_size,higher_entropy,tried_push,"
                "tried_pull,tried_both,served_push,served_pull,served_both,"
                "fuel_a,fuel_b\n");
      } else if (params.lock_stats) {
        fprintf(logfile,
                "epoch,brotli_size,soup_size,higher_entropy,body_types,"
                "top_body_share,lock_types,top_lock,top_lock_share,key_types,"
                "top_key,top_key_share,body_families,top_family_share\n");
      } else if (params.fuel_stats) {
        fprintf(logfile,
                "epoch,brotli_size,soup_size,higher_entropy,push_copies,"
                "pull_copies,push_wanting,pull_wanting,common_types,"
                "top_share,push_only_types,pull_only_types,both_types\n");
      } else if (params.eval_selfrep) {
        fprintf(logfile,
                "epoch,brotli_size,soup_size,higher_entropy,number_selfreps\n");
      } else {
        fprintf(logfile, "epoch,brotli_size,soup_size,higher_entropy%s\n",
                params.origin_tags.has_value()
                    ? ",origin_b_bytes,origin_a_progs,origin_b_progs"
                    : "");
      }
    }

    auto callback = [&](const SimulationState &state) {
      int repl_count = 0;
      for (size_t i = 0; i < state.replication_per_prog.size(); i++) {
        if (state.replication_per_prog[i] >= kSelfrepThreshold) {
          repl_count++;
        }
      }
      if (!GetFlag(FLAGS_disable_output)) {
        if (state.epoch % clear_interval == 1) {
          printf("%s\033[2J\033[H", ResetColors());
        }
        printf(
            "%s\033[0;0H    Elapsed: %10.3f        ops: %23zu     "
            "MOps/s: %12.3f Epochs: %13zu ops/prog/epoch: %10.3f\n"
            "Brotli size: %10zu Brotli bpb: %23.4f bytes/prog: %12.4f     H0: "
            "%13.4f higher entropy: %10.6f number of repicators: %10d\n",
            ResetColors(), state.elapsed_s, state.total_ops, state.mops_s,
            state.epoch, state.ops_per_run, state.brotli_size, state.brotli_bpb,
            state.bytes_per_prog, state.h0, state.higher_entropy,
            (params.eval_selfrep ? repl_count : -1));

        for (auto [s, f] : state.frequent_bytes) {
          printf("\033[37;1m%s%s %5.2f%% ", s.c_str(), ResetColors(),
                 f * 100.0);
        }
        printf("\n");
        for (auto [s, f] : state.uncommon_bytes) {
          printf("\033[37;1m%s%s %5.2f%% ", s.c_str(), ResetColors(),
                 f * 100.0);
        }
        printf("\n\n\n");

        for (size_t i = 0; i < std::min<size_t>(48, params.num_programs / 2);
             i++) {
          size_t separators[1] = {kSingleTapeSize};
          if (params.eval_selfrep) {
            printf("%02d %02d ", (int)state.replication_per_prog[2 * i],
                   (int)state.replication_per_prog[2 * i + 1]);
          }
          language->PrintProgram(2 * kSingleTapeSize,
                                 state.soup.data() + i * 2 * kSingleTapeSize,
                                 2 * kSingleTapeSize, separators, 1);
        }
        fflush(stdout);
      }

      if (logfile) {
        if (params.use_fuel_mode != 0) {
          fprintf(logfile,
                  "%zu,%zu,%zu,%f,%zu,%zu,%zu,%zu,%zu,%zu,%.1f,%.1f\n",
                  state.epoch, state.brotli_size,
                  state.soup.size() / kSingleTapeSize, state.higher_entropy,
                  state.use_tried[0], state.use_tried[1], state.use_tried[2],
                  state.use_served[0], state.use_served[1],
                  state.use_served[2], state.fuel_a, state.fuel_b);
        } else if (params.lock_stats) {
          fprintf(logfile, "%zu,%zu,%zu,%f,%zu,%f,%zu,%d,%f,%zu,%d,%f,%zu,%f\n",
                  state.epoch, state.brotli_size,
                  state.soup.size() / kSingleTapeSize, state.higher_entropy,
                  state.body_types, state.top_body_share, state.lock_types,
                  state.top_lock, state.top_lock_share, state.key_types,
                  state.top_key, state.top_key_share, state.body_families,
                  state.top_family_share);
        } else if (params.fuel_stats) {
          fprintf(logfile, "%zu,%zu,%zu,%f,%zu,%zu,%zu,%zu,%zu,%f,%zu,%zu,%zu\n",
                  state.epoch, state.brotli_size,
                  state.soup.size() / kSingleTapeSize, state.higher_entropy,
                  state.push_copies, state.pull_copies, state.push_wanting,
                  state.pull_wanting, state.common_types, state.top_share,
                  state.push_only_types, state.pull_only_types,
                  state.both_types);
        } else if (params.eval_selfrep) {
          fprintf(logfile, "%zu,%zu,%zu,%f,%d\n", state.epoch,
                  state.brotli_size, state.soup.size() / kSingleTapeSize,
                  state.higher_entropy, repl_count);
        } else {
          fprintf(logfile, "%zu,%zu,%zu,%f", state.epoch, state.brotli_size,
                  state.soup.size() / kSingleTapeSize, state.higher_entropy);
          if (params.origin_tags.has_value()) {
            fprintf(logfile, ",%f,%f,%f", state.origin_b_bytes,
                    state.origin_a_progs, state.origin_b_progs);
          }
          fprintf(logfile, "\n");
        }
        fflush(logfile);
      }

      auto write_ppm = [](const std::string &base, size_t frame, size_t xs,
                          size_t ys, const std::vector<uint8_t> &data) {
        assert(data.size() == xs * ys * 3);
        std::string out_path(base.size() + 64, 0);
        out_path.resize(snprintf(out_path.data(), out_path.size(),
                                 "%s/%012lld.ppm", base.c_str(),
                                 (long long)frame));
        FILE *f = CheckFopen(out_path.c_str(), "w");
        fprintf(f, "P6\n%lld %lld\n255\n", (long long)xs, (long long)ys);
        fwrite(data.data(), 1, data.size(), f);
        fclose(f);
      };

      if (!draw_to_1d.empty()) {
        size_t xs = (kColumnPadding1d + kSingleTapeSize) * num_columns_1d -
                    kColumnPadding1d;
        for (size_t i = 0; i < params.num_programs; i++) {
          size_t column_id = i / programs_per_column_1d;
          size_t column_off = i % programs_per_column_1d;
          size_t x = column_id * (kColumnPadding1d + kSingleTapeSize);
          size_t y = column_off;
          for (size_t j = 0; j < kSingleTapeSize; j++) {
            memcpy(
                &draw_buf_1d[(y * xs + x + j) * 3],
                state.byte_colors[state.soup[i * kSingleTapeSize + j]].data(),
                3);
          }
        }
        write_ppm(draw_to_1d, state.epoch, xs, programs_per_column_1d,
                  draw_buf_1d);
      }

      if (!draw_to_2d.empty()) {
        static_assert(kSingleTapeSize == 64,
                      "fix drawing if tapes are not 64 bytes");
        size_t xs = grid_width_2d * 8;
        for (size_t i = 0; i < params.num_programs; i++) {
          size_t x = i % grid_width_2d;
          size_t y = i / grid_width_2d;
          for (size_t j = 0; j < kSingleTapeSize; j++) {
            size_t ix = j % 8;
            size_t iy = j / 8;
            size_t p = ((y * 8 + iy) * xs + x * 8 + ix) * 3;
            memcpy(
                &draw_buf_2d[p],
                state.byte_colors[state.soup[i * kSingleTapeSize + j]].data(),
                3);
            if (ix == 0 || iy == 0) {
              for (size_t c = 0; c < 3; ++c) {
                draw_buf_2d[p + c] = std::max(draw_buf_2d[p + c] - 32, 0);
              }
            }
          }
        }
        write_ppm(draw_to_2d, state.epoch, xs,
                  params.num_programs / grid_width_2d * 8, draw_buf_2d);
      }

      if (max_epochs.has_value() && state.epoch > *max_epochs) {
        return true;
      }
      if (stopping_bpb.has_value() && state.brotli_bpb < *stopping_bpb) {
        return true;
      };
      if (stopping_selfrep_count.has_value() &&
          repl_count >= *stopping_selfrep_count) {
        return true;
      }
      return false;
    };

    std::optional<std::string> initial_program = GetFlag(FLAGS_initial_program);
    language->RunSimulation(params, initial_program, callback);

    if (logfile) {
      fclose(logfile);
    }
  }
}
