# E017 full-size leftovers scout (RTX 3060, Dec 21-22, 2026)

18 runs of `experiments/recycle_gpu_scout.sh`: six e010_ctl_r1 soups from epoch
48,000, 4,096 more epochs, 131,072 programs, arms recycle, split (two fuels, no
recycling) and shared (one fuel). Scout: no prediction, one run per cell.

**Correction, Dec 22:** these shares are fuel-meter readings, not new copiers.
The old copiers padded their loops with do-nothing copy commands, so the meter
charged the other fuel. See effective_writes.txt and kind_origin/. The CPU scout
one folder up used the same kind of meter, so its "pull copiers" are unproven too.

Missing kind at 47% or more at the end: recycle 6/6, split 4/6 (not soups 7 and
10), shared 0/6.

`gpu_scout_missing_kind.csv` holds every 8th log row (plus the last).
Meetings are attempts over the 64 epochs before each row; `missing_pct` is the
missing kind's share of meetings that used only one copy command. Full logs and
soups at 49,152 and 51,200 are on the PC in ~/alife/runs_e017.
