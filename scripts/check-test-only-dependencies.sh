#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

#
# Fail when a package Renovate automerges majors for as test-only appears in
# any cabal stanza other than a test suite.
#
# Renovate's haskell-cabal manager does not record which stanza a dependency
# comes from, so the automerge rule lists the packages by name. Without this
# check, a library or executable could start depending on one and its majors
# would keep automerging.
#
# A stanza's dependencies include those of every common stanza it imports.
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

# renovate.json carries whole-line // comments, which jq rejects. A comment
# trailing a value still fails the parse, so the check cannot pass on a list
# it did not read.
listed=$(sed '/^[[:space:]]*\/\//d' renovate.json | jq -r '
  [.packageRules[]?
   | select(.automerge == true
            and ((.matchManagers // []) | index("haskell-cabal"))
            and (.matchUpdateTypes // [] | index("major")))
   | .matchDepNames[]?]
  | unique | join(" ")')

# GitHub reads ::error workflow commands from stdout, so these stay off stderr.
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

  # Visits each common stanza at most once per importing stanza, so an import
  # cycle terminates.
  function check(owner, current, via,    i, name, j, label) {
    for (i = 1; i <= dep_count[current]; i++) {
      name = deps[current, i]
      if (name in test_only) {
        label = owner (via == "" ? "" : " (through common " via ")")
        printf "::error file=%s,line=%d::%s is in %s build-depends, but renovate.json automerges its majors as test-only\n", \
          file, dep_line[current, i], name, label
        failed = 1
      }
    }
    for (j = 1; j <= import_count[current]; j++) {
      name = "common " imports[current, j]
      if (!((owner, name) in seen)) {
        seen[owner, name] = 1
        check(owner, name, imports[current, j])
      }
    }
  }

  BEGIN {
    n = split(listed, names, " ")
    for (i = 1; i <= n; i++)
      test_only[names[i]] = 1
    stanza = ""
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
    if (kind != "common")
      owners[++owner_count] = stanza
    is_test[stanza] = (kind == "test-suite")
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
      if (!is_test[owners[i]])
        check(owners[i], owners[i], "")
    exit failed
  }
' "$cabal_file"
