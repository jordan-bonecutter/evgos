#!/usr/bin/env bash
set -eu
set -o pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
evergreen=${EVERGREEN_ROOT:?set EVERGREEN_ROOT to an evergreen checkout with build/stage2 at the pinned commit}
compiler=$evergreen/build/stage2
export EVG_ROOT="$evergreen"
ulimit -v 8388608
for check in "$here"/examples/*/check.sh; do
	"$check" "$compiler"
done
echo VERIFIED
