# Running the queue on several GPUs

```
                 alife-3050 (always on): the coordinator
   ┌───────────────────────────────────────────────────────┐
   │ ~/alife/runs/            logs, saved soups (as before) │
   │ ~/alife/runs/queue/      queue.txt, specs/, claims/,   │
   │                          jobs.csv (who ran what)       │
   │ worker "3050" ── RTX 3050                              │
   └──────────────▲────────────────────────────────────────┘
                  │ ssh: claim / heartbeat / send log / finish
   Bazzite PC: worker "pc" ── RTX 3060 (pauses while a game runs)
```

- Every GPU machine runs one **worker**. It checks its GPU with
  `nvidia-smi`, claims the next free seed from the coordinator, runs it in
  `~/alife/work/run`, and sends the log (and saved soups) back. Results land in
  the coordinator's `~/alife/runs` under the usual names.
- The faster GPU finishes seeds sooner, so it takes more of them. Nothing is
  handed out round-robin.
- A seed is requeued if its node stops sending heartbeats for 15 minutes (the
  machine is off or has dropped off the network), if a game starts on the PC,
  or after `queue.sh pause`. A failed seed is retried on the other node. If it
  fails there too, the experiment leaves the queue (as before).
- Settings are frozen and the binary is copied when you queue an experiment.
  Rebuilding or switching branches later can't change queued runs.
- A seed that starts from another queued experiment's saved soup waits until
  that seed has finished.
- Optional: `VRAM_MB=...` in an experiment's `exp_config` keeps it off GPUs
  with less memory. Today's soups use well under 100 MB.

## Everyday commands (on any machine)

Use main's copy: `alias alq=~/alife/cubff-main/experiments/queue.sh`. Older
experiment branches still carry the single-machine `queue.sh`. Don't use that
one, because it starts a second runner on the PC.

| Command | What it does |
|---|---|
| `cd ~/alife/cubff-e010 && alq add e010_lean_r1` | queue an experiment (run it from the experiment's worktree) |
| `alq pilot NAME` | queue ahead of full experiments |
| `alq list` | queue, nodes, which seed runs where |
| `alq status` / `experiments/runs.sh 10` | one row per run, with a NODE column |
| `alq history` | finished / failed / requeued events |
| `alq fetch 'e010_*'` | copy logs to this machine (for score scripts and save_results.sh) |
| `alq start` / `alq stop` | start this machine's worker / stop it after the current seed |
| `alq pause` / `alq resume` | kill this machine's seed now (requeued) and stop taking work / take work again |

## One-time setup

**alife-3050** (Ubuntu 26.04):
1. `sudo apt install ubuntu-drivers-common git libbrotli1 && sudo ubuntu-drivers install --gpgpu`,
   then `sudo apt install nvidia-utils-<version>-server` (the version the
   previous step installed), then reboot. `nvidia-smi` must list the RTX 3050.
   No CUDA toolkit or g++-12 is needed: binaries built on the PC run as they
   are (CUDA runtime linked in, sm_75 code). Check with `ldd` on one binary.
2. `git clone https://github.com/hunterpiggot/cubff ~/alife/cubff`
3. `mkdir -p ~/.config/alife && cp ~/alife/cubff/experiments/cluster.conf.example ~/.config/alife/cluster.conf`
   (keep the 3050 lines).
4. Start the worker on boot: `crontab -e`, then add
   `@reboot $HOME/alife/cubff/experiments/worker.sh start`.

**Bazzite PC** (inside the `cubff` distrobox):
1. `git -C ~/alife/cubff worktree add ~/alife/cubff-main main`
2. Copy `cluster.conf.example` to `~/.config/alife/cluster.conf` and use the PC lines.
3. `ssh hunterpiggot@192.168.1.141 true` must work without a password prompt.

**Cutover** (between seeds):
1. Stop the old runner: `experiments/queue.sh stop` in the worktree it runs
   from, then wait until `queue.out` shows it exited.
2. Copy the results:
   `tar -C ~/alife/runs --exclude=./queue -cf - . | ssh hunterpiggot@192.168.1.141 'mkdir -p alife/runs && tar -C alife/runs -xf -'`
3. Move the queue: `alq import` (from the worktree whose `experiments.sh`
   defines everything queued, e.g. `~/alife/cubff-e010`).
4. Determinism check before mixing GPUs in one experiment: run one finished
   seed again on the 3050 and `cmp` the log with the 3060's.
5. `alq start` on both machines.
