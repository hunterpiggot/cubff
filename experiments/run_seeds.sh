#!/usr/bin/env bash
# Run a batch of BFF soup seeds unattended and summarise each one.
#
# Usage:   experiments/run_seeds.sh [FIRST_SEED] [LAST_SEED]
# Example: experiments/run_seeds.sh 1 20
#
# Settings can be overridden with environment variables:
#   RUN_DIR     where logs go                 (default: ~/alife/runs)
#   MAX_EPOCHS  epochs per seed               (default: 16000)
#   LANG_NAME   CuBFF --lang value            (default: bff)
#   THRESHOLD   higher_entropy value that counts as a transition (default: 1.0)
#   PREFIX      log file prefix               (default: bff_seed)
#   EXTRA_ARGS  extra CuBFF flags, e.g. "--mutation_prob 0" or "--num 32768"
#   SUMMARY_FIRST, SUMMARY_LAST  seed range the summary covers
#               (default: FIRST_SEED and LAST_SEED; queue.sh runs one seed at a
#               time and sets these so the summary covers the whole experiment)
#   BIN         simulator binary             (default: bin/main in this repo)
#   CHECKPOINT_AT  save the soup every this many epochs into
#               RUN_DIR/ckpt/PREFIX<seed>/ (must be a multiple of 64)
#   LOAD_PREFIX, LOAD_EPOCH  continue from the soup that the run with prefix
#               LOAD_PREFIX saved at LOAD_EPOCH for the same seed. If that
#               run's entropy at LOAD_EPOCH was not above THRESHOLD the seed is
#               not run: an empty PREFIX<seed>.csv.skip file marks it as done.
#
# A seed whose log already reaches MAX_EPOCHS is skipped, so the script can be
# stopped and restarted. Each run writes to a .partial file first and is
# renamed only when it finishes, so an interrupted run is never mistaken for
# a finished one.
set -euo pipefail

FIRST=${1:-1}
LAST=${2:-20}
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
MAX_EPOCHS=${MAX_EPOCHS:-16000}
LANG_NAME=${LANG_NAME:-bff}
THRESHOLD=${THRESHOLD:-1.0}
PREFIX=${PREFIX:-bff_seed}
EXTRA_ARGS=${EXTRA_ARGS:-}
CHECKPOINT_AT=${CHECKPOINT_AT:-}
LOAD_PREFIX=${LOAD_PREFIX:-}
LOAD_EPOCH=${LOAD_EPOCH:-}
SUMMARY_FIRST=${SUMMARY_FIRST:-$FIRST}
SUMMARY_LAST=${SUMMARY_LAST:-$LAST}

HERE=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$HERE/bin/main}
SUMMARY="$RUN_DIR/${PREFIX}_summary.csv"

if [[ ! -x "$BIN" ]]; then
  echo "error: $BIN not found. Build CuBFF first (see README)." >&2
  exit 1
fi
mkdir -p "$RUN_DIR"

last_epoch() { tail -n 1 "$1" | cut -d, -f1; }

is_complete() {
  [[ -f "$1.skip" ]] && return 0
  [[ -f "$1" ]] || return 1
  local e
  e=$(last_epoch "$1")
  [[ "$e" =~ ^[0-9]+$ ]] && (( e >= MAX_EPOCHS ))
}

for seed in $(seq "$FIRST" "$LAST"); do
  log="$RUN_DIR/${PREFIX}${seed}.csv"
  if is_complete "$log"; then
    echo "[seed $seed] already complete, skipping"
    continue
  fi
  # A run whose runner was stopped after the simulator finished but before
  # the rename: keep it instead of running the seed again.
  if is_complete "$log.partial"; then
    mv "$log.partial" "$log"
    echo "[seed $seed] found a finished .partial log, kept it"
    continue
  fi
  more_args=()
  if [[ -n "$CHECKPOINT_AT" ]]; then
    mkdir -p "$RUN_DIR/ckpt"
    more_args+=(--checkpoint_dir "$RUN_DIR/ckpt/${PREFIX}${seed}" --save_interval "$CHECKPOINT_AT")
  fi
  if [[ -n "$LOAD_PREFIX" ]]; then
    src_log="$RUN_DIR/${LOAD_PREFIX}${seed}.csv"
    ckpt=$(printf '%s/ckpt/%s%s/%010d.dat' "$RUN_DIR" "$LOAD_PREFIX" "$seed" "$LOAD_EPOCH")
    if [[ ! -f "$src_log" || ! -f "$ckpt" ]]; then
      echo "[seed $seed] ERROR: no finished $LOAD_PREFIX run with a soup saved at epoch $LOAD_EPOCH" >&2
      exit 1
    fi
    # Entropy in the log row written when the soup was saved (epoch + 1).
    h=$(awk -F, -v e="$(( LOAD_EPOCH + 1 ))" '$1 == e { print $4 }' "$src_log")
    if ! awk -v h="${h:-0}" -v thr="$THRESHOLD" 'BEGIN { exit !(h + 0 > thr) }'; then
      : > "$log.skip"
      echo "[seed $seed] no takeover at epoch $LOAD_EPOCH (entropy ${h:-missing}), not branched"
      continue
    fi
    more_args+=(--load "$ckpt")
    # Soup mixing: hidden origin tags next to the starting soup are followed
    # (experiments/mix_starts.py writes them).
    [[ -f "${ckpt%.dat}.tag" ]] && more_args+=(--origin_tags "${ckpt%.dat}.tag")
  fi
  echo "[seed $seed] starting at $(date '+%Y-%m-%d %H:%M:%S')"
  start=$(date +%s)
  "$BIN" --lang "$LANG_NAME" --seed "$seed" --max_epochs "$MAX_EPOCHS" \
    --disable_output --log "$log.partial" "${more_args[@]}" $EXTRA_ARGS
  mv "$log.partial" "$log"
  echo "$seed,$(( $(date +%s) - start ))" >> "$RUN_DIR/${PREFIX}_seconds.csv"
  echo "[seed $seed] finished in $(( $(date +%s) - start )) s"
done

# Summarise every finished seed in the range.
commit=$(git -C "$HERE" rev-parse --short HEAD 2>/dev/null || echo unknown)
echo "seed,transitioned,first_epoch_above_threshold,final_epoch,final_higher_entropy,max_higher_entropy,above_at_end,seconds" > "$SUMMARY"
done_count=0
trans_count=0
persist_count=0
for seed in $(seq "$SUMMARY_FIRST" "$SUMMARY_LAST"); do
  log="$RUN_DIR/${PREFIX}${seed}.csv"
  is_complete "$log" || continue
  [[ -f "$log" ]] || continue
  secs=$(awk -F, -v s="$seed" '$1==s {v=$2} END {print v}' "$RUN_DIR/${PREFIX}_seconds.csv" 2>/dev/null || true)
  line=$(awk -F, -v thr="$THRESHOLD" -v seed="$seed" -v secs="${secs:-}" '
    NR > 1 {
      if (first == "" && $4 + 0 > thr) first = $1
      if (max == "" || $4 + 0 > max) max = $4 + 0
      fe = $1; fh = $4
    }
    END { printf "%s,%s,%s,%s,%s,%s,%s,%s\n", seed, (first == "" ? "no" : "yes"), first, fe, fh, max, (fh + 0 > thr ? "above" : "below"), secs }' "$log")
  echo "$line" >> "$SUMMARY"
  done_count=$(( done_count + 1 ))
  [[ "$line" == *,yes,* ]] && trans_count=$(( trans_count + 1 ))
  [[ "$line" == *,above,* ]] && persist_count=$(( persist_count + 1 ))
done

echo
echo "Summary written to $SUMMARY"
echo "CuBFF commit: $commit   lang: $LANG_NAME   epochs: $MAX_EPOCHS   threshold: higher_entropy > $THRESHOLD   extra args: ${EXTRA_ARGS:-none}"
echo "Seeds finished: $done_count   transitioned (ever above threshold): $trans_count   still above at the end: $persist_count"
column -s, -t "$SUMMARY" 2>/dev/null || cat "$SUMMARY"
