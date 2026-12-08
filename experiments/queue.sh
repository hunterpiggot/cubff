#!/usr/bin/env bash
# Run queue with two lanes: pilots go first, full experiments wait.
#
#   experiments/queue.sh add EXP...     add full experiments to the END of the queue
#   experiments/queue.sh pilot EXP...   add pilots AHEAD of every full experiment
#                                       (behind any pilots already waiting)
#   experiments/queue.sh list           what is running and what is waiting
#   experiments/queue.sh status         list, plus per-seed progress of everything queued
#   experiments/queue.sh remove EXP...  take experiments off the queue
#   experiments/queue.sh start          start the runner in the background
#   experiments/queue.sh stop           stop the runner after the current seed
#
# The runner works one seed at a time. Before each seed it picks the first
# waiting pilot, or if there is none the first full experiment. So a pilot
# added while a full experiment is running starts as soon as the current
# seed ends (a few minutes), and the full experiment then carries on where it
# stopped. Finished seeds are never rerun, so stopping and restarting is safe.
#
# Each experiment is pinned to a copy of the simulator: "add" and "pilot" copy
# the current bin/main into the queue folder and that experiment's seeds use
# the copy. So build the experiment's branch FIRST, then add it; rebuilding
# bin/main later for another experiment cannot change or break queued runs.
# "pin EXP..." (re)pins experiments that are already queued to the current
# bin/main.
#
# Experiment names are defined in experiments/experiments.sh.
# Runner output goes to ~/alife/runs/queue.out.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
export RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
QDIR=${QUEUE_DIR:-$RUN_DIR/queue}
QFILE=$QDIR/queue.txt
LOCK=$QDIR/lock
PIDFILE=$QDIR/runner.pid
STOPFILE=$QDIR/stop
CURRENT=$QDIR/current.txt
LOG=${QUEUE_LOG:-$RUN_DIR/queue.out}
POLL=${QUEUE_POLL:-60}
# shellcheck source=experiments.sh
source "${EXPERIMENTS_FILE:-$HERE/experiments.sh}"
mkdir -p "$QDIR"
touch "$QFILE"

now() { date '+%Y-%m-%d %H:%M:%S'; }
locked() { ( flock 9; "$@" ) 9>"$LOCK"; }

is_complete() {  # LOG_FILE: does it reach MAX_EPOCHS (or is it marked skipped)?
  [[ -f "$1.skip" ]] && return 0
  [[ -f "$1" ]] || return 1
  local e
  e=$(tail -n 1 "$1" | cut -d, -f1)
  [[ "$e" =~ ^[0-9]+$ ]] && (( e >= MAX_EPOCHS ))
}

seed_list() {  # the experiment's seeds: SEEDS if set, else SEED_FIRST..SEED_LAST
  if [[ -n "${SEEDS:-}" ]]; then echo $SEEDS; else seq "$SEED_FIRST" "$SEED_LAST"; fi
}

next_seed() {  # first unfinished seed of the experiment set by exp_config
  local s
  for s in $(seed_list); do
    is_complete "$RUN_DIR/${PREFIX}${s}.csv" || { echo "$s"; return; }
  done
}

seeds_done() {
  local s n=0
  for s in $(seed_list); do
    is_complete "$RUN_DIR/${PREFIX}${s}.csv" && n=$(( n + 1 ))
  done
  echo "$n"
}

runner_alive() { [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

REPO=$(cd "$HERE/.." && pwd)
pin_file() { echo "$QDIR/bin/$1.path"; }

do_pin() {  # EXP...: copy the experiment's binary, check it can run it, record it
  local src sum dst e probe
  mkdir -p "$QDIR/bin"
  for e in "$@"; do
    exp_config "$e"
    # BIN_NAME comes from experiments.sh (default main; e.g. main_t128 for a
    # 128-byte build). BIN in the environment still overrides it.
    src=${BIN:-$REPO/bin/${BIN_NAME:-main}}
    [[ -x "$src" ]] || { echo "error: $src not found. Build first." >&2; exit 1; }
    sum=$(sha256sum "$src" | cut -c1-12)
    dst="$QDIR/bin/$(basename "$src")-$sum"
    [[ -x "$dst" ]] || { cp "$src" "$dst.tmp"; chmod +x "$dst.tmp"; mv "$dst.tmp" "$dst"; }
    probe=$(mktemp)
    # shellcheck disable=SC2086
    if ! "$dst" --lang "$LANG_NAME" --seed 1 --num 4096 --max_epochs 1 \
          --disable_output --log "$probe" $EXTRA_ARGS > /dev/null 2>&1 || [[ ! -s "$probe" ]]; then
      rm -f "$probe"
      echo "error: bin/main cannot run '$e' (--lang $LANG_NAME $EXTRA_ARGS)." >&2
      echo "       Check out and build that experiment's branch, then try again." >&2
      exit 1
    fi
    rm -f "$probe"
    echo "$dst" > "$(pin_file "$e")"
    echo "$e pinned to $(basename "$dst") (checkout $(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown))"
  done
}

queued() { grep -qE "^(pilot|full) $1\$" "$QFILE"; }

pin_new() {  # pin only experiments that are not queued yet
  local e
  for e in "$@"; do queued "$e" || do_pin "$e"; done
}

check_names() {
  local e
  for e in "$@"; do
    exp_config "$e" || { echo "unknown experiment '$e' (known: $EXP_NAMES)" >&2; exit 1; }
  done
}

do_add() {  # KIND EXP...
  local kind=$1 e tmp
  shift
  for e in "$@"; do
    if queued "$e"; then echo "$e is already queued"; continue; fi
    tmp=$(mktemp "$QDIR/q.XXXXXX")
    if [[ $kind == pilot ]]; then
      { grep '^pilot ' "$QFILE" || true; echo "pilot $e"; grep -v '^pilot ' "$QFILE" || true; } > "$tmp"
    else
      { cat "$QFILE"; echo "full $e"; } > "$tmp"
    fi
    mv "$tmp" "$QFILE"
    echo "queued $kind $e"
  done
}

do_remove() {  # EXP...
  local e tmp
  for e in "$@"; do
    tmp=$(mktemp "$QDIR/q.XXXXXX")
    grep -vE "^(pilot|full) $e\$" "$QFILE" > "$tmp" || true
    mv "$tmp" "$QFILE"
  done
}

pick() {  # first pilot, else first full
  grep -m1 '^pilot ' "$QFILE" || grep -m1 '^full ' "$QFILE" || true
}

do_list() {
  if runner_alive; then
    echo "runner: running (pid $(cat "$PIDFILE"))"
  else
    echo "runner: NOT running (start it with: experiments/queue.sh start)"
  fi
  [[ -s "$CURRENT" ]] && echo "now:    $(cat "$CURRENT")"
  if [[ ! -s "$QFILE" ]]; then echo "queue:  empty"; return; fi
  echo "queue (top runs next):"
  local kind e n=1
  while read -r kind e; do
    exp_config "$e" || { printf '  %d. %-6s %-15s unknown name\n' "$n" "$kind" "$e"; n=$(( n + 1 )); continue; }
    printf '  %d. %-6s %-15s %2s/%-2s seeds done   %s\n' "$n" "$kind" "$e" \
      "$(seeds_done)" "$(seed_list | wc -w)" "$DESC"
    n=$(( n + 1 ))
  done < "$QFILE"
  return 0
}

runner() {
  echo $$ > "$PIDFILE"
  trap 'rm -f "$PIDFILE" "$CURRENT"' EXIT
  echo "===== queue runner started at $(now) (pid $$) ====="
  local waiting= line kind exp seed status bin
  while :; do
    if [[ -f "$STOPFILE" ]]; then
      rm -f "$STOPFILE"
      echo "===== stop requested, runner exiting at $(now) ====="
      return 0
    fi
    # Somebody else's soup (e.g. an old run_queue.sh) is using the GPU.
    if pgrep -f "run_seeds.sh" > /dev/null || pgrep -f "bin/main --lang" > /dev/null; then
      [[ $waiting == other ]] || echo "another soup is running, waiting... ($(now))"
      waiting=other; sleep "$POLL"; continue
    fi
    line=$(locked pick)
    if [[ -z "$line" ]]; then
      [[ $waiting == empty ]] || echo "queue is empty, waiting for work... ($(now))"
      waiting=empty; sleep "$POLL"; continue
    fi
    waiting=
    kind=${line%% *} exp=${line#* }
    if ! exp_config "$exp"; then
      echo "unknown experiment '$exp', removing it from the queue"
      locked do_remove "$exp"; continue
    fi
    seed=$(next_seed)
    if [[ -z "$seed" ]]; then
      echo "===== $kind $exp: all seeds finished at $(now) ====="
      echo "$(now) finished $kind $exp" >> "$QDIR/history.txt"
      locked do_remove "$exp"; continue
    fi
    echo "$kind $exp, seed $seed (started $(now))" > "$CURRENT"
    echo "----- $kind $exp seed $seed ($DESC) -----"
    status=0
    bin=$REPO/bin/main
    [[ -s "$(pin_file "$exp")" ]] && bin=$(cat "$(pin_file "$exp")")
    CHECKPOINT_AT=$CHECKPOINT_AT LOAD_PREFIX=$LOAD_PREFIX LOAD_EPOCH=$LOAD_EPOCH \
    BIN=$bin PREFIX=$PREFIX LANG_NAME=$LANG_NAME EXTRA_ARGS=$EXTRA_ARGS MAX_EPOCHS=$MAX_EPOCHS \
      SUMMARY_FIRST=$SEED_FIRST SUMMARY_LAST=$SEED_LAST \
      "$HERE/run_seeds.sh" "$seed" "$seed" || status=$?
    : > "$CURRENT"
    if (( status != 0 )); then
      echo "!!!!! $kind $exp seed $seed FAILED (exit $status) at $(now); removed from the queue"
      echo "$(now) FAILED $kind $exp seed $seed exit $status" >> "$QDIR/history.txt"
      locked do_remove "$exp"
    fi
  done
}

cmd=${1:-list}
shift || true
case "$cmd" in
  add)    (( $# )) || { echo "usage: queue.sh add EXP..." >&2; exit 1; }
          check_names "$@"; pin_new "$@"; locked do_add full "$@" ;;
  pilot)  (( $# )) || { echo "usage: queue.sh pilot EXP..." >&2; exit 1; }
          check_names "$@"; pin_new "$@"; locked do_add pilot "$@" ;;
  pin)    (( $# )) || { echo "usage: queue.sh pin EXP..." >&2; exit 1; }
          check_names "$@"; do_pin "$@" ;;
  remove) locked do_remove "$@" ;;
  list)   do_list ;;
  status) do_list
          while read -r kind e; do
            [[ -n "$e" ]] || continue
            echo; echo "--- $e ---"
            "$HERE/progress.sh" "$e" || true
          done < "$QFILE" ;;
  start)
    if runner_alive; then echo "runner already running (pid $(cat "$PIDFILE"))"; exit 0; fi
    rm -f "$STOPFILE"
    setsid nohup "$HERE/queue.sh" runner >> "$LOG" 2>&1 < /dev/null &
    sleep 1
    runner_alive && echo "runner started; output goes to $LOG" || { echo "runner failed to start, see $LOG" >&2; exit 1; } ;;
  stop)
    if runner_alive; then touch "$STOPFILE"; echo "runner will stop after the current seed"
    else echo "runner is not running"; fi ;;
  runner) runner ;;
  *) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
