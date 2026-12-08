#!/usr/bin/env bash
# Save an experiment's run logs into git, on that experiment's own branch,
# so no result lives only on one machine's disk.
#
#   experiments/save_results.sh EXP_ID BRANCH PATTERN...
#
#   EXP_ID   folder name under results/, e.g. E006
#   BRANCH   the experiment's branch, e.g. e006-two-fuels
#   PATTERN  file globs inside RUN_DIR (quote them), e.g. 'e006_*.csv'
#
# Examples (run on the machine that holds the logs):
#   experiments/save_results.sh E001 e001-seed-runner 'bffnoheads_seed*.csv' 'bffnoheads*_summary.csv' 'bff_seed*.csv'
#   experiments/save_results.sh E006 e006-two-fuels 'e006_*.csv'
#   experiments/save_results.sh E007 e007-lock-key 'e007*.csv'
#
# Works in a temporary git worktree, so the current checkout (and any running
# queue) is untouched. Copies only .csv files under 5 MB (saved soups and
# checkpoints stay out of git), writes results/EXP_ID/MANIFEST.txt (host,
# sha256 of each file; the commit records the date), commits and pushes to BRANCH. Safe to rerun:
# files are overwritten with the latest copy and nothing is committed if
# nothing changed.
set -euo pipefail
[[ $# -ge 3 ]] || { sed -n '2,24p' "$0"; exit 1; }
EXP=$1 BRANCH=$2; shift 2
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
MAX_BYTES=$((5 * 1024 * 1024))
REPO=${REPO:-$(cd "$(dirname "$0")/.." && pwd)}

shopt -s nullglob
files=()
for pat in "$@"; do
  for f in "$RUN_DIR"/$pat; do
    [[ -f "$f" && "$f" == *.csv ]] || continue
    if (( $(stat -c %s "$f") > MAX_BYTES )); then
      echo "skip (over 5 MB): $f" >&2; continue
    fi
    files+=("$f")
  done
done
(( ${#files[@]} )) || { echo "no csv files in $RUN_DIR match: $*" >&2; exit 1; }

git -C "$REPO" fetch -q origin "$BRANCH"
WT=$(mktemp -d "${TMPDIR:-/tmp}/results-$EXP.XXXXXX")
cleanup() { git -C "$REPO" worktree remove --force "$WT" 2>/dev/null || rm -rf "$WT"; }
trap cleanup EXIT
git -C "$REPO" worktree add -q --detach "$WT" FETCH_HEAD

DEST="$WT/results/$EXP"
mkdir -p "$DEST"
cp -p "${files[@]}" "$DEST/"
{
  echo "Experiment: $EXP"
  echo "Copied from: $(hostname):$RUN_DIR"
  echo "Patterns: $*"
  echo
  (cd "$DEST" && sha256sum -- *.csv)
} > "$DEST/MANIFEST.txt"

git -C "$WT" add "results/$EXP"
if git -C "$WT" diff --cached --quiet; then
  echo "results/$EXP on $BRANCH is already up to date (${#files[@]} files)"
  exit 0
fi
git -C "$WT" commit -q -m "$EXP: save run logs (${#files[@]} csv files from $(hostname))"
git -C "$WT" push -q origin "HEAD:$BRANCH"
echo "Saved ${#files[@]} files to results/$EXP on $BRANCH and pushed."
