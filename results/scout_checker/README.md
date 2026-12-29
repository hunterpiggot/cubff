Scout, 2026-12-29 UTC (no pre-registration, no verdict). experiments/checker_test.sh
(40 runs, rule fixed in the script before the runs) plus two follow-ups that were
decided after seeing its first results:
- new badge: 15 runs, new_badge_jobs.txt (MAPS = checker_test.sh output)
- checking that evolved unplanted: `neighbour_copy_scout badges` on the start maps,
  the both_off maps and the twin_on maps -> checking_evolved.csv, one run per soup.
  The twin_on worlds also got 1% planted twins, which do not check and died out.
runs.csv: last row of every run. For badge_* runs "checker" = new badge L and
"twin" = fresh checker with the old badge K.
