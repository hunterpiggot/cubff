Recycling-fuel scout, 2026-12-22 (CPU, cloud, exploratory; no verdict).
Code: experiments/recycle_scout.cc (standalone, own copy of the BFF interpreter, NOT checked against bin/main).
Usage: recycle_scout A.dat B.dat MODE SEED EPOCHS MUTATION SHARE_OF_A N
MODE 0 free copying, 1 one shared fuel, 2 two separate fuels, 3 two fuels, using one makes the other.
Fuel is charged on use (E006 charged any pair whose bytes contained the command). Total tickets = half the pairs.
Start soups: results/E012/sample_seedN.dat (2,048 programs each, epoch 16,000), on branch claude/project-thread-bs66d7.
Soups 2 and 7 copy with pull; 10, 11, 12, 15 with push. N = 2,048, mutation 0.000244.
push/pull/both = share of meetings that TRY to copy that way (averaged since the last line), fuel or not.
out_MODE_SEED: soups 15 and 2 mixed 50/50, 10,000 epochs. out_3_2 and out_3_3 were cut off by a time limit after epoch 8,000.
rare_MODE_SEED_SHARE: share of soup 15 at the start (0.05 or 1.0), rest soup 2.
solo_SOUP_MODE_SEED: one soup alone, 2,500 epochs.
