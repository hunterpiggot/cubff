Scouts, Dec 11 2026 (no pre-registration, observations only).
b6_mix (50/50 mixes, full size, plain BFF, 16,384 epochs, 4 runs per pair): the same source soup won all 4 runs of every pair; order 15 > 2 > 12.
  2 vs 12: soup 12's kinds at 0 by epoch 6,000-10,000 (4/4). 12 vs 15: soup 12 at 0 by ~6,000 (4/4). 2 vs 15: soup 15 ahead at 16,384 (4/4), soup 2 at 6-23%.
  Implied selection strength: about 7e-4 per epoch (12 vs 2, 12 vs 15), about 1e-4 (2 vs 15). Final entropy 6.08-6.30.
  Full tables on the PC: ~/alife/runs/scout_dec11/.
cross_soup_census.txt (CPU, 200,000 single meetings per pair, no mutation): the first program still replaces the second in ~98% of meetings whichever soup each comes from; soup 12 programs succeed 0.3-0.4 points less often when first.
c0 (bff_both, both programs run at once): plateau copiers die (entropy 6 -> 0.3 in 2,048 epochs, 2/2). From scratch: no takeover in 4 of 4 finished seeds by 16,000 (max entropy 0.47-0.50); seed 5 unfinished at report time, holding ~0.6.
