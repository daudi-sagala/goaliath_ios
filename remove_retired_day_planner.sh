#!/bin/sh
set -eu
# Run from the project root, AFTER installing V6 files. Back up/commit local work first.
if ! grep -q 'GoaliathReadinessFallbackView' 'goaliath/App/Home/GoaliathActivityReadinessCard.swift' 2>/dev/null; then
  echo 'Install the V6 patch in this project root first.' >&2; exit 1
fi
rm -f -- \
  'goaliathTests/GoaliathDayRecommendationEngineTests.swift' \
  'goaliathTests/GoaliathDayPlanningPolicyTests.swift' \
  'goaliath/App/Home/GoaliathDayPlanningPolicy.swift' \
  'goaliath/App/Home/GoaliathDesignYourDayView.swift' \
  'goaliath/App/Home/GoaliathDayProposalView.swift' \
  'goaliath/App/Home/GoaliathDayRecommendationEngine.swift' \
  'goaliath/App/Home/GoaliathDesignYourDayCard.swift' \
  'DESIGN_YOUR_DAY_WHEEL_README.md' \
  'DESIGN_YOUR_DAY_CATALOG_DATE_README.md' \
  'DESIGN_YOUR_DAY_V4_README.md' \
  'DESIGN_YOUR_DAY_README.md' \
  'ACTIVITY_READINESS_V5_IOS_README.md'
echo 'Obsolete full-day planning files removed.'
