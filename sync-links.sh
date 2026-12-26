#!/usr/bin/env bash
set -eu
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
evergreen=${EVERGREEN_ROOT:?set EVERGREEN_ROOT to an evergreen checkout}
for child in "$evergreen"/std/*; do
	name=$(basename "$child")
	[ "$name" = kernel ] && continue
	ln -sfn "$child" "$here/std/$name"
done
for child in "$evergreen"/platforms/*; do
	name=$(basename "$child")
	[ "$name" = x86_64-pc ] && continue
	ln -sfn "$child" "$here/platforms/$name"
done
for top in machines core tests; do
	[ -e "$evergreen/$top" ] && ln -sfn "$evergreen/$top" "$here/$top"
done
echo linked
