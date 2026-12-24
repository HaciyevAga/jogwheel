#!/bin/bash
# Runs the tests. Pass --filter and the like as for swift test.
# One at a time, because they share the saved settings and would otherwise crash at random. Starts from clean settings,
# because a run that crashed leaves its own behind, and then every later run fails too. Those of the app aren't touched.
set -euo pipefail
cd "$(dirname "$0")/.."
defaults delete swiftpm-testing-helper >/dev/null 2>&1 || true
exec swift test --no-parallel "$@"
