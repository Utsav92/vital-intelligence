# Models

## A. Wellness pattern classifier (Core ML) — demonstration only
- Boosted trees, v1.0.0, trained with Create ML: `cd MLTraining && swift train_wellness_pattern.swift`
- Inputs: resting HR deviation, HRV deviation, sleep hours, bedtime variability, activity ratio,
  workout minutes, energy rating.
- **Training data is synthetic.** Labels come from hand-written rules plus 4% noise, so the scores below
  only measure how well the model copies those rules. They say nothing about real people.
- Split by synthetic participant: 140 train / 30 validation / 30 test (1,800 test rows).
- Accuracy 0.964 against a majority-class baseline of 0.487. Per class F1 0.94–0.98; false-positive rate
  0.004–0.037. Full numbers in `MLTraining/metrics.json`.
- Used only in demo mode. Real data always gets the rule-based result. No confidence is shown.

## B. Personal deviation detection (statistics, no training)
28-day median and median absolute deviation, robust z ≥ 2, and at least 2 of the last 3 days in the same
direction. No labelled data exists, so no precision or recall is claimed.

## C. Forecasts (fitted on the user's own history)
Candidates: yesterday, 7-day average, same weekday, ridge regression on lags. The method is chosen on a
validation window; errors are from the following 14 days. On the demo data (fixed test date):

| Target | Chosen | Test MAE | Test RMSE | Best test MAE of any method |
|---|---|---|---|---|
| Steps today | Ridge | 1549 | 1820 | Ridge 1549 |
| Exercise minutes today | 7-day average | 22.9 | 24.7 | Yesterday 19.2 |
| Next bedtime (min) | Ridge | 17.2 | 19.0 | Same weekday 14.6 |
| Next recovery estimate | 7-day average | 11.7 | 13.7 | 7-day average 11.7 |

The chosen method is not always the best on later days. Fourteen test days is a small sample.

## Scores
Wellness, recovery, strain and sleep scores are fixed weighted formulas (see `Analytics/Scores.swift`),
not trained or clinically validated.
