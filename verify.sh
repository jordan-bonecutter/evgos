#!/usr/bin/env bash
set -eu
set -o pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
evergreen=${EVERGREEN_ROOT:?set EVERGREEN_ROOT to an evergreen checkout with build/stage2}
compiler=$evergreen/build/stage2
ulimit -v 8388608
export EVG_ROOT="$here:$evergreen"
for check in "$here"/examples/*/check.sh; do
	"$check" "$compiler"
done
echo VERIFIED
