#!/usr/bin/env bash
# Coordinator side of the multi-GPU queue. It lives on the always-on machine
# (alife-3050) next to the results in ~/alife/runs, and is only ever called
# by queue.sh and worker.sh, locally or over ssh. You don't run it yourself.
#
# State, all under ~/alife/runs/queue:
#   queue.txt          "pilot NAME" / "full NAME", top runs next (as before)
#   specs/NAME.env     the experiment's settings, frozen when it was queued
#   bin/               pinned simulator binaries
#   claims/NAME@SEED   a seed being run: "NODE START"; its time stamp is the
#                      worker's last heartbeat. Stale claims are requeued.
#   fails/NAME@SEED@NODE  that node failed that seed (it won't get it again)
#   nodes/NODE         the node's last report: "EPOCH STATE..."
#   jobs.csv           one row per attempt: which node ran which seed
#   history.txt        experiments finished or dropped
#
# A worker claims a seed, runs it in its own scratch folder, sends the log
# (and saved soups) back here with recv / recv-tar, then calls finish.
# So results land in ~/alife/runs under the same names whichever node ran
# them.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
export RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
QDIR=$RUN_DIR/queue
QFILE=$QDIR/queue.txt
LOCK=$QDIR/lock
SPECS=$QDIR/specs CLAIMS=$QDIR/claims FAILS=$QDIR/fails NODES=$QDIR/nodes
JOBS=$QDIR/jobs.csv
STALE=${CLAIM_STALE:-900}   # seconds without a heartbeat before a claim is requeued
MAX_FAILS=${MAX_FAILS:-2}   # failures of one seed (on different nodes) that drop the experiment
mkdir -p "$QDIR/bin" "$SPECS" "$CLAIMS" "$FAILS" "$NODES"
touch "$QFILE"
[[ -s $JOBS ]] || echo "experiment,prefix,seed,node,start,end,seconds,status" > "$JOBS"

now() { date '+%Y-%m-%d %H:%M:%S'; }
locked() { ( flock 9; "$@" ) 9>"$LOCK"; }
die() { echo "coord: $*" >&2; exit 1; }
okname() { [[ $1 =~ ^[A-Za-z0-9_.-]+$ ]] || die "bad name '$1'"; }
okpath() { [[ $1 =~ ^[A-Za-z0-9_./-]+$ && $1 != *..* && $1 != /* ]] || die "bad path '$1'"; }

load_spec() {  # NAME: set the experiment's variables from its spec
  NAME= PREFIX= LANG_NAME= EXTRA_ARGS= MAX_EPOCHS= SEEDS= SEED_FIRST= SEED_LAST=
  CHECKPOINT_AT= LOAD_PREFIX= LOAD_EPOCH= DESC= BIN= VRAM_MB=0 ADDED_FROM=
  [[ -f $SPECS/$1.env ]] || return 1
  # shellcheck disable=SC1090
  source "$SPECS/$1.env"
}

is_complete() {  # LOG_FILE
  [[ -f "$1.skip" ]] && return 0
  [[ -f "$1" ]] || return 1
  local e
  e=$(tail -n 1 "$1" | cut -d, -f1)
  [[ "$e" =~ ^[0-9]+$ ]] && (( e >= MAX_EPOCHS ))
}

queued() { grep -qE "^(pilot|full) $1\$" "$QFILE"; }

ledger() {  # NAME SEED NODE START END SECONDS STATUS (spec loaded)
  echo "$1,$PREFIX,$2,$3,$4,$5,$6,$7" >> "$JOBS"
}

claim_owner() { [[ -f $CLAIMS/$1@$2 ]] && cut -d' ' -f1 "$CLAIMS/$1@$2"; }

do_add() {  # KIND NAME (spec already written)
  local kind=$1 e=$2 tmp
  queued "$e" && { echo "$e is already queued (settings updated)"; return; }
  rm -f "$FAILS/$e@"*   # queued again: every node may try every seed again
  tmp=$(mktemp "$QDIR/q.XXXXXX")
  if [[ $kind == pilot ]]; then
    { grep '^pilot ' "$QFILE" || true; echo "pilot $e"; grep -v '^pilot ' "$QFILE" || true; } > "$tmp"
  else
    { cat "$QFILE"; echo "full $e"; } > "$tmp"
  fi
  mv "$tmp" "$QFILE"
  echo "queued $kind $e"
}

do_remove() {  # NAME...
  local e tmp
  for e in "$@"; do
    tmp=$(mktemp "$QDIR/q.XXXXXX")
    grep -vE "^(pilot|full) $e\$" "$QFILE" > "$tmp" || true
    mv "$tmp" "$QFILE"
  done
}

reap() {  # requeue seeds whose node stopped sending heartbeats
  local f e s node start age
  for f in "$CLAIMS"/*@*; do
    [[ -f $f ]] || continue
    age=$(( $(date +%s) - $(stat -c %Y "$f") ))
    (( age > STALE )) || continue
    e=${f##*/}; s=${e##*@}; e=${e%@*}
    read -r node start < "$f" || true
    load_spec "$e" || PREFIX=?
    ledger "$e" "$s" "$node" "$start" "$(date +%s)" "" "requeued (no heartbeat for ${age}s)"
    rm -f "$f"
    echo "$(now) requeued $e seed $s: $node silent for ${age}s" >> "$QDIR/history.txt"
  done
}

summary() {  # rewrite PREFIX_summary.csv over the whole experiment (spec loaded)
  BIN=/bin/true PREFIX=$PREFIX MAX_EPOCHS=$MAX_EPOCHS \
    SUMMARY_FIRST=$SEED_FIRST SUMMARY_LAST=$SEED_LAST \
    "$HERE/run_seeds.sh" 1 0 > /dev/null 2>&1 || true
}

do_claim() {  # NODE VRAM_MB: print the spec of the next free seed, plus SEED=
  local node=$1 vram=${2:-0} kind e s open snap
  reap
  snap=$(cat "$QFILE")
  # Log prefixes of everything queued: a seed that starts from another queued
  # experiment's saved soup waits until that seed has finished there.
  local qprefixes=" "
  while read -r kind e; do
    [[ -n ${e:-} ]] && load_spec "$e" && qprefixes+="$PREFIX "
  done <<< "$snap"
  while read -r kind e; do
    [[ -n ${e:-} ]] || continue
    if ! load_spec "$e"; then
      echo "$(now) dropped $e: no settings (queue it again with queue.sh add)" >> "$QDIR/history.txt"
      do_remove "$e"; continue
    fi
    (( ${VRAM_MB:-0} > 0 && vram > 0 && VRAM_MB > vram )) && continue
    open=0
    for s in $SEEDS; do
      is_complete "$RUN_DIR/$PREFIX$s.csv" && continue
      open=1
      [[ -f $CLAIMS/$e@$s ]] && continue
      [[ -f $FAILS/$e@$s@$node ]] && continue
      if [[ -n $LOAD_PREFIX && $qprefixes == *" $LOAD_PREFIX "* && ! -f $RUN_DIR/$LOAD_PREFIX$s.csv \
            && ! -f $RUN_DIR/$LOAD_PREFIX$s.csv.skip ]]; then continue; fi
      echo "$node $(date +%s)" > "$CLAIMS/$e@$s"
      cat "$SPECS/$e.env"
      printf 'KIND=%q\nSEED=%q\n' "$kind" "$s"
      return 0
    done
    if (( open == 0 )); then
      echo "$(now) finished $kind $e" >> "$QDIR/history.txt"
      do_remove "$e"
    fi
  done <<< "$snap"
  return 0
}

do_finish() {  # NAME SEED NODE STATUS START END SECONDS
  local e=$1 s=$2 node=$3 status=$4 start=$5 end=$6 secs=$7 log nf
  load_spec "$e" || die "no settings for $e"
  log=$RUN_DIR/$PREFIX$s.csv
  if [[ $status == 0 ]] && is_complete "$log"; then
    if [[ ! -f $log.skip ]] && ! grep -q "^$s," "$RUN_DIR/${PREFIX}_seconds.csv" 2>/dev/null; then
      echo "$s,$secs" >> "$RUN_DIR/${PREFIX}_seconds.csv"
    fi
    if [[ $(claim_owner "$e" "$s") == "$node" ]]; then rm -f "$CLAIMS/$e@$s"; fi
    rm -f "$log.partial"
    ledger "$e" "$s" "$node" "$start" "$end" "$secs" "$( [[ -f $log.skip ]] && echo skipped || echo ok)"
    summary
    echo "ok"
    return 0
  fi
  [[ $status == 0 ]] && status="0 but log incomplete"
  touch "$FAILS/$e@$s@$node"
  [[ $(claim_owner "$e" "$s") == "$node" ]] && rm -f "$CLAIMS/$e@$s"
  ledger "$e" "$s" "$node" "$start" "$end" "$secs" "failed (exit $status)"
  nf=$(find "$FAILS" -name "$e@$s@*" | wc -l)
  if (( nf >= MAX_FAILS )); then
    echo "$(now) FAILED $e seed $s on $nf nodes; experiment removed from the queue" >> "$QDIR/history.txt"
    do_remove "$e"
    echo "failed on $nf nodes: $e removed from the queue"
  else
    echo "$(now) failed $e seed $s on $node (exit $status); another node will retry it" >> "$QDIR/history.txt"
    echo "failed; requeued for another node"
  fi
}

do_release() {  # NAME SEED NODE REASON...: give a seed back unfinished
  local e=$1 s=$2 node=$3 start=
  shift 3
  load_spec "$e" || PREFIX=?
  if [[ $(claim_owner "$e" "$s") == "$node" ]]; then
    start=$(cut -d' ' -f2 "$CLAIMS/$e@$s")
    rm -f "$CLAIMS/$e@$s"
  fi
  rm -f "$RUN_DIR/$PREFIX$s.csv.partial"
  ledger "$e" "$s" "$node" "$start" "$(date +%s)" "" "requeued ($*)"
}

do_list() {
  local kind e n=1 d t c line now_s node rest age
  if [[ ! -s "$QFILE" ]]; then echo "queue:  empty"
  else
    echo "queue (top runs next):"
    while read -r kind e; do
      if ! load_spec "$e"; then printf '  %d. %-6s %-15s no settings\n' "$n" "$kind" "$e"; n=$((n + 1)); continue; fi
      d=0 t=0
      for s in $SEEDS; do t=$((t + 1)); is_complete "$RUN_DIR/$PREFIX$s.csv" && d=$((d + 1)); done
      c=$(find "$CLAIMS" -name "$e@*" | wc -l)
      printf '  %d. %-6s %-15s %2s/%-2s seeds done, %s running   %s\n' "$n" "$kind" "$e" "$d" "$t" "$c" "$DESC"
      n=$((n + 1))
    done < "$QFILE"
  fi
  echo "nodes:"
  now_s=$(date +%s)
  for f in "$NODES"/*; do
    [[ -f $f ]] || { echo "  none have reported yet"; break; }
    read -r t rest < "$f" || true
    age=$(( now_s - ${t:-0} ))
    if (( age > 600 )); then line="OFFLINE (last seen $(date -d "@$t" '+%b %d %H:%M'): $rest)"
    else line=$rest; fi
    printf '  %-8s %s\n' "${f##*/}" "$line"
  done
  for f in "$CLAIMS"/*@*; do
    [[ -f $f ]] || continue
    read -r node t < "$f" || true
    e=${f##*/}
    printf '  running: %s seed %s on %s since %s\n' "${e%@*}" "${e##*@}" "$node" "$(date -d "@$t" '+%b %d %H:%M')"
  done
  return 0
}

op=${1:-}
shift || true
case "$op" in
  put)       # KIND NAME < spec   (KIND: full | pilot | pin)
    okname "$2"; [[ $1 =~ ^(full|pilot|pin)$ ]] || die "bad kind '$1'"
    spec=$(cat)
    locked bash -c 'printf "%s\n" "$1" > "$2.tmp" && mv "$2.tmp" "$2"' _ "$spec" "$SPECS/$2.env"
    if [[ $1 == pin ]]; then echo "$2 settings and binary updated"
    else locked do_add "$1" "$2"; fi ;;
  has-bin)   okname "$1"; [[ -x $QDIR/bin/$1 ]] ;;
  recv-bin)  okname "$1"; cat > "$QDIR/bin/$1.tmp"; chmod +x "$QDIR/bin/$1.tmp"; mv "$QDIR/bin/$1.tmp" "$QDIR/bin/$1" ;;
  send-bin)  okname "$1"; cat "$QDIR/bin/$1" ;;
  recv)      okpath "$1"; mkdir -p "$(dirname "$RUN_DIR/$1")"; cat > "$RUN_DIR/$1.tmp"; mv "$RUN_DIR/$1.tmp" "$RUN_DIR/$1" ;;
  recv-tar)  tar -C "$RUN_DIR" -xf - ;;
  send)      okpath "$1"; [[ -f $RUN_DIR/$1 ]] || die "no $1"; cat "$RUN_DIR/$1" ;;
  fetch)     # PATTERN...: tar of matching csv logs (no saved soups)
    (cd "$RUN_DIR" && shopt -s nullglob && files=() && for p in "$@"; do files+=($p); done
     (( ${#files[@]} )) || die "nothing in $RUN_DIR matches: $*"
     tar -cf - "${files[@]}") ;;
  claim)     okname "$1"; locked do_claim "$1" "${2:-0}" ;;
  beat)      okname "$1"; okname "$3"   # NAME SEED NODE: exit 3 if the claim is gone
             [[ $(claim_owner "$1" "$2") == "$3" ]] || exit 3
             touch "$CLAIMS/$1@$2"
             echo "$(date +%s) running $1 seed $2" > "$NODES/$3" ;;
  finish)    okname "$1"; okname "$3"; locked do_finish "$@" ;;
  release)   okname "$1"; okname "$3"; locked do_release "$@" ;;
  seen)      okname "$1"; n=$1; shift; echo "$(date +%s) $*" > "$NODES/$n" ;;
  remove)    for e in "$@"; do okname "$e"; done; locked do_remove "$@" ;;
  list)      do_list ;;
  queued)    awk '{print $2}' "$QFILE" ;;
  history)   tail -n "${1:-20}" "$QDIR/history.txt" 2>/dev/null || true ;;
  runs)      RUNS_LOCAL=1 "$HERE/runs.sh" "$@" ;;
  *) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
