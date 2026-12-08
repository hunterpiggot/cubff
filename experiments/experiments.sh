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
# and returns 1 for an unknown name.
#
# To add an experiment, add a case below and its name to EXP_NAMES.

EXP_NAMES="e006pilot e006control e006treatment e003 e002 e005 e004"

exp_config() {
  PREFIX= LANG_NAME=bff_noheads EXTRA_ARGS= MAX_EPOCHS=16000
  SEED_FIRST=1 SEED_LAST=20 DESC=
  case "$1" in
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
    *pilot) ;;
    *) SEED_FIRST=${FIRST:-$SEED_FIRST} SEED_LAST=${LAST:-$SEED_LAST} ;;
  esac
}
