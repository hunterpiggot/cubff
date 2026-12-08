#!/usr/bin/env bash
# Run queue with two lanes: pilots go first, full experiments wait.
#
#   experiments/queue.sh add EXP...     add full experiments to the END of the queue
#   experiments/queue.sh pilot EXP...   add pilots AHEAD of every full experiment
#                                       (behind any pilots already waiting)
#   experiments/queue.sh list           what is running and what is waiting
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

is_complete() {  # LOG_FILE: does it reach MAX_EPOCHS?
  [[ -f "$1" ]] || return 1
  local e
  e=$(tail -n 1 "$1" | cut -d, -f1)
  [[ "$e" =~ ^[0-9]+$ ]] && (( e >= MAX_EPOCHS ))
}

next_seed() {  # first unfinished seed of the experiment set by exp_config
  local s
  for s in $(seq "$SEED_FIRST" "$SEED_LAST"); do
    is_complete "$RUN_DIR/${PREFIX}${s}.csv" || { echo "$s"; return; }
  done
}

seeds_done() {
  local s n=0
  for s in $(seq "$SEED_FIRST" "$SEED_LAST"); do
    is_complete "$RUN_DIR/${PREFIX}${s}.csv" && n=$(( n + 1 ))
  done
  echo "$n"
}

runner_alive() { [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

queued() { grep -qE "^(pilot|full) $1\$" "$QFILE"; }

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
      "$(seeds_done)" "$(( SEED_LAST - SEED_FIRST + 1 ))" "$DESC"
    n=$(( n + 1 ))
  done < "$QFILE"
  return 0
}

runner() {
  echo $$ > "$PIDFILE"
  trap 'rm -f "$PIDFILE" "$CURRENT"' EXIT
  echo "===== queue runner started at $(now) (pid $$) ====="
  local waiting= line kind exp seed status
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
    echo "$kind $exp, seed $seed of $SEED_FIRST-$SEED_LAST (started $(now))" > "$CURRENT"
    echo "----- $kind $exp seed $seed ($DESC) -----"
    status=0
    PREFIX=$PREFIX LANG_NAME=$LANG_NAME EXTRA_ARGS=$EXTRA_ARGS MAX_EPOCHS=$MAX_EPOCHS \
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
          check_names "$@"; locked do_add full "$@" ;;
  pilot)  (( $# )) || { echo "usage: queue.sh pilot EXP..." >&2; exit 1; }
          check_names "$@"; locked do_add pilot "$@" ;;
  remove) locked do_remove "$@" ;;
  list)   do_list ;;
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
