# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

# Report each stanza of a cabal file that depends on a listed package, directly
# or through a common stanza. Test suites are exempt. Exit 1 if anything was
# reported.
#
# Usage: awk -v listed="<package> ..." -f check-test-only-dependencies.awk <cabal-file>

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

# Visit each common stanza once per importing stanza, even when several imports
# lead to it or the imports form a cycle.
function report_test_only(owner, current, via,    i, package, through, j, common) {
  for (i = 1; i <= dep_count[current]; i++) {
    package = deps[current, i]
    if (package in test_only) {
      through = via == "" ? "" : " through common " via
      printf "::error file=%s,line=%d::%s depends on %s%s, but renovate.json lists %s as test-only\n", \
        FILENAME, dep_line[current, i], owner, package, through, package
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
