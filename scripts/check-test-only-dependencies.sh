#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

#
# Fail when a cabal stanza other than a test suite depends on a package that
# renovate.json lists as test-only.
#
# Renovate automerges majors for the listed packages. Its haskell-cabal manager
# does not record which stanza a dependency comes from, so renovate.json names
# the packages instead of matching the test suite. A listed package added to a
# library or executable would keep automerging.
#
# Usage: check-test-only-dependencies.sh
#
# Run from the directory holding renovate.json and the one .cabal file.

set -euo pipefail

if [ "$#" -ne 0 ]; then
  echo "usage: ${0##*/}" >&2
  exit 2
fi

shopt -s nullglob
cabal_files=(*.cabal)
shopt -u nullglob

if [ "${#cabal_files[@]}" -ne 1 ]; then
  echo "expected one .cabal file in $PWD, found ${#cabal_files[@]}" >&2
  exit 2
fi

cabal_file="${cabal_files[0]}"
here=$(dirname "${BASH_SOURCE[0]}")

# jq rejects comments, and renovate.json uses whole-line ones. A comment after
# a value fails the parse; move it to its own line.
listed=$(sed '/^[[:space:]]*\/\//d' renovate.json |
  jq -r -f "$here/check-test-only-dependencies.jq")

# GitHub reads ::error workflow commands from stdout, so errors stay off stderr.
if [ -z "$listed" ]; then
  echo "::error file=renovate.json::no haskell-cabal rule automerges majors for named packages"
  exit 1
fi

awk -v listed="$listed" -f "$here/check-test-only-dependencies.awk" "$cabal_file"
