#!/usr/bin/env bats

# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

setup() {
    script="$BATS_TEST_DIRNAME/check-test-only-dependencies.sh"
    renovate="$BATS_TEST_DIRNAME/../renovate.json"
    cd "$BATS_TEST_TMPDIR"
    cat > renovate.json <<'EOF'
{
  "packageRules": [
    {
      // A comment the check has to read past.
      "matchManagers": ["haskell-cabal"],
      "matchDepNames": ["QuickCheck", "tasty"],
      "matchUpdateTypes": ["major"],
      "automerge": true
    }
  ]
}
EOF
}

cabal_with() {
    printf 'cabal-version: 3.0\nname: p\n\n%s\n' "$1" > p.cabal
}

@test "accepts listed packages in the test suite alone" {
    cabal_with '
library
  build-depends:
      base
    , tasty-golden

test-suite p-test
  build-depends:
      QuickCheck
    , tasty'
    run "$script"
    [ "$status" -eq 0 ]
}

@test "rejects a listed package in the library" {
    cabal_with '
library
  build-depends:
      base
    , QuickCheck >= 2.14 && < 2.19'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"line=8::library depends on QuickCheck, but"* ]]
}

@test "rejects a listed package on the build-depends line itself" {
    cabal_with '
library
  build-depends: tasty, base'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"library depends on tasty,"* ]]
}

@test "rejects a listed package in a named executable" {
    cabal_with '
executable p-exe
  build-depends:
      base
    , tasty'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"executable p-exe depends on tasty,"* ]]
}

@test "rejects a listed package in a benchmark" {
    cabal_with '
benchmark p-bench
  build-depends:
      tasty'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"benchmark p-bench depends on tasty,"* ]]
}

@test "rejects a listed package under a conditional" {
    cabal_with '
library
  build-depends:
      base
  if flag(extra)
    build-depends:
        QuickCheck'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"library depends on QuickCheck,"* ]]
}

@test "rejects a listed package a library imports from a common stanza" {
    cabal_with '
common outer
  import: inner

common inner
  build-depends:
      QuickCheck

library
  import:              warnings, outer'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"library depends on QuickCheck through common inner,"* ]]
}

@test "accepts a common stanza imported by the test suite alone" {
    cabal_with '
common testing
  build-depends:
      QuickCheck

library
  build-depends:
      base

test-suite p-test
  import: testing'
    run "$script"
    [ "$status" -eq 0 ]
}

@test "names every listed package outside the test suite" {
    cabal_with '
library
  build-depends:
      QuickCheck

library internal
  build-depends:
      tasty'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"library depends on QuickCheck,"* ]]
    [[ "$output" == *"library internal depends on tasty,"* ]]
}

@test "reads the list from the repository's renovate.json" {
    cp "$renovate" renovate.json
    cabal_with '
library
  build-depends:
      temporary'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"library depends on temporary,"* ]]
}

@test "rejects a renovate.json with no test-only rule" {
    printf '{"packageRules": []}\n' > renovate.json
    cabal_with '
library
  build-depends:
      base'
    run "$script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"no haskell-cabal rule"* ]]
}

@test "rejects a directory holding no cabal file" {
    run "$script"
    [ "$status" -eq 2 ]
    [[ "$output" == *"found 0"* ]]
}
