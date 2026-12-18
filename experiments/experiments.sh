# Experiment definitions, sourced by queue.sh and run_queue.sh.
#
# exp_config NAME sets, for one experiment:
#   PREFIX      log file prefix in ~/alife/runs
#   LANG_NAME   CuBFF --lang value
#   EXTRA_ARGS  extra CuBFF flags
#   MAX_EPOCHS  epochs per seed
#   SEED_FIRST  first seed
#   SEED_LAST   last seed
#   DESC        one line: what it tests
#   BIN_NAME    simulator in bin/ to pin (default main; main_t32 / main_t128
#               are the 32- and 128-byte builds: make TAPE_SIZE=32 etc.)
# and returns 1 for an unknown name.
#
# To add an experiment, add a case below and its name to EXP_NAMES.

EXP_NAMES="rr_rep rr_ext rr_mix rev_mix b9_mut0 b9_mut05 b9_mut2 b9_mut4 b8_mut0 b8_mut025 b8_mut05 b8_mut2 b8_mut4 b8_top soups_21_60 b7_invade b7_time b7_pairs b7_pairs2 b6_nomut b6_mix c0_plateau c0_scratch e013_n4096 e013_n8192 e013_n16384 e013_n32768 e010_steps e010_ctl_r1 e010_ctl_r2 e010_ctl_r3 e010_ctl_r4 e010_lean_r1 e010_lean_r2 e010_lean_r3 e010_lean_r4 e009_bench_off e009_bench_on e009_cal_r1 e009_cal_r2 e009_cal_r3 e009_cal_r4 e009_off_r1 e009_off_r2 e009_off_r3 e009_off_r4 e009_on_r1 e009_on_r2 e009_on_r3 e009_on_r4 e009_fromstart e008_32 e008_64 e008_128 e006pilot e006control e006treatment e007b_p1_pilot e007b_off_pilot e007b_loose_pilot e007b_strict_pilot e007b_p1 e007b_off e007b_loose e007b_strict e007pilot e007pilot3 e007pilot4 e007control e007loose e007strict e007strict3 e003 e002 e005 e004"

exp_config() {
  PREFIX= LANG_NAME=bff_noheads EXTRA_ARGS= MAX_EPOCHS=16000
  SEED_FIRST=1 SEED_LAST=20 DESC=
  CHECKPOINT_AT= LOAD_PREFIX= LOAD_EPOCH= SEEDS= BIN_NAME=main
  case "$1" in
    # Scouts, Dec 11, 2026 (no pre-registration, no verdict).
    # b6_mix: 50/50 mixes of two plateau soups (experiments/b6_make_starts.py,
    # run once on the coordinator first), plain BFF, 16,384 epochs; origin of
    # the programs scored offline with bin/soup_origin.
    # E015 (Dec 15 2026), follow-up to E014. Start soups first, on the
    # coordinator: experiments/e015_make_starts.py ~/alife/runs (it prints the
    # two SEEDS lists below and writes ~/alife/runs/e015_manifest.csv).
    # rr_rep = repeat test: the decided mature E014 pairs again, new seed
    # only (id = E014 id + 200), same E014 start soup. Does the same soup win?
    # rr_ext = extend the ties: undecided mature E014 pairs continued from
    # their 16,384 soup to 32,768 (exact continuation, same seed).
    # Score both: experiments/origin_score.py ~/alife/runs rr_rep_mix_seed /
    # rr_ext_mix_seed; decided = winner >= 75% of tagged programs.
    # Hunter (Dec 15): queue without waiting for his predictions.
    rr_rep)
      DESC="E015 repeat: decided mature E014 pairs, new seed, 16,384 epochs, origin tags"
      PREFIX=rr_rep_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=rr_rep_start_seed LOAD_EPOCH=0 ;;
    rr_ext)
      DESC="E015 extend: undecided mature E014 pairs continued 16,384 -> 32,768, origin tags"
      PREFIX=rr_ext_mix_seed MAX_EPOCHS=32768 CHECKPOINT_AT=2048
      LOAD_PREFIX=rr_ext_start_seed LOAD_EPOCH=16384 ;;
    # rr_mix = E014 (pre-registered, Dec 14 2026): round-robin soup mixing.
    # 16 plain-BFF soups at epoch 16,000 (e007c_p1 seeds 2 7 10 11 12 15 and
    # soups_21_60 seeds 29 30 41 42 50 52 54 55 56 58), every pair that
    # includes at least one of the 10 new soups (105 pairs), 50/50, one run
    # each, normal mutation, 16,384 epochs, hidden origin tags on.
    # Start soups: experiments/rr_make_starts.py on the coordinator first.
    # Score: experiments/origin_score.py ~/alife/runs rr_mix_seed
    # Pre-registered scoring (agreed with Hunter Dec 13, before any result):
    # winner = larger tagged program share at 16,384; a pair is decided if the
    # winner holds >= 75%. Predictor = census score_pct (rival: m_fertile),
    # PAIRS=2M SEED=1. PRIMARY test = the 42 pairs where both soups score
    # >= 90% (2 12 15 41 42 50 52 54 55 56); all 105 pairs = secondary.
    # Supported if the hit rate on decided pairs beats 50% (one-sided binomial
    # p < 0.01), refuted if <= 50%, otherwise inconclusive.
    rr_mix)
      DESC="E014 round-robin: 50/50 mix of two 16k soups, plain BFF, 16,384 epochs, origin tags"
      PREFIX=rr_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=rr_start_seed LOAD_EPOCH=0 ;;
    # rev_mix (Dec 12 scout): 50/50 mixes of epoch-48,000 E010 control soups
    # chosen so the census score predicts the reverse of the Dec 11 winner
    # (experiments/rev_make_starts.py, run once on the coordinator first).
    rev_mix)
      DESC="Reversal scout: 50/50 mix of two 48k soups, plain BFF, 16,384 epochs"
      PREFIX=rev_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=rev_start_seed LOAD_EPOCH=0 ;;
    b6_mix)
      DESC="B6 scout: 50/50 mix of two plateau soups, plain BFF, 16,384 epochs"
      PREFIX=b6_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=b6_start_seed LOAD_EPOCH=0 ;;
    # More mature soups for a round-robin mixing trial (Dec 11): the e007c_p1
    # settings on seeds 21-60, same log/soup names, soup saved at 16,000.
    soups_21_60)
      DESC="Plain BFF (always-open lock) seeds 21-60 to epoch 16,000, soup saved: more plateau soups"
      LANG_NAME=bff_lock8 PREFIX=e007c_p1_seed EXTRA_ARGS="--lock_stats"
      MAX_EPOCHS=16000 CHECKPOINT_AT=16000 ;;
    # b8_*: mixing scouts, round 3 (Dec 12, 2026; no pre-registration, no
    # verdict). Start soups by experiments/b8_make_starts.py on the coordinator
    # first; score with B_TAG=b8 experiments/b7_score.py.
    # Mutation ladder: pairs 12 vs 15 and 10 vs 11 (E010 ctl r1 soups at 48k,
    # 50/50) at 0, 1/4, 1/2, 2 and 4 times the normal mutation rate
    # (normal = 1/4096 per byte). b8_top: more repeats of 2 vs 7 (normal rate).
    # b9_*: same as B8 on new pairs (Dec 13): 15 vs 11 (robustness nearly
    # equal, yet 15 wins), 2 vs 12 (large robustness gap), and 2 vs 7 at 2x.
    b8_mut0|b8_mut025|b8_mut05|b8_mut2|b8_mut4|b8_top|b9_mut0|b9_mut05|b9_mut2|b9_mut4)
      DESC="${1%%_*} scout (${1#*_}): mixed plateau soups, plain BFF, 16,384 epochs"
      PREFIX=b8_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=b8_start_seed LOAD_EPOCH=0
      case "$1" in
        b8_mut0|b9_mut0) EXTRA_ARGS="--mutation_prob 0" ;;
        b8_mut025) EXTRA_ARGS="--mutation_prob 0.00006103515625" ;;
        b8_mut05|b9_mut05) EXTRA_ARGS="--mutation_prob 0.0001220703125" ;;
        b8_mut2|b9_mut2) EXTRA_ARGS="--mutation_prob 0.00048828125" ;;
        b8_mut4|b9_mut4) EXTRA_ARGS="--mutation_prob 0.0009765625" ;;
      esac ;;
    # b7_*: mixing scouts, round 2 (experiments/b7_make_starts.py on the
    # coordinator first; score with experiments/b7_score.py).
    b7_invade|b7_time|b7_pairs|b7_pairs2)
      DESC="B7 scout (${1#b7_}): mixed plateau soups, plain BFF, 16,384 epochs"
      PREFIX=b7_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=b7_start_seed LOAD_EPOCH=0 ;;
    # b6_nomut: the same mixed starting soups with mutation off, 2 per pair,
    # to see whether the between-soup advantage needs mutation.
    b6_nomut)
      DESC="B6 scout: 50/50 soup mixes, mutation off, 16,384 epochs"
      PREFIX=b6_nomut_seed EXTRA_ARGS="--mutation_prob 0" MAX_EPOCHS=16384 CHECKPOINT_AT=2048
      LOAD_PREFIX=b6_start_seed LOAD_EPOCH=0 ;;
    # c0_*: "both programs run at once" (lang bff_both; control = stock runs).
    c0_plateau)
      DESC="C0 scout: plateau soup continued under bff_both for 2,048 epochs"
      LANG_NAME=bff_both PREFIX=c0_plateau_seed MAX_EPOCHS=18048 CHECKPOINT_AT=512
      LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    c0_scratch)
      DESC="C0 scout: bff_both from a random soup, 16,000 epochs"
      LANG_NAME=bff_both PREFIX=c0_scratch_seed MAX_EPOCHS=16000 CHECKPOINT_AT=8000 ;;
    # E013 drift test (Dec 11, 2026): plateau soups 2, 12, 15 cut down to N
    # programs (experiments/e013_make_starts.py, run once on the coordinator
    # BEFORE queueing), plain BFF with mutation off for 4N epochs, soup saved
    # every N/4 epochs. Scored offline: experiments/e013_score.py.
    # Seed id = 10 * soup + repeat. Queue the small sizes first.
    e013_n4096|e013_n8192|e013_n16384|e013_n32768)
      e013_n=${1#e013_n}
      DESC="E013 drift test: soup cut to $e013_n programs, no mutation, $(( 4 * e013_n )) epochs"
      PREFIX=${1}_seed EXTRA_ARGS="--num $e013_n --mutation_prob 0"
      MAX_EPOCHS=$(( 4 * e013_n )) CHECKPOINT_AT=$(( e013_n / 4 ))
      LOAD_PREFIX=e013_start_n${e013_n}_seed LOAD_EPOCH=0 ;;
    # E010 lean seasons (signed off Dec 9, 2026). Same six saved soups and
    # the same random streams as E009's all-off runs, which are its control
    # (e009_off_rN). First e010_steps measures when copying finishes; then
    # experiments/e010_steps.sh prints the lean budget, which goes into
    # E010_LEAN for the main runs. Seasons: 2,000 epochs lean, 2,000 normal,
    # from epoch 16,000, so every run ends on a normal season.
    e010_steps)
      DESC="E010 step-use measurement: plain soup, 64 epochs, histogram of the last cross-program write"
      LANG_NAME=bff_absorb PREFIX=e010_steps_seed
      EXTRA_ARGS="--absorb_stats --step_stats --stream 1"
      MAX_EPOCHS=16064 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e010_lean_r[1-4])
      # Budget: E010_LEAN, else the file experiments/e010_steps.sh wrote.
      e010_lean=${E010_LEAN:-$(cat "${RUN_DIR:-$HOME/alife/runs}/e010_lean_budget" 2>/dev/null || true)}
      DESC="E010 treatment (lean seasons, budget ${e010_lean:-NOT SET}) to epoch 48,000, repeat ${1#e010_lean_r}"
      LANG_NAME=bff_absorb PREFIX=e010_lean_r${1#e010_lean_r}_seed
      EXTRA_ARGS="--absorb_stats --stream ${1#e010_lean_r} --lean_budget ${e010_lean:-RUN_E010_STEPS_FIRST} --season_len 2000 --season_start 16000"
      MAX_EPOCHS=48000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 CHECKPOINT_AT=16000 ;;
    # E010 control, rerun (deviation, Dec 10): same settings and streams as
    # e009_off_rN, so the old columns must match those logs byte for byte,
    # plus the common_families columns and saved soups (every 16,000 epochs,
    # so 32,000 and 48,000 are kept).
    e010_ctl_r[1-4])
      DESC="E010 control (plain soup, = e009_off_r${1#e010_ctl_r} rerun with common_families) to epoch 48,000"
      LANG_NAME=bff_absorb PREFIX=e010_ctl_r${1#e010_ctl_r}_seed
      EXTRA_ARGS="--absorb_stats --stream ${1#e010_ctl_r}"
      MAX_EPOCHS=48000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 CHECKPOINT_AT=16000 ;;
    # E009 absorb (pre-registered and signed off Dec 8, 2026). Starts from
    # E007's saved plain-BFF soups at epoch 16,000 (seeds 2 7 10 11 12 15);
    # each repeat rN is a different random stream (--stream N), the same for
    # both arms, so off and on runs are paired. Order: benchmark, then
    # calibration gate (all-off, 1,000 epochs; must pass before any all-on
    # run is queued), then the main arms to epoch 48,000 (32,000 after the
    # split), then the exploratory arm. --absorb_stats adds one log row for
    # the starting soup. bff_absorb is in the stock build (bin/main).
    e009_bench_off)
      DESC="E009 speed benchmark: all-off, seed 2, 1,000 epochs, no stats"
      LANG_NAME=bff_absorb PREFIX=e009_bench_off_seed EXTRA_ARGS="--stream 1"
      MAX_EPOCHS=17000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e009_bench_on)
      DESC="E009 speed benchmark: all-on, seed 2, 1,000 epochs, no stats (not scored)"
      LANG_NAME=bff_absorb PREFIX=e009_bench_on_seed EXTRA_ARGS="--absorb --stream 1 --max_len ${E009_MAX_LEN:-512}"
      MAX_EPOCHS=17000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e009_cal_r[1-4])
      DESC="E009 calibration gate: all-off, 1,000 epochs, repeat ${1#e009_cal_r}"
      LANG_NAME=bff_absorb PREFIX=e009_cal_r${1#e009_cal_r}_seed
      EXTRA_ARGS="--absorb_stats --stream ${1#e009_cal_r}"
      MAX_EPOCHS=17000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e009_off_r[1-4])
      DESC="E009 control (all-off) to epoch 48,000, repeat ${1#e009_off_r}"
      LANG_NAME=bff_absorb PREFIX=e009_off_r${1#e009_off_r}_seed
      EXTRA_ARGS="--absorb_stats --stream ${1#e009_off_r}"
      MAX_EPOCHS=48000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e009_on_r[1-4])
      DESC="E009 treatment (absorb, insert, delete on) to epoch 48,000, repeat ${1#e009_on_r}"
      LANG_NAME=bff_absorb PREFIX=e009_on_r${1#e009_on_r}_seed
      EXTRA_ARGS="--absorb --absorb_stats --stream ${1#e009_on_r} --max_len ${E009_MAX_LEN:-512}"
      MAX_EPOCHS=48000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e009_fromstart)
      DESC="E009 exploratory: all-on from epoch 1, 32,000 epochs (no verdict)"
      LANG_NAME=bff_absorb PREFIX=e009_fromstart_seed
      EXTRA_ARGS="--absorb --absorb_stats --max_len ${E009_MAX_LEN:-512}"
      MAX_EPOCHS=32000 ;;
    # E008 room test: plain BFF with 32-, 64- and 128-byte programs, 24,000
    # epochs, running-code and byte-ruler families logged every 64 epochs.
    # Seeds 1-20; top-up seeds 21-30 only if an arm has < 6 counted seeds
    # (run with FIRST=21 LAST=30). 32 and 128 need their own builds.
    e008_32)
      DESC="E008 room test, 32-byte programs (bin/main_t32)"
      PREFIX=e008_32_seed EXTRA_ARGS="--room_stats" MAX_EPOCHS=24000 BIN_NAME=main_t32 ;;
    e008_64)
      DESC="E008 room test, 64-byte programs (control, stock length)"
      PREFIX=e008_64_seed EXTRA_ARGS="--room_stats" MAX_EPOCHS=24000 ;;
    e008_128)
      DESC="E008 room test, 128-byte programs (bin/main_t128)"
      PREFIX=e008_128_seed EXTRA_ARGS="--room_stats" MAX_EPOCHS=24000 BIN_NAME=main_t128 ;;
    e006pilot)
      DESC="E006 pilot: treatment settings, seeds 101-105, judged on takeover only"
      LANG_NAME=bff_fuel PREFIX=e006_pilot_seed SEED_FIRST=101 SEED_LAST=105
      EXTRA_ARGS="--fuel_mode split --fuel_push ${E006_SPLIT:-0.25} --fuel_pull ${E006_SPLIT:-0.25}" ;;
    e006control)
      DESC="E006 control: one shared fuel for both copy commands"
      LANG_NAME=bff_fuel PREFIX=e006_control_seed
      EXTRA_ARGS="--fuel_mode shared --fuel_push ${E006_SHARED:-0.5}" ;;
    e006treatment)
      DESC="E006 treatment: separate push fuel and pull fuel"
      LANG_NAME=bff_fuel PREFIX=e006_treatment_seed
      EXTRA_ARGS="--fuel_mode split --fuel_push ${E006_SPLIT:-0.25} --fuel_pull ${E006_SPLIT:-0.25}" ;;
    # E007 revised, second attempt: plain BFF to epoch 16,000 (soup saved), then
    # each seed with a takeover at that point continues to epoch 24,000 in three
    # arms. Seeds 2 7 10 11 12 15 are the E001 seeds known to be above 1.0 at
    # epoch 16,000 (plain BFF is deterministic); the *_pilot names run only
    # those, the main names add seeds 21-40. Same log names for both.
    e007c_p1|e007c_p1_pilot)
      DESC="E007 revised, phase 1: plain BFF to epoch 16,000, soup saved"
      LANG_NAME=bff_lock8 PREFIX=e007c_p1_seed EXTRA_ARGS="--lock_stats"
      MAX_EPOCHS=16000 CHECKPOINT_AT=16000 ;;
    e007c_off|e007c_off_pilot)
      DESC="E007 revised, control: saved soup continued to 24,000 with the lock off"
      LANG_NAME=bff_lock8 PREFIX=e007c_off_seed EXTRA_ARGS="--lock_stats"
      MAX_EPOCHS=24000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e007c_loose|e007c_loose_pilot)
      DESC="E007 revised, loose arm: saved soup continued to 24,000 with a 4-bit lock"
      LANG_NAME=bff_lock4 PREFIX=e007c_loose_seed EXTRA_ARGS="--lock_stats"
      MAX_EPOCHS=24000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    e007c_strict|e007c_strict_pilot)
      DESC="E007 revised, strict arm: saved soup continued to 24,000 with a 2-bit lock"
      LANG_NAME=bff_lock2 PREFIX=e007c_strict_seed EXTRA_ARGS="--lock_stats"
      MAX_EPOCHS=24000 LOAD_PREFIX=e007c_p1_seed LOAD_EPOCH=16000 ;;
    # E007 revised, first attempt (switch at 8,192: no seed qualified).
    # E007 revised: plain BFF to epoch 8,192 (soup saved), then each seed that
    # has taken over continues in three arms. The *_pilot names run seeds 1-12
    # of the same experiments (same log names), so the main names skip them.
    e007b_p1|e007b_p1_pilot)
      DESC="E007 revised, phase 1: plain BFF to epoch 8,192, soup saved"
      LANG_NAME=bff_lock8 PREFIX=e007b_p1_seed EXTRA_ARGS="--lock_stats"
      MAX_EPOCHS=8192 CHECKPOINT_AT=8192 SEED_LAST=${E007B_LAST:-40} ;;
    e007b_off|e007b_off_pilot)
      DESC="E007 revised, control: saved soup continued with the lock off"
      LANG_NAME=bff_lock8 PREFIX=e007b_off_seed EXTRA_ARGS="--lock_stats"
      LOAD_PREFIX=e007b_p1_seed LOAD_EPOCH=8192 SEED_LAST=${E007B_LAST:-40} ;;
    e007b_loose|e007b_loose_pilot)
      DESC="E007 revised, loose arm: saved soup continued with a 4-bit lock"
      LANG_NAME=bff_lock4 PREFIX=e007b_loose_seed EXTRA_ARGS="--lock_stats"
      LOAD_PREFIX=e007b_p1_seed LOAD_EPOCH=8192 SEED_LAST=${E007B_LAST:-40} ;;
    e007b_strict|e007b_strict_pilot)
      DESC="E007 revised, strict arm: saved soup continued with a 2-bit lock"
      LANG_NAME=bff_lock2 PREFIX=e007b_strict_seed EXTRA_ARGS="--lock_stats"
      LOAD_PREFIX=e007b_p1_seed LOAD_EPOCH=8192 SEED_LAST=${E007B_LAST:-40} ;;
    e007pilot)
      DESC="E007 pilot: strict lock, seeds 101-105, judged on takeover only"
      LANG_NAME=bff_lock${E007_STRICT:-2} PREFIX=e007_pilot_seed SEED_FIRST=101 SEED_LAST=105
      EXTRA_ARGS="--lock_stats" ;;
    e007control)
      DESC="E007 control: the lock never blocks a write"
      LANG_NAME=bff_lock8 PREFIX=e007_control_seed EXTRA_ARGS="--lock_stats" ;;
    e007loose)
      DESC="E007 loose arm: key fits when 4 or fewer bits differ"
      LANG_NAME=bff_lock4 PREFIX=e007_loose_seed EXTRA_ARGS="--lock_stats" ;;
    e007strict)
      DESC="E007 strict arm: key fits when 2 (or E007_STRICT) or fewer bits differ"
      LANG_NAME=bff_lock${E007_STRICT:-2} PREFIX=e007_strict_seed EXTRA_ARGS="--lock_stats" ;;
    e007pilot3)
      DESC="E007 fallback pilot: strict lock loosened to 3 bits, seeds 101-105, takeover only"
      LANG_NAME=bff_lock3 PREFIX=e007_pilot3_seed SEED_FIRST=101 SEED_LAST=105
      EXTRA_ARGS="--lock_stats" ;;
    e007pilot4)
      DESC="E007 loose-arm pilot (not pre-registered): 4-bit lock, seeds 101-105, takeover only"
      LANG_NAME=bff_lock4 PREFIX=e007_pilot4_seed SEED_FIRST=101 SEED_LAST=105
      EXTRA_ARGS="--lock_stats" ;;
    e007strict3)
      DESC="E007 strict arm, fallback: key fits when 3 or fewer bits differ"
      LANG_NAME=bff_lock3 PREFIX=e007_strict3_seed EXTRA_ARGS="--lock_stats" ;;
    e003)
      DESC="E003: smaller soup, 2^15 programs instead of 2^17"
      PREFIX=e003_n15_seed EXTRA_ARGS="--num 32768" ;;
    e002)
      DESC="E002: no random mutation at all"
      PREFIX=e002_nomut_seed EXTRA_ARGS="--mutation_prob 0" ;;
    e005)
      DESC="E005: four times longer, 64,000 epochs instead of 16,000"
      PREFIX=e005_long_seed MAX_EPOCHS=64000 ;;
    e004)
      DESC="E004: larger soup, 2^19 programs instead of 2^17"
      PREFIX=e004_n19_seed EXTRA_ARGS="--num 524288" ;;
    *) return 1 ;;
  esac
  # FIRST / LAST in the environment still override the seed range, as before.
  case "$1" in
    e009_bench_*) SEEDS="2" ;;
    e009_cal_*|e009_off_*|e009_on_*) SEEDS="2 7 10 11 12 15" ;;
    soups_21_60) SEEDS="$(seq -s ' ' 21 60)" ;;
    b9_mut0) SEEDS="401 402 403 404" ;;
    b9_mut05) SEEDS="411 412 413 414" ;;
    b9_mut2) SEEDS="421 422 423 424 441 442 443 444" ;;
    b9_mut4) SEEDS="431 432 433 434" ;;
    b8_mut0) SEEDS="301 302 303 304" ;;
    b8_mut025) SEEDS="311 312 313 314" ;;
    b8_mut05) SEEDS="321 322 323 324" ;;
    b8_mut2) SEEDS="331 332 333 334" ;;
    b8_mut4) SEEDS="341 342 343 344" ;;
    b8_top) SEEDS="351 352 353 354 355 356" ;;
    b7_invade) SEEDS="101 102 103 104 105 106" ;;
    b7_time) SEEDS="111 112 113 114 115 116" ;;
    b7_pairs) SEEDS="$(seq -s ' ' 201 2 229)" ;;   # first repeat of each pair
    b7_pairs2) SEEDS="$(seq -s ' ' 202 2 230)" ;;  # second repeat
    b6_nomut) SEEDS="11 12 21 22 31 32" ;;
    rr_rep) SEEDS="705 743 745 748 754 755 759 779 781 786 788 789 791 793 800" ;;   # filled from e015_make_starts.py output
    rr_ext) SEEDS="503 507 509 547 557 582 596 598 603" ;;   # filled from e015_make_starts.py output
    rr_mix) SEEDS="$(seq -s ' ' 501 605)" ;;
    rev_mix) SEEDS="11 12 21 22 31 32" ;;
    b6_mix) SEEDS="11 12 13 14 21 22 23 24 31 32 33 34" ;;
    c0_plateau) SEEDS="2 12" ;;
    c0_scratch) SEEDS="1 2 3 4 5" ;;
    e013_*) SEEDS="21 22 23 121 122 123 151 152 153" ;;
    e010_*) SEEDS="2 7 10 11 12 15" ;;
    e007c_*_pilot) SEEDS="2 7 10 11 12 15" ;;
    e007c_*) SEEDS="2 7 10 11 12 15 $(seq -s ' ' 21 40)" SEED_FIRST=1 SEED_LAST=40 ;;
    e007b_*_pilot) SEED_LAST=12 ;;
    e007b_*) ;;
    *pilot) ;;
    *) SEED_FIRST=${FIRST:-$SEED_FIRST} SEED_LAST=${LAST:-$SEED_LAST} ;;
  esac
}
