#!/usr/bin/env bash
set -eu
set -o pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
compiler=${1:?usage: check.sh path/to/evergreen-compiler}
root=$(cd "$here/../.." && pwd)
out=$root/build/guards
mkdir -p "$out"
(cd "$here" && "$compiler" main.evg --root "$root" ${CHECK:+--check} -o "$out/main")
"$out/main" | cmp - "$here/expected"
echo "guards ok: warrants cannot be forged or outlive an End, budgets charge the whole chain and fork bombs die at it, lanes and answers are owned, a subtree dies with its badges and its lanes, stale descriptors refuse, hides look missing, binds grant, shown mounts refuse writes, and a read-only view cannot be rebound writable"
