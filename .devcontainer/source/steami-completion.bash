# Complétion bash des commandes steami-* (sourcé par /etc/bash.bashrc).

_steami_filtrer_icase() {
  local cur="$1"
  shift
  local cur_min="${cur,,}" item
  COMPREPLY=()
  for item in "$@"; do
    case "${item,,}" in
      "$cur_min"*) COMPREPLY+=("$item") ;;
    esac
  done
}

_steami_composants_bash() {
  local lib="${STEAMI_LIB:-/opt/steami/libs/STeaMi}" d
  for d in "$lib"/examples/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    printf '%s\n' "${d##*/}"
  done | LC_ALL=C sort
}

_steami_exemples_bash() {
  local lib="${STEAMI_LIB:-/opt/steami/libs/STeaMi}" d ex rest comp
  for d in "$lib"/examples/*/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    ex="${d##*/}"
    rest="${d%/*}"
    comp="${rest##*/}"
    printf '%s/%s\n' "$comp" "$ex"
  done | LC_ALL=C sort
}

_steami_exemples_complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  [ "$COMP_CWORD" -eq 1 ] || return 0
  if [[ "$cur" == -* ]]; then
    _steami_filtrer_icase "$cur" -h --help
    return 0
  fi
  local -a comps
  mapfile -t comps < <(_steami_composants_bash)
  _steami_filtrer_icase "$cur" "${comps[@]}"
}

_steami_compiler_complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  [ "$COMP_CWORD" -eq 1 ] || return 0
  if [[ "$cur" == -* ]]; then
    _steami_filtrer_icase "$cur" -h --help
    return 0
  fi
  local -a exs
  mapfile -t exs < <(_steami_exemples_bash)
  _steami_filtrer_icase "$cur" "${exs[@]}"
}

_steami_copier_complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  local i a_remplacer=0 nb_pos=0
  for ((i = 1; i < COMP_CWORD; i++)); do
    case "${COMP_WORDS[i]}" in
      --remplacer) a_remplacer=1 ;;
      -h|--help) return 0 ;;
      -*) ;;
      *) nb_pos=$((nb_pos + 1)) ;;
    esac
  done
  if [[ "$cur" == -* ]]; then
    if [ "$a_remplacer" -eq 0 ]; then
      _steami_filtrer_icase "$cur" --remplacer -h --help
    else
      _steami_filtrer_icase "$cur" -h --help
    fi
    return 0
  fi
  [ "$nb_pos" -eq 0 ] || return 0
  local -a exs
  mapfile -t exs < <(_steami_exemples_bash)
  _steami_filtrer_icase "$cur" "${exs[@]}"
}

_steami_serveur_complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  [ "$COMP_CWORD" -eq 1 ] || return 0
  if [[ "$cur" == -* ]]; then
    _steami_filtrer_icase "$cur" -h --help
  else
    _steami_filtrer_icase "$cur" start stop status
  fi
}

_steami_aide_seule_complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  [ "$COMP_CWORD" -eq 1 ] || return 0
  if [[ "$cur" == -* ]]; then
    _steami_filtrer_icase "$cur" -h --help
  else
    COMPREPLY=()
  fi
}

complete -F _steami_exemples_complete steami-exemples
complete -F _steami_compiler_complete steami-compiler
complete -F _steami_copier_complete steami-copier
complete -F _steami_serveur_complete steami-serveur
complete -F _steami_aide_seule_complete steami-televerser
complete -F _steami_aide_seule_complete steami-sauver
complete -F _steami_aide_seule_complete steami-intellisense
