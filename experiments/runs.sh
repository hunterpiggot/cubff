#!/usr/bin/env bash
# One row per run (every seed of every arm, controls included):
#   experiment, arm (queue name), group, seed, state.
#
# Usage:   experiments/runs.sh [NUMBERS | NAME]
# Example: experiments/runs.sh          every run
#          experiments/runs.sh 9        only E009
#          experiments/runs.sh 8,9,10   E008, E009 and E010 (7 also shows E007c)
#          experiments/runs.sh e009_off only arms whose name contains "e009_off"
#
# Works from any checkout or worktree. Experiment definitions are read from
# experiments/experiments.sh in every worktree of this repo (uncommitted edits
# included) and on every branch, so E007, E008, E009... all resolve wherever
# you run it. Which runs are listed:
#   - queued experiments: every planned seed (done, in progress, to do)
#   - anything else: only seeds that have a log in RUN_DIR
# STARTED is Hunter's local time, America/Denver, in 12-hour form ("3:25pm",
# with the date if not today), whatever the host clock's zone; TOOK is the
# run time of a finished seed (from PREFIX_seconds.csv, else file times).
# ENTROPY is higher_entropy in the last log row; TAKEOVER is the first epoch
# it went above 1.0 (or "no"); METRIC is the experiment's verdict measure,
# averaged over the last 8 log rows: common_families (E010 on; 0 when mean
# higher_entropy over those rows is below 1.0, as in the E010 verdict),
# eff_families (E009), run_families (E008),
# body_families (E007), push/pull minority share (E006). Running seeds show
# their current values.
# "#" numbers the runs 1, 2, 3... within each experiment's group (control,
# treatment, ...), in the order listed.
# NODE is the machine that ran (or is running) the seed, from the
# coordinator's queue/jobs.csv and claims ("-" for runs from before the
# multi-GPU queue). On a machine whose cluster.conf names a remote
# coordinator, the table is built there over ssh (RUNS_LOCAL=1 forces the
# local files instead).
# States: done | skipped (no takeover at the load epoch) | running NN% |
#         stopped at NN% (partial log, not the seed running now) | to do
set -euo pipefail
FILTER="$*"
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=cluster_lib.sh
source "$HERE/cluster_lib.sh"
if [[ $COORD != local && -z ${RUNS_LOCAL:-} ]]; then
  if out=$(cx runs "$@"); then printf '%s\n' "$out"; exit 0; fi
  echo "(coordinator $COORD unreachable; showing this machine's files)" >&2
fi
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
QDIR=${QUEUE_DIR:-$RUN_DIR/queue}
REPO=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 1. Collect every copy of experiments.sh: worktrees first, then branches.
#    Frozen settings of queued experiments (queue/specs) beat all of them.
for f in "$QDIR"/specs/*.env; do
  [[ -f $f ]] || continue
  ( NAME= PREFIX= MAX_EPOCHS= LOAD_EPOCH= SEEDS= DESC=
    # shellcheck disable=SC1090
    source "$f" && echo "$NAME|$PREFIX|$MAX_EPOCHS|${LOAD_EPOCH:-0}|$SEEDS|$DESC" ) || true
done > "$TMP/specdefs"
n=0
while read -r key path; do
  [[ $key == worktree && -f "$path/experiments/experiments.sh" ]] || continue
  n=$((n + 1)); cp "$path/experiments/experiments.sh" "$TMP/def$(printf %03d $n).sh"
done < <(git -C "$REPO" worktree list --porcelain 2>/dev/null || true)
while read -r ref; do
  n=$((n + 1))
  git -C "$REPO" show "$ref:experiments/experiments.sh" > "$TMP/def$(printf %03d $n).sh" 2>/dev/null \
    || rm -f "$TMP/def$(printf %03d $n).sh"
done < <(git -C "$REPO" for-each-ref --format='%(refname)' refs/heads refs/remotes 2>/dev/null || true)

# Names queued now (they define which runs are still "to do").
QUEUED=$(awk '{print $2}' "$QDIR/queue.txt" 2>/dev/null || true)

# 2. Dump each definition as: name|prefix|max|load_epoch|seeds|desc.
#    The first file that defines a name wins (worktrees beat branches).
for f in "$TMP"/def*.sh; do
  [[ -f $f ]] || continue
  ( unset FIRST LAST
    # shellcheck disable=SC1090
    source "$f" 2>/dev/null || exit 0
    declare -F exp_config > /dev/null || exit 0
    # Candidate names: EXP_NAMES, the case labels (some names are not in
    # EXP_NAMES), and whatever is queued.
    labels=$(sed -nE 's/^[[:space:]]+([a-z0-9_|]+(\[[0-9]-[0-9]\])?[a-z0-9_|]*)\)[[:space:]]*$/\1/p' "$f" | tr '|' '\n')
    for l in ${EXP_NAMES:-} $labels $QUEUED; do
      if [[ $l =~ ^(.*)\[([0-9])-([0-9])\]$ ]]; then
        for i in $(seq "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"); do echo "${BASH_REMATCH[1]}$i"; done
      else echo "$l"; fi
    done | sort -u | while read -r name; do
      [[ $name == '*' || -z $name ]] && continue
      exp_config "$name" > /dev/null 2>&1 || continue
      [[ -n ${PREFIX:-} ]] || continue
      if [[ -n ${SEEDS:-} ]]; then s=$SEEDS; else s=$(seq -s ' ' "$SEED_FIRST" "$SEED_LAST"); fi
      echo "$name|$PREFIX|$MAX_EPOCHS|${LOAD_EPOCH:-0}|$s|$DESC"
    done )
done | cat "$TMP/specdefs" - | awk -F'|' '!seen[$1]++' > "$TMP/defs"

# 3. One row per run.
CUR=$(cat "$QDIR/current.txt" 2>/dev/null || true)   # "full e009_cal_r1, seed 7 (started ...)"
cur_exp=$(sed -nE 's/^[a-z]+ ([^,]+), seed ([0-9]+).*/\1/p' <<< "$CUR")
cur_seed=$(sed -nE 's/^[a-z]+ ([^,]+), seed ([0-9]+).*/\2/p' <<< "$CUR")
cur_prefix=$(awk -F'|' -v n="$cur_exp" '$1 == n {print $2}' "$TMP/defs")

# Multi-GPU queue: seeds claimed by a node right now, and the node that
# finished each seed.
declare -A claim_node=() claim_start=() ran_on=()
for f in "$QDIR"/claims/*@*; do
  [[ -f $f ]] || continue
  c=${f##*/}; read -r cn cs < "$f" || true
  cp=$(awk -F'|' -v n="${c%@*}" '$1 == n {print $2; exit}' "$TMP/defs")
  [[ -n $cp ]] || continue
  claim_node[$cp@${c##*@}]=$cn; claim_start[$cp@${c##*@}]=$cs
done
if [[ -f $QDIR/jobs.csv ]]; then
  while IFS=, read -r jp js jn; do ran_on[$jp@$js]=$jn
  done < <(awk -F, 'NR > 1 && ($8 == "ok" || $8 == "skipped") { print $2 "," $3 "," $4 }' "$QDIR/jobs.csv")
fi

pct() { awk -v e="$1" -v b="$2" -v m="$3" 'BEGIN { p = (m > b) ? (e - b) * 100 / (m - b) : 0;
  if (p < 0) p = 0; if (p > 100) p = 100; printf "%d%%", p }'; }
last_epoch() { local e; e=$(tail -n 1 "$1" 2>/dev/null | cut -d, -f1); [[ $e =~ ^[0-9]+$ ]] && echo "$e" || echo 0; }

SHOW_TZ=${SHOW_TZ:-America/Denver}   # STARTED is shown in this zone
TODAY=$(TZ=$SHOW_TZ date +%F)
fmt_start() {  # epoch seconds -> "3:25pm" (date first if not today)
  [[ -n $1 && $1 -gt 0 ]] || { echo "-"; return; }
  if [[ $(TZ=$SHOW_TZ date -d "@$1" +%F) == "$TODAY" ]]; then TZ=$SHOW_TZ date -d "@$1" '+%-I:%M%P'
  else TZ=$SHOW_TZ date -d "@$1" '+%b %d %-I:%M%P'; fi
}
fmt_took() { [[ -n $1 ]] || { echo "-"; return; }; printf '%dm %02ds' $(( $1 / 60 )) $(( $1 % 60 )); }
birth() { local b; b=$(stat -c %W "$1" 2>/dev/null || echo 0); [[ $b =~ ^[0-9]+$ ]] && echo "$b" || echo 0; }
cur_start=$(sed -nE 's/.*\(started ([0-9-]+ [0-9:]+)\).*/\1/p' <<< "$CUR")
cur_start=$( [[ -n $cur_start ]] && date -d "$cur_start" +%s 2>/dev/null || true)

metrics() {  # log file -> ENTROPY<tab>TAKEOVER<tab>METRIC
  awk -F, '
    NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i
              if ("common_families" in col) { m = col["common_families"]; name = "common_families"; guard = 1 }
              else if ("eff_families" in col) { m = col["eff_families"]; name = "eff_families" }
              else if ("run_families" in col) { m = col["run_families"]; name = "run_families" }
              else if ("body_families" in col) { m = col["body_families"]; name = "body_families" }
              else if ("push_copies" in col) { pu = col["push_copies"]; pl = col["pull_copies"]; name = "minority_share" }
              next }
    $1 !~ /^[0-9]+$/ { next }
    { h = $4; if (!t && $4 + 0 > 1.0) t = $1; n++
      e[n % 8] = $4
      if (m) v[n % 8] = $m
      else if (pu) { a = $pu + 0; b = $pl + 0; v[n % 8] = (a + b > 0) ? (a < b ? a : b) / (a + b) : 0 } }
    END {
      if (!n) { printf "-\t-\t-"; exit }
      k = n < 8 ? n : 8; s = 0; se = 0
      for (i = 0; i < 8; i++) { if (i in v) s += v[i]; if (i in e) se += e[i] }
      if (guard && se / k < 1.0) s = 0
      printf "%.3f\t%s\t%s", h, (t ? t : "no"), (name ? sprintf("%s %.3g", name, s / k) : "-")
    }' "$1"
}

group_of() {  # name, desc -> control / treatment / pilot / ...
  local d=${2,,}
  case "$d" in
    *benchmark*) echo benchmark ;; *calibration*) echo calibration ;;
    *exploratory*) echo exploratory ;; *pilot*) echo pilot ;;
    *"phase 1"*) echo "phase 1 (soup)" ;; *control*) echo control ;;
    *) echo treatment ;;
  esac
}

declare -A done_prefix=()
{
  printf 'EXPERIMENT\tARM\tGROUP\tSEED\tSTATE\tNODE\tSTARTED\tTOOK\tENTROPY\tTAKEOVER\tMETRIC\n'
  # Queued names first so their full seed plan wins over aliases with the same
  # log prefix (e.g. e007c_off vs e007c_off_pilot).
  { for q in $QUEUED; do grep -m1 "^$q|" "$TMP/defs" || true; done; cat "$TMP/defs"; } |
  while IFS='|' read -r name prefix max load seeds desc; do
    [[ -n ${done_prefix[$prefix]:-} ]] && continue
    queued=; grep -qx "$name" <<< "$QUEUED" && queued=1
    # Seeds with any log, plus (if queued) every planned seed.
    logged=$(cd "$RUN_DIR" 2>/dev/null && ls -1 "$prefix"[0-9]* 2>/dev/null \
      | sed -nE "s/^${prefix}([0-9]+)\.csv(\.partial|\.skip)?$/\1/p" | sort -un | tr '\n' ' ' || true)
    if [[ -n $queued ]]; then list="$seeds $logged"; else list=$logged; fi
    [[ -n ${list// /} ]] || continue
    done_prefix[$prefix]=1
    exp=$(sed -nE 's/^(e[0-9]+[a-z]?).*/\1/p' <<< "$name"); exp=${exp^}
    [[ $exp =~ ^E[0-9]+[a-z]$ ]] || exp=${exp^^}
    grp=$(group_of "$name" "$desc")
    secfile=$RUN_DIR/${prefix}_seconds.csv
    for s in $(tr ' ' '\n' <<< "$list" | grep -E '^[0-9]+$' | sort -un); do
      f=$RUN_DIR/${prefix}${s}.csv
      t0= took= node=${ran_on[$prefix@$s]:--}
      if [[ -f $f.skip ]]; then st="skipped"
      elif [[ -f $f ]]; then
        e=$(last_epoch "$f")
        if (( e >= max )); then st="done"; else st="ended early at $(pct "$e" "$load" "$max")"; fi
        end=$(stat -c %Y "$f")
        took=$(awk -F, -v s="$s" '$1 == s { v = $2 } END { print v }' "$secfile" 2>/dev/null || true)
        if [[ $took =~ ^[0-9]+$ ]]; then t0=$(( end - took ))
        else t0=$(birth "$f"); took=
          if (( t0 > 0 && end > t0 )); then took=$(( end - t0 )); else t0=; fi; fi
      elif [[ -n ${claim_node[$prefix@$s]:-} ]]; then
        e=0; [[ -f $f.partial ]] && e=$(last_epoch "$f.partial")
        st="running $(pct "$e" "$load" "$max")"; node=${claim_node[$prefix@$s]}; t0=${claim_start[$prefix@$s]}
      elif [[ -f $f.partial ]]; then
        e=$(last_epoch "$f.partial")
        if [[ $prefix == "$cur_prefix" && $s == "$cur_seed" ]]; then st="running $(pct "$e" "$load" "$max")"; t0=$cur_start
        else st="stopped at $(pct "$e" "$load" "$max")"; fi
        [[ -n $t0 ]] || t0=$(birth "$f.partial")
      else st="to do"; fi
      if [[ $st == "to do" || $st == skipped ]]; then start_s="-"; res=$'-\t-\t-'
      else start_s=$(fmt_start "$t0")
        if [[ -f $f ]]; then res=$(metrics "$f"); elif [[ -f $f.partial ]]; then res=$(metrics "$f.partial"); else res=$'-\t-\t-'; fi; fi
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$exp" "$name" "$grp" "$s" "$st" "$node" "$start_s" "$(fmt_took "$took")" "$res"
    done
  done | sort -t$'\t' -k1,1V -k2,2V -k4,4n
} | { if [[ $FILTER =~ ^[0-9,\ ]+$ ]]; then   # experiment numbers: 8,9,10
        awk -F'\t' -v l="$FILTER" 'BEGIN { n = split(l, a, /[, ]+/); for (i = 1; i <= n; i++) if (a[i] != "") want[a[i] + 0] = 1 }
          NR == 1 { print; next } { x = $1; gsub(/[^0-9]/, "", x); if ((x + 0) in want) print }'
      elif [[ -n $FILTER ]]; then awk -F'\t' -v f="$FILTER" 'NR == 1 || index($2, f)'
      else cat; fi; } \
  | awk -F'\t' -v OFS='\t' 'NR == 1 { print "#", $0; next }   # run number within experiment + group
      { k = $1 FS $3; print ++n[k], $0 }' \
  | awk -F'\t' '{ r[NR] = $0; for (i = 1; i <= NF; i++) if (length($i) > w[i]) w[i] = length($i) }
      END { for (n = 1; n <= NR; n++) { k = split(r[n], c, "\t"); line = "";
              for (i = 1; i <= k; i++) line = line (i < k ? sprintf("%-" w[i] + 2 "s", c[i]) : c[i]);
              print line } }'
