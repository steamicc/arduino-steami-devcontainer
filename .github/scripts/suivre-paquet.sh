#!/usr/bin/env bash
# Décisions du robot suivre-paquet, testées dans tests/suivre-paquet.bats.
#
#   suivre-paquet.sh anciennes <branche> <slug-app>   (JSON de `gh pr list` sur l'entrée)
#       Numéros des PR ouvertes à fermer : branche chore/paquet-* de ce dépôt,
#       ouverte par l'App, autre que <branche>. Pas de --author côté gh (index
#       de recherche en retard) : le filtre se fait ici.
#
#   suivre-paquet.sh conflit <slug-app>   (JSON de `gh pr view --json mergeable,commits,isDraft,labels`)
#       ok       : la PR n'est pas en conflit (ou l'état est encore inconnu)
#       recreer  : en conflit, tous les commits sont de l'App : fermer la PR
#                  et en rouvrir une depuis main
#       humain   : en conflit, mais une personne a poussé dessus (ou la liste des
#                  commits / auteurs est vide) : ne rien casser
#       garde    : en conflit, mais en brouillon ou avec l'étiquette
#                  « garder-ouverte » : un mainteneur la gère à la main
#
#   suivre-paquet.sh telecharger <chemin> <tag> <fichier>
#       Télécharge <chemin> d'arduino-steami-lib au tag vX.Y.Z (API GitHub,
#       gh api) dans <fichier>, puis affiche ce chemin. Absent à ce tag (404 :
#       les releases antérieures à outils.json) : affiche « - », sans rien créer.
#       Toute autre erreur de l'API fait échouer la commande.
#
#   suivre-paquet.sh outils <outils.json|-> <carte.json|-> <racine>
#       Reporte dans le dépôt <racine> les versions d'outils d'outils.json
#       (arduino-steami-lib) et la carte boards/steami.json :
#         - platformio-core          → ARG STEAMI_PIO du Dockerfile
#         - STM32duinoBLE            → ARG STEAMI_BLE du Dockerfile
#         - ststm32                  → platform = ststm32@… (amorcage/platformio.ini)
#         - framework-arduinoststm32 → platform_packages = platformio/framework-arduinoststm32@…
#         - la carte est copiée telle quelle dans .devcontainer/source/boards/steami.json.
#       « - » : fichier absent au tag, rien à reporter. Les autres clés
#       d'outils.json (stm32duino, arduino-cli) ne servent pas ici. Tout est
#       vérifié avant d'écrire (clés présentes, versions exactes X.Y.Z, chaque
#       ligne à réécrire présente une fois, carte en JSON) : en cas d'erreur,
#       rien n'est écrit. Ne touche jamais aux autres lignes (STEAMI_PAQUET,
#       STEAMI_DAPLINK_*). Écrit une ligne Markdown par version changée.
#
# Sortie 2, avec un message sur stderr, si une entrée est invalide.
set -euo pipefail

FORMAT_VERSION='^[0-9]+\.[0-9]+\.[0-9]+$'

erreur() {
  echo "suivre-paquet : $*" >&2
  exit 2
}

# une_ligne <motif BRE> <fichier> : le motif est sur exactement une ligne.
une_ligne() {
  local n
  n=$(grep -c "$1" "$2" || true)
  [ "$n" -eq 1 ] || erreur "« $1 » absent ou répété dans $2 ($n lignes)."
}

cmd=${1:-}
case "$cmd" in
  anciennes)
    branche=${2:?branche}
    slug=${3:?slug}
    jq -r --arg branche "$branche" --arg a1 "app/$slug" --arg a2 "${slug}[bot]" \
      '.[] | select((.isCrossRepository | not)
         and (.headRefName | startswith("chore/paquet-"))
         and .headRefName != $branche
         and (.author.login == $a1 or .author.login == $a2)) | .number'
    ;;
  conflit)
    slug=${2:?slug}
    jq -r --arg a1 "$slug" --arg a2 "${slug}[bot]" --arg a3 "app/$slug" \
      'if .mergeable != "CONFLICTING" then "ok"
       elif (.isDraft == true) or any((.labels // [])[]; .name == "garder-ouverte") then "garde"
       elif ((.commits | length) > 0
             and all(.commits[]; (.authors | length) > 0
                     and all(.authors[]; .login == $a1 or .login == $a2 or .login == $a3))) then "recreer"
       else "humain" end'
    ;;
  telecharger)
    [ $# -eq 4 ] || erreur "usage : telecharger <chemin> <tag> <fichier>"
    chemin=$2 tag=$3 fichier=$4
    [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || erreur "tag « $tag » invalide : le format attendu est vX.Y.Z"
    brut=$(mktemp)
    err=$(mktemp)
    trap 'rm -f "$brut" "$err"' EXIT
    if gh api "repos/steamicc/arduino-steami-lib/contents/$chemin?ref=$tag" --jq .content >"$brut" 2>"$err"; then
      base64 -d <"$brut" >"$fichier"
      printf '%s\n' "$fichier"
    elif grep -qF '(HTTP 404)' "$err"; then
      echo "$chemin absent d'arduino-steami-lib $tag." >&2
      echo -
    else
      cat "$err" >&2
      echo "suivre-paquet : lecture de $chemin d'arduino-steami-lib $tag impossible." >&2
      exit 1
    fi
    ;;
  outils)
    [ $# -eq 4 ] || erreur "usage : outils <outils.json|-> <carte.json|-> <racine>"
    source_outils=$2 source_carte=$3 racine=$4
    dockerfile="$racine/.devcontainer/source/Dockerfile"
    ini="$racine/.devcontainer/source/amorcage/platformio.ini"
    carte="$racine/.devcontainer/source/boards/steami.json"
    [ -d "$racine/.devcontainer/source" ] || erreur "$racine n'est pas la racine du dépôt de l'image."
    # Clé d'outils.json, préfixe de la ligne qui porte sa version, fichier.
    lignes=(
      "platformio-core|ARG STEAMI_PIO=|$dockerfile"
      "ststm32|platform = ststm32@|$ini"
      "framework-arduinoststm32|platform_packages = platformio/framework-arduinoststm32@|$ini"
      "STM32duinoBLE|ARG STEAMI_BLE=|$dockerfile"
    )
    # 1. Tout vérifier avant d'écrire quoi que ce soit.
    declare -A nouvelle=()
    if [ "$source_outils" != - ]; then
      [ -f "$source_outils" ] || erreur "$source_outils introuvable."
      jq -e 'type == "object"' "$source_outils" >/dev/null 2>&1 \
        || erreur "$source_outils n'est pas un objet JSON."
      for l in "${lignes[@]}"; do
        IFS='|' read -r cle _ _ <<<"$l"
        v=$(jq -r --arg c "$cle" '.[$c] | if type == "string" then . else "" end' "$source_outils")
        [[ "$v" =~ $FORMAT_VERSION ]] \
          || erreur "outils.json : « $cle » absent ou hors format X.Y.Z (obtenu : « $v »)."
        nouvelle[$cle]=$v
      done
      for l in "${lignes[@]}"; do
        IFS='|' read -r _ prefixe f <<<"$l"
        [ -f "$f" ] || erreur "$f introuvable."
        une_ligne "^$prefixe" "$f"
      done
    fi
    if [ "$source_carte" != - ]; then
      [ -f "$source_carte" ] || erreur "$source_carte introuvable."
      if ! [ -s "$source_carte" ] || ! jq -e . "$source_carte" >/dev/null 2>&1; then
        erreur "$source_carte n'est pas du JSON."
      fi
      [ -f "$carte" ] || erreur "$carte introuvable."
    fi
    # 2. Écrire.
    if [ "$source_outils" != - ]; then
      for l in "${lignes[@]}"; do
        IFS='|' read -r cle prefixe f <<<"$l"
        v=${nouvelle[$cle]}
        ancienne=$(sed -n "s|^$prefixe||p" "$f")
        [ "$ancienne" != "$v" ] || continue
        sed -i "s|^$prefixe.*|$prefixe$v|" "$f"
        grep -qxF "$prefixe$v" "$f" || erreur "$prefixe$v non écrit dans $f."
        # shellcheck disable=SC2016 # des accents graves Markdown, pas une substitution
        printf -- '- `%s` : %s → %s\n' "$cle" "$ancienne" "$v"
      done
    fi
    if [ "$source_carte" != - ]; then
      cmp -s "$source_carte" "$carte" || cp "$source_carte" "$carte"
    fi
    ;;
  *)
    echo "usage: $0 anciennes <branche> <slug> | conflit <slug> | telecharger <chemin> <tag> <fichier> | outils <outils.json|-> <carte.json|-> <racine>" >&2
    exit 2
    ;;
esac
