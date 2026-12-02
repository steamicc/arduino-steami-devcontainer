#!/usr/bin/env bats
# Tests de la complétion shell (bash et zsh) des commandes steami-*.
# Lancer : bats tests/completion.bats

setup() {
  SRC="$BATS_TEST_DIRNAME/../.devcontainer/source"
  TMP="$(mktemp -d)"
  export STEAMI_LIB="$TMP/STeaMi"
  mkdir -p \
    "$STEAMI_LIB/examples/BLE/BleBeacon" \
    "$STEAMI_LIB/examples/LIS2MDL/BasicReader" \
    "$STEAMI_LIB/examples/LIS2MDL/DigitalCompass" \
    "$STEAMI_LIB/examples/STEAMI_BOARD/ScreenTemperature"
}

teardown() {
  rm -rf "$TMP"
}

@test "bash : enregistre toutes les commandes steami-*" {
  run bash -c '
    source "$1/steami-completion.bash"
    for cmd in steami-exemples steami-compiler steami-copier steami-televerser steami-sauver steami-serveur steami-intellisense; do
      complete -p "$cmd" >/dev/null || exit 1
    done
  ' _ "$SRC"
  [ "$status" -eq 0 ]
}

@test "bash : steami-exemples complète les composants sans tenir compte de la casse" {
  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-exemples lis)
    COMP_CWORD=1
    _steami_exemples_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = "LIS2MDL" ]
}

@test "bash : steami-compiler complète les exemples et les options d'aide" {
  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-compiler lis2mdl/)
    COMP_CWORD=1
    _steami_compiler_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = $'LIS2MDL/BasicReader\nLIS2MDL/DigitalCompass' ]

  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-compiler --)
    COMP_CWORD=1
    _steami_compiler_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = "--help" ]
}

@test "bash : steami-copier propose --remplacer puis les exemples" {
  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-copier --r)
    COMP_CWORD=1
    _steami_copier_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = "--remplacer" ]

  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-copier --remplacer ble/)
    COMP_CWORD=2
    _steami_copier_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = "BLE/BleBeacon" ]

  # Une fois --remplacer déjà présent, il n'est plus reproposé.
  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-copier --remplacer --)
    COMP_CWORD=2
    _steami_copier_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = "--help" ]
}

@test "bash : steami-serveur propose start, stop et status" {
  run bash -c '
    source "$1/steami-completion.bash"
    COMP_WORDS=(steami-serveur st)
    COMP_CWORD=1
    _steami_serveur_complete
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [ "$output" = $'start\nstop\nstatus' ]
}

@test "zsh : _steami enregistre toutes les commandes et syntaxe valide" {
  command -v zsh >/dev/null 2>&1 || skip "zsh absent"
  run zsh -n "$SRC/_steami"
  [ "$status" -eq 0 ]
  run zsh -n "$SRC/steami-completion.zsh"
  [ "$status" -eq 0 ]

  run zsh -f -c '
    fpath=("$1" $fpath)
    autoload -Uz compinit
    compinit -u -d "$2/zcompdump"
    for cmd in steami-exemples steami-compiler steami-copier steami-televerser steami-sauver steami-serveur steami-intellisense; do
      [ "${_comps[$cmd]:-}" = _steami ] || { echo "manquant : $cmd" >&2; exit 1; }
    done
  ' _ "$SRC" "$TMP"
  [ "$status" -eq 0 ]
}

@test "zsh : _steami_composants et _steami_exemples découvrent la bibliothèque dynamiquement" {
  command -v zsh >/dev/null 2>&1 || skip "zsh absent"
  run zsh -f -c '
    source "$1/_steami"
    _wanted() { shift 3; shift; compadd "$@"; }
    compadd() {
      while [ "$#" -gt 0 ]; do
        case "$1" in
          -M) shift 2 ;;
          -a) eval "print -l -- \"\${$2[@]}\""; return 0 ;;
          *) shift ;;
        esac
      done
    }
    echo "---comps---"
    _steami_composants | LC_ALL=C sort
    echo "---exs---"
    _steami_exemples | LC_ALL=C sort
  ' _ "$SRC"
  [ "$status" -eq 0 ]
  [[ "$output" == *"---comps---"$'\n'"BLE"$'\n'"LIS2MDL"$'\n'"STEAMI_BOARD"* ]]
  [[ "$output" == *"LIS2MDL/BasicReader"* ]]
  [[ "$output" == *"STEAMI_BOARD/ScreenTemperature"* ]]
}
