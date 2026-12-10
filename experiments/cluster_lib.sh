# Shared settings for the multi-GPU queue. Sourced by queue.sh, worker.sh
# and runs.sh; not run directly.
#
# Each machine has ~/.config/alife/cluster.conf (see cluster.conf.example):
#   NODE=3050                          this machine's name in the queue
#   COORD=local                        the coordinator: "local" on alife-3050,
#                                      hunterpiggot@192.168.1.141 elsewhere
#   COORD_REPO=alife/cubff             repo on the coordinator (from its home)
#   GAME_PATTERN='SteamLaunch AppId='  optional: a running process matching
#                                      this pauses the worker (kills and
#                                      requeues its seed)
# Without the file, everything is local (one machine, as before).

CLUSTER_CONF=${ALIFE_CLUSTER_CONF:-$HOME/.config/alife/cluster.conf}
# shellcheck disable=SC1090
[[ -f $CLUSTER_CONF ]] && source "$CLUSTER_CONF"
NODE=${NODE:-$(hostname -s)}
COORD=${COORD:-local}
COORD_REPO=${COORD_REPO:-alife/cubff}
SSH_BIN=${SSH_BIN:-ssh}
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=4)

# cx OP ARGS...: run experiments/coord.sh on the coordinator. Stdin and
# stdout pass through, so files travel as "cx recv PATH < file".
cx() {
  local cmd
  cmd="cd $COORD_REPO && experiments/coord.sh $(printf '%q ' "$@")"
  if [[ $COORD == local ]]; then
    (cd "$HOME" && bash -c "$cmd")
  else
    "$SSH_BIN" "${SSH_OPTS[@]}" "$COORD" "$cmd"
  fi
}
