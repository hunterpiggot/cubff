#!/bin/bash
# Mutation-rate ladder scout (Dec 19), PC (RTX 3060) only, 3050 offline.
# Pair: soup 12 r1 vs soup 15 r3 (both epoch 48,000), 16,384 epochs, plain
# bff_noheads, soup saved every 2,048 epochs. Rates: 0, 0.5x, 1x, 2x, 4x the
# default 1/4096. Order is repeat-major, so every finished repeat is a full
# ladder. Restartable: run_seeds.sh skips finished seeds.
# Launch: setsid nohup experiments/mutl_pc_run.sh >> ~/alife/runs_mutl/mutl_pc_run.log 2>&1 &
cd ~/alife/cubff-mutl
export RUN_DIR=$HOME/alife/runs_mutl LANG_NAME=bff_noheads BIN=$PWD/bin/main
RATES=(0 0.0001220703125 0.000244140625 0.00048828125 0.0009765625)  # k = 1..5
for r in 1 2 3; do
  for k in 1 2 3 4 5; do
    s=$((10 * k + r))
    echo "== $(date) repeat $r rate ${RATES[k-1]} (id $s)"
    EXTRA_ARGS="--mutation_prob ${RATES[k-1]}" PREFIX=mutl_mix_seed MAX_EPOCHS=16384 CHECKPOINT_AT=2048 \
      LOAD_PREFIX=mutl_start_seed LOAD_EPOCH=0 experiments/run_seeds.sh $s $s
  done
done
echo "Mutation ladder PC run done $(date)"
