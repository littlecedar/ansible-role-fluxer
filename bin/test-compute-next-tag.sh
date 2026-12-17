#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Joshua Ross
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Exercises bin/compute-next-tag.sh against throwaway git repositories.
#
# Usage: bin/test-compute-next-tag.sh
#
# Every scenario creates a repository in a temporary directory, gives it role
# files and a release history, and then replays a series of merges through the
# real script, tagging as it goes just like the autotag workflow does. This
# repository is never touched and no network access is needed.

set -euo pipefail

script_under_test="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/compute-next-tag.sh"

failures=0
workdir=''

cleanup() {
	cd /
	if [ -n "$workdir" ]; then
		rm -rf "$workdir"
		workdir=''
	fi
}

trap cleanup EXIT

# The defaults file that every scenario starts from.
#
# It is deliberately hostile to a sloppier reading of the version than the one
# the script does. Two decoys sit above `fluxer_version`, both of which a
# `_version:` substring match (or an unanchored regex) would find first, and
# both of which are Jinja expressions rather than literals. A commented-out
# example sits above them for good measure.
write_defaults() {
	local version="$1"

	cat > defaults/main.yml <<-EOF
		# An example of pinning, which is not in effect:
		# fluxer_version: 9.9.9

		fluxer_identifier: fluxer

		fluxer_container_image_tag: "{{ fluxer_version }}"
		fluxer_container_image: "{{ fluxer_container_image_registry_prefix }}fluxerapp/fluxer:{{ fluxer_container_image_tag }}"

		fluxer_version: ${version}

		fluxer_container_http_port: 8080
	EOF
}

# Starts a scenario with a repository that is where this one actually is:
# a date-based version and a release history that has already gone past a
# single digit.
scenario() {
	echo "$1"

	cleanup
	workdir="$(mktemp -d)"

	mkdir -p "$workdir/bin" "$workdir/defaults" "$workdir/tasks" "$workdir/templates"
	cp "$script_under_test" "$workdir/bin/"
	cd "$workdir"

	git init -q -b main .
	git config user.email 'test@example.com'
	git config user.name 'Test'
	git config commit.gpgsign false

	write_defaults 2026.1217.10828
	printf 'placeholder\n' > tasks/main.yml
	printf 'placeholder\n' > templates/env.j2
	printf 'placeholder\n' > README.md

	git add -A
	git commit -qm 'Initial commit'

	local release_number
	for release_number in $(seq 0 14); do
		git tag "v2026.1217.10828-$release_number"
	done
}

# Applies a change, commits it, and tags whatever the script says it should be.
# Prints the tag, or nothing when the script decided against a release.
merge() {
	local change="$1" tag

	eval "$change"
	git add -A
	git commit -qm 'Merge'

	tag="$(bin/compute-next-tag.sh 2>/dev/null)"

	if [ -n "$tag" ]; then
		git tag "$tag"
	fi

	printf '%s' "$tag"
}

expect() {
	local description="$1" expected="$2" actual="$3"

	if [ "$actual" = "$expected" ]; then
		printf '  ok   | %s -> %s\n' "$description" "${actual:-no release}"
	else
		printf '  FAIL | %s -> expected %s, got %s\n' "$description" "${expected:-no release}" "${actual:-no release}"
		failures=$((failures + 1))
	fi
}

pin_version="write_defaults 2027.0101.000000"
edit_task="printf 'a task\n' >> tasks/main.yml"
edit_template="printf 'a line\n' >> templates/env.j2"
edit_readme="printf 'documentation\n' >> README.md"
edit_script="printf '# a comment\n' >> bin/compute-next-tag.sh"

scenario 'Role changes with the same upstream version'
expect 'task edit' v2026.1217.10828-15 "$(merge "$edit_task")"
expect 'template'  v2026.1217.10828-16 "$(merge "$edit_template")"

scenario 'Decoy version variables and a commented-out example'
expect 'task edit' v2026.1217.10828-15 "$(merge "$edit_task")"

scenario 'Commits that do not affect the role'
expect 'README'   ''                "$(merge "$edit_readme")"
expect 'a script' ''                "$(merge "$edit_script")"
expect 'a task'   v2026.1217.10828-15 "$(merge "$edit_task")"

scenario 'Pinning a new upstream version'
expect 'pin 2027.0101.000000' v2027.0101.000000-0 "$(merge "$pin_version")"
expect 'task edit'            v2027.0101.000000-1 "$(merge "$edit_task")"

scenario 'A version pin merged after other role changes'
expect 'task edit'            v2026.1217.10828-15 "$(merge "$edit_task")"
expect 'pin 2027.0101.000000' v2027.0101.000000-0  "$(merge "$pin_version")"

scenario 'Release numbers past 9'
expect 'a task' v2026.1217.10828-15 "$(merge "$edit_task")"

if [ "$failures" -gt 0 ]; then
	echo >&2 "$failures scenario(s) behaved unexpectedly"
	exit 1
fi

echo 'All scenarios behaved as expected'
