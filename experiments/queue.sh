#!/usr/bin/env bash
# The run queue, shared by every GPU machine. Two lanes: pilots go first,
# full experiments wait. Each GPU machine runs a worker that takes the next
# free seed, so a faster GPU simply takes more seeds.
#
#   experiments/queue.sh add EXP...     add full experiments to the END of the queue
#   experiments/queue.sh pilot EXP...   add pilots AHEAD of every full experiment
#   experiments/queue.sh pin EXP...     re-pin queued experiments to the current build
#   experiments/queue.sh remove EXP...  take experiments off the queue
#   experiments/queue.sh list           queue, nodes, and which seed runs where
#   experiments/queue.sh status         list, plus one row per run (runs.sh)
#   experiments/queue.sh history [N]    last N finished / failed / requeued events
#   experiments/queue.sh fetch 'GLOB'.. copy logs from the coordinator to this
#                                       machine's ~/alife/runs (for score scripts)
#   experiments/queue.sh start | stop   start this machine's worker / stop it
#                                       after the current seed
#   experiments/queue.sh pause | resume kill this machine's current seed (it is
#                                       requeued) and take no work / take work again
#   experiments/queue.sh worker         this machine's worker status and log tail
#   experiments/queue.sh import         one-off: move the old single-machine
#                                       queue on this machine to the coordinator
#
# "add", "pilot" and "pin" read the experiment from experiments/experiments.sh
# and pin bin/main (or the experiment's BIN_NAME) of the checkout you run
# them FROM, so cd into the experiment's worktree first. The settings are
# frozen when queued and the binary is copied to the coordinator, so later
# rebuilds or branch switches can't change queued runs.
#
# Machines and the coordinator are set in ~/.config/alife/cluster.conf (see
# experiments/CLUSTER.md). Results land in the coordinator's ~/alife/runs
# under the usual names; queue/jobs.csv there records which node ran each seed.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=cluster_lib.sh
source "$HERE/cluster_lib.sh"
export RUN_DIR=${RUN_DIR:-$HOME/alife/runs}

# Where experiment definitions and builds come from: the checkout we are in.
SRC=$(git rev-parse --show-toplevel 2>/dev/null || true)
[[ -n $SRC && -f $SRC/experiments/experiments.sh ]] || SRC=$(cd "$HERE/.." && pwd)

load_defs() {
  # shellcheck source=experiments.sh
  source "$SRC/experiments/experiments.sh"
}

check_names() {
  local e
  for e in "$@"; do
    exp_config "$e" || { echo "unknown experiment '$e' in $SRC (known: $EXP_NAMES)" >&2; exit 1; }
  done
}

do_put() {  # KIND EXP: freeze settings, pin the binary, send both
  local kind=$1 e=$2 src sum name probe seeds v
  exp_config "$e"
  src=${BIN:-$SRC/bin/${BIN_NAME:-main}}
  [[ -x $src ]] || { echo "error: $src not found. Build first." >&2; exit 1; }
  if [[ -z ${NO_PROBE:-} ]]; then
    probe=$(mktemp)
    # shellcheck disable=SC2086
    if ! "$src" --lang "$LANG_NAME" --seed 1 --num 4096 --max_epochs 1 \
          --disable_output --log "$probe" $EXTRA_ARGS > /dev/null 2>&1 || [[ ! -s $probe ]]; then
      rm -f "$probe"
      echo "error: $src cannot run '$e' (--lang $LANG_NAME $EXTRA_ARGS)." >&2
      echo "       Check out and build that experiment's branch, then try again." >&2
      exit 1
    fi
    rm -f "$probe"
  fi
  sum=$(sha256sum "$src" | cut -c1-12)
  name="$(basename "$src" | sed -E 's/-[0-9a-f]{12}$//')-$sum"
  cx has-bin "$name" || cx recv-bin "$name" < "$src"
  if [[ -n ${SEEDS:-} ]]; then seeds=$SEEDS; else seeds=$(seq -s ' ' "$SEED_FIRST" "$SEED_LAST"); fi
  local NAME=$e SEEDS=$seeds BIN=$name VRAM_MB=${VRAM_MB:-0} ADDED_FROM
  ADDED_FROM="$(hostname -s):$SRC@$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo unknown) $(date '+%F %T')"
  for v in NAME PREFIX LANG_NAME EXTRA_ARGS MAX_EPOCHS SEEDS SEED_FIRST SEED_LAST \
           CHECKPOINT_AT LOAD_PREFIX LOAD_EPOCH DESC BIN VRAM_MB ADDED_FROM; do
    printf '%s=%q\n' "$v" "${!v:-}"
  done | cx put "$kind" "$e"
  echo "  $e: binary $name, seeds $seeds"
}

do_import() {  # old queue on this machine -> coordinator, same order
  local old=$RUN_DIR/queue kind e
  [[ -s $old/queue.txt ]] || { echo "no old queue at $old/queue.txt"; exit 0; }
  if [[ -f $old/runner.pid ]] && kill -0 "$(cat "$old/runner.pid")" 2>/dev/null; then
    echo "the old runner is still going (pid $(cat "$old/runner.pid")). Stop it first and wait for its seed:" >&2
    echo "  touch $old/stop" >&2; exit 1
  fi
  load_defs
  # Read the old queue on fd 3: the ssh calls inside do_put read stdin.
  while read -r kind e <&3; do
    [[ -n ${e:-} ]] || continue
    check_names "$e"
    BIN=$(cat "$old/bin/$e.path" 2>/dev/null || true) NO_PROBE=1 do_put "$kind" "$e" < /dev/null
  done 3< "$old/queue.txt"
  mv "$old/queue.txt" "$old/queue.txt.imported"
  echo "old queue moved; its file is kept as $old/queue.txt.imported"
}

cmd=${1:-list}
shift || true
case "$cmd" in
  add|pilot|pin)
    (( $# )) || { echo "usage: queue.sh $cmd EXP..." >&2; exit 1; }
    [[ $cmd == add ]] && kind=full || kind=$cmd
    load_defs; check_names "$@"
    for e in "$@"; do do_put "$kind" "$e"; done ;;
  remove)  cx remove "$@" ;;
  list)    cx list ;;
  status)  cx list; echo
           nums=$(cx queued | sed -nE 's/^e0*([0-9]+).*/\1/p' | sort -un | paste -sd, -)
           [[ -n $nums ]] && "$HERE/runs.sh" "$nums" ;;
  history) cx history "${1:-20}" ;;
  fetch)   (( $# )) || { echo "usage: queue.sh fetch 'GLOB'..." >&2; exit 1; }
           [[ $COORD == local ]] && { echo "this machine is the coordinator; files are already in $RUN_DIR"; exit 0; }
           mkdir -p "$RUN_DIR"; cx fetch "$@" | tar -C "$RUN_DIR" -xvf - ;;
  start|stop|pause|resume) "$HERE/worker.sh" "$cmd" ;;
  worker)  "$HERE/worker.sh" status ;;
  import)  do_import ;;
  *) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
