#!/usr/bin/env bash
# One GPU worker of the multi-GPU queue. Every GPU machine runs one (one
# seed per GPU at a time). Normally driven through queue.sh:
#   queue.sh start    start this machine's worker in the background
#   queue.sh stop     stop it after the current seed
#   queue.sh pause    kill the current seed now (it is requeued for any free
#                     GPU) and take no new work until "queue.sh resume"
#
# Loop: health check (nvidia-smi) -> claim the next free seed from the
# coordinator -> fetch the pinned binary and any saved soup it starts from ->
# run it with run_seeds.sh in a scratch folder (~/alife/work/run) -> send a
# heartbeat every minute and the partial log every 5 minutes -> send the
# finished log (and saved soups) back -> report it done.
# A seed is killed and requeued if GAME_PATTERN matches a running process
# (a game started) or the worker is paused. If the coordinator can't be
# reached when a seed finishes, the results wait in the scratch folder and
# are sent before any new work. Output: ~/alife/work/worker.out.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=cluster_lib.sh
source "$HERE/cluster_lib.sh"
WORK=${WORK_DIR:-$HOME/alife/work}
RUNW=$WORK/run
PIDFILE=$WORK/worker.pid STOPFILE=$WORK/stop PAUSEFILE=$WORK/paused
PENDING=$WORK/pending   # a finished seed whose results are not sent yet
LOG=$WORK/worker.out
POLL=${WORKER_POLL:-60} BEAT=${WORKER_BEAT:-60} PUSH_EVERY=${WORKER_PUSH:-300}
HEALTH_RETRY=${WORKER_HEALTH_RETRY:-300}
mkdir -p "$RUNW" "$WORK/bin"

now() { date '+%Y-%m-%d %H:%M:%S'; }
say() { echo "[$(now)] $*"; }
alive() { [[ -f $PIDFILE ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

gpu_vram() {  # total VRAM in MB, empty if the GPU is not usable
  nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -n 1 | tr -dc 0-9 || true
}
pause_reason() {
  [[ -f $PAUSEFILE ]] && { echo "paused by hand"; return; }
  if [[ -n ${GAME_PATTERN:-} ]] && pgrep -f -- "$GAME_PATTERN" > /dev/null 2>&1; then
    echo "paused: game running"; return; fi
  return 0
}
report() { cx seen "$NODE" "$@" > /dev/null 2>&1 || true; }

fetch_inputs() {  # binary and starting soup for the claimed seed (spec loaded)
  local ck
  if [[ ! -x $WORK/bin/$BIN ]]; then
    cx send-bin "$BIN" > "$WORK/bin/$BIN.tmp" && chmod +x "$WORK/bin/$BIN.tmp" && mv "$WORK/bin/$BIN.tmp" "$WORK/bin/$BIN"
  fi
  if [[ -n ${LOAD_PREFIX:-} ]]; then
    ck=$(printf 'ckpt/%s%s/%010d.dat' "$LOAD_PREFIX" "$SEED" "$LOAD_EPOCH")
    if [[ ! -s $RUNW/$ck ]]; then
      mkdir -p "$(dirname "$RUNW/$ck")"
      cx send "$ck" > "$RUNW/$ck.tmp" && mv "$RUNW/$ck.tmp" "$RUNW/$ck"
    fi
    # Origin tags of a mixed starting soup, if the coordinator has them.
    if [[ ! -s $RUNW/${ck%.dat}.tag ]] && cx send "${ck%.dat}.tag" > "$RUNW/${ck%.dat}.tag.tmp" 2> /dev/null; then
      mv "$RUNW/${ck%.dat}.tag.tmp" "$RUNW/${ck%.dat}.tag"
    else
      rm -f "$RUNW/${ck%.dat}.tag.tmp"
    fi
    cx send "$LOAD_PREFIX$SEED.csv" > "$RUNW/$LOAD_PREFIX$SEED.csv.tmp" && mv "$RUNW/$LOAD_PREFIX$SEED.csv.tmp" "$RUNW/$LOAD_PREFIX$SEED.csv"
  fi
}

send_results() {  # spec loaded: send log/.skip and saved soups, then finish
  local log=$PREFIX$SEED.csv
  if [[ $STATUS == 0 ]]; then
    if [[ -f $RUNW/$log.skip ]]; then cx recv "$log.skip" < /dev/null || return 1
    elif [[ -f $RUNW/$log ]]; then cx recv "$log" < "$RUNW/$log" || return 1; fi
    if [[ -n ${CHECKPOINT_AT:-} && -d $RUNW/ckpt/$PREFIX$SEED ]]; then
      tar -C "$RUNW" -cf - "ckpt/$PREFIX$SEED" | cx recv-tar || return 1
    fi
  fi
  cx finish "$NAME" "$SEED" "$NODE" "$STATUS" "$T0" "$T1" "$SECS" || return 1
}

flush_pending() {  # results of a finished seed that could not be sent yet
  [[ -f $PENDING ]] || return 0
  # shellcheck disable=SC1090
  source "$PENDING"
  if send_results; then rm -f "$PENDING"; say "results of $NAME seed $SEED sent"; return 0; fi
  say "coordinator unreachable; $NAME seed $SEED results still waiting"; return 1
}

kill_run() { kill -TERM -- "-$1" 2>/dev/null || kill -TERM "$1" 2>/dev/null || true; wait "$1" 2>/dev/null || true; }

run_one() {  # claim and run one seed; returns 1 if there was nothing to do
  local spec vram=$1 pid tick=0 why= rc log
  spec=$(cx claim "$NODE" "$vram") || { say "claim failed (coordinator unreachable?)"; return 1; }
  [[ -n $spec ]] || return 1
  NAME= PREFIX= LANG_NAME= EXTRA_ARGS= MAX_EPOCHS= SEEDS= SEED_FIRST= SEED_LAST=
  CHECKPOINT_AT= LOAD_PREFIX= LOAD_EPOCH= DESC= BIN= VRAM_MB=0 KIND= SEED=
  # shellcheck disable=SC1090
  source <(printf '%s\n' "$spec")
  log=$PREFIX$SEED.csv
  say "----- $KIND $NAME seed $SEED ($DESC) -----"
  if ! fetch_inputs; then
    say "could not fetch the binary or starting soup; giving the seed back"
    cx release "$NAME" "$SEED" "$NODE" "fetch failed on $NODE" > /dev/null 2>&1 || true
    return 0
  fi
  rm -f "$RUNW/$log" "$RUNW/$log.partial" "$RUNW/$log.skip" "$RUNW/${PREFIX}_seconds.csv"
  rm -rf "${RUNW:?}/ckpt/$PREFIX$SEED"
  report "running $NAME seed $SEED"
  T0=$(date +%s)
  RUN_DIR=$RUNW BIN=$WORK/bin/$BIN PREFIX=$PREFIX LANG_NAME=$LANG_NAME EXTRA_ARGS=$EXTRA_ARGS \
    MAX_EPOCHS=$MAX_EPOCHS CHECKPOINT_AT=$CHECKPOINT_AT LOAD_PREFIX=$LOAD_PREFIX LOAD_EPOCH=$LOAD_EPOCH \
    SUMMARY_FIRST=1 SUMMARY_LAST=0 setsid "$HERE/run_seeds.sh" "$SEED" "$SEED" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 5; tick=$((tick + 5))
    why=$(pause_reason)
    if [[ -n $why ]]; then
      say "$why: killing $NAME seed $SEED and requeueing it"
      kill_run "$pid"
      cx release "$NAME" "$SEED" "$NODE" "$why on $NODE" > /dev/null 2>&1 || true
      return 0
    fi
    if (( tick % BEAT == 0 )); then
      rc=0; cx beat "$NAME" "$SEED" "$NODE" > /dev/null 2>&1 || rc=$?
      if (( rc == 3 )); then
        say "claim on $NAME seed $SEED was taken back (heartbeats lost); stopping it"
        kill_run "$pid"; return 0
      fi
    fi
    if (( tick % PUSH_EVERY == 0 )) && [[ -f $RUNW/$log.partial ]]; then
      cx recv "$log.partial" < "$RUNW/$log.partial" > /dev/null 2>&1 || true
    fi
  done
  STATUS=0; wait "$pid" || STATUS=$?
  T1=$(date +%s)
  SECS=$(awk -F, -v s="$SEED" '$1 == s { v = $2 } END { print v }' "$RUNW/${PREFIX}_seconds.csv" 2>/dev/null || true)
  SECS=${SECS:-$((T1 - T0))}
  say "$NAME seed $SEED ended (exit $STATUS) after $((T1 - T0)) s"
  { for v in NAME PREFIX SEED STATUS T0 T1 SECS CHECKPOINT_AT; do printf '%s=%q\n' "$v" "${!v}"; done; } > "$PENDING"
  flush_pending || true
  return 0
}

runner() {
  echo $$ > "$PIDFILE"
  trap 'rm -f "$PIDFILE"; report "stopped"' EXIT
  say "===== worker $NODE started (coordinator: $COORD, pid $$) ====="
  local last= why vram
  while :; do
    if [[ -f $STOPFILE ]]; then rm -f "$STOPFILE"; say "===== stop requested, worker exiting ====="; return 0; fi
    flush_pending || { sleep "$POLL"; continue; }
    why=$(pause_reason)
    if [[ -n $why ]]; then
      [[ $last == "$why" ]] || say "$why"; last=$why
      report "$why"; sleep "$POLL"; continue
    fi
    vram=$(gpu_vram)
    if [[ -z $vram ]]; then
      [[ $last == unhealthy ]] || say "health check failed: nvidia-smi does not see a GPU; retrying every ${HEALTH_RETRY}s"
      last=unhealthy; report "unhealthy: nvidia-smi failed"; sleep "$HEALTH_RETRY"; continue
    fi
    if ! cx seen "$NODE" "idle, ${vram} MB GPU" > /dev/null 2>&1; then
      [[ $last == nocoord ]] || say "coordinator $COORD unreachable, waiting"
      last=nocoord; sleep "$POLL"; continue
    fi
    if run_one "$vram"; then last=
    else
      [[ $last == empty ]] || say "nothing to run, waiting for work"
      last=empty; sleep "$POLL"
    fi
  done
}

case "${1:-status}" in
  start)
    if alive; then echo "worker $NODE already running (pid $(cat "$PIDFILE"))"; exit 0; fi
    rm -f "$STOPFILE"
    setsid nohup "$0" runner >> "$LOG" 2>&1 < /dev/null &
    sleep 1
    alive && echo "worker $NODE started; output goes to $LOG" || { echo "worker failed to start, see $LOG" >&2; exit 1; } ;;
  stop)
    if alive; then touch "$STOPFILE"; echo "worker $NODE will stop after the current seed"
    else echo "worker $NODE is not running"; fi ;;
  pause)  touch "$PAUSEFILE"; echo "worker $NODE paused (current seed, if any, is killed and requeued within 5 s)" ;;
  resume) rm -f "$PAUSEFILE"; echo "worker $NODE resumed" ;;
  status)
    if alive; then echo "worker $NODE: running (pid $(cat "$PIDFILE"))"; else echo "worker $NODE: NOT running"; fi
    [[ -f $PAUSEFILE ]] && echo "  paused by hand (queue.sh resume)"
    [[ -f $PENDING ]] && echo "  results waiting to be sent: $(grep -E '^(NAME|SEED)=' "$PENDING" | tr '\n' ' ')"
    tail -n 5 "$LOG" 2>/dev/null | sed 's/^/  /' || true ;;
  runner) runner ;;
  *) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
