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
# A stanza depends on everything in the common stanzas it imports.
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

# jq rejects comments, and renovate.json uses whole-line ones. A comment after
# a value fails the parse; move it to its own line.
listed=$(sed '/^[[:space:]]*\/\//d' renovate.json | jq -r '
  [.packageRules[]?
   | select(.automerge == true
            and ((.matchManagers // []) | index("haskell-cabal"))
            and (.matchUpdateTypes // [] | index("major")))
   | .matchDepNames[]?]
  | unique | join(" ")')

# GitHub reads ::error workflow commands from stdout, so errors stay off stderr.
if [ -z "$listed" ]; then
  echo "::error file=renovate.json::no haskell-cabal rule automerges majors for named packages"
  exit 1
fi

awk -v listed="$listed" -v file="$cabal_file" '
  function indent_of(line) {
    match(line, /^[ \t]*/)
    return RLENGTH
  }

  function record_deps(text, line,    n, i, parts, name) {
    n = split(text, parts, ",")
    for (i = 1; i <= n; i++) {
      if (match(parts[i], /[A-Za-z0-9][A-Za-z0-9-]*/)) {
        name = substr(parts[i], RSTART, RLENGTH)
        deps[stanza, ++dep_count[stanza]] = name
        dep_line[stanza, dep_count[stanza]] = line
      }
    }
  }

  function record_imports(text,    n, i, parts) {
    n = split(text, parts, /[ \t,]+/)
    for (i = 1; i <= n; i++)
      if (parts[i] != "")
        imports[stanza, ++import_count[stanza]] = parts[i]
  }

  # Each owner reports a common stanza once, even when several imports reach it
  # or the imports form a cycle.
  function report_test_only(owner, current, via,    i, package, through, j, common) {
    for (i = 1; i <= dep_count[current]; i++) {
      package = deps[current, i]
      if (package in test_only) {
        through = via == "" ? "" : " through common " via
        printf "::error file=%s,line=%d::%s depends on %s%s, but renovate.json lists %s as test-only\n", \
          file, dep_line[current, i], owner, package, through, package
        failed = 1
      }
    }
    for (j = 1; j <= import_count[current]; j++) {
      common = "common " imports[current, j]
      if (!((owner, common) in seen)) {
        seen[owner, common] = 1
        report_test_only(owner, common, imports[current, j])
      }
    }
  }

  BEGIN {
    n = split(listed, names, " ")
    for (i = 1; i <= n; i++)
      test_only[names[i]] = 1
  }

  /^[ \t]*--/ || /^[ \t]*$/ { next }

  # A stanza header starts in column zero with no colon after its first word.
  /^[A-Za-z]/ {
    in_build_depends = 0
    if ($1 ~ /:/) {
      stanza = ""
      next
    }
    kind = tolower($1)
    stanza = kind ($2 == "" ? "" : " " $2)
    if (kind != "common" && kind != "test-suite")
      owners[++owner_count] = stanza
    next
  }

  stanza == "" { next }

  {
    indent = indent_of($0)
    if (in_build_depends && indent > field_indent) {
      record_deps($0, NR)
      next
    }
    in_build_depends = 0
    if (match($0, /^[ \t]*[A-Za-z-]+[ \t]*:/)) {
      field = tolower(substr($0, RSTART, RLENGTH))
      gsub(/[ \t:]/, "", field)
      rest = substr($0, RSTART + RLENGTH)
      if (field == "build-depends") {
        in_build_depends = 1
        field_indent = indent
        record_deps(rest, NR)
      } else if (field == "import") {
        record_imports(rest)
      }
    }
  }

  END {
    for (i = 1; i <= owner_count; i++)
      report_test_only(owners[i], owners[i], "")
    exit failed
  }
' "$cabal_file"
