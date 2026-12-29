#!/usr/bin/env bash
# Lit et écrit les versions épinglées dans l'image, pour les sources de
# .github/epinglages.json. Lancé à la racine du dépôt par le moteur
# d'épinglage (steamicc/epinglages). Tests : tests/epingler.bats.
#
#   epingler.sh daplink-verifier | paquet-verifier
#       Écrit {"ancienne": …, "nouvelle": …}. Une release plus ancienne que
#       celle de l'image n'est jamais proposée.
#   epingler.sh daplink
#       Met la release DAPLink et le sha256 de son firmware dans les deux ARG
#       STEAMI_DAPLINK_* du Dockerfile, après l'avoir téléchargé et comparé à
#       l'empreinte publiée par GitHub.
#   epingler.sh paquet
#       Met le tag du paquet dans ARG STEAMI_PAQUET, et reporte depuis
#       arduino-steami-lib, au même tag :
#         - outils.json : platformio-core          → ARG STEAMI_PIO
#                         STM32duinoBLE            → ARG STEAMI_BLE
#                         ststm32                  → platform = ststm32@…
#                         framework-arduinoststm32 → platform_packages = …@…
#           (les deux dernières dans amorcage/platformio.ini) ;
#         - boards/steami.json, copié tel quel.
#
# Les deux dernières lisent EPINGLAGE_VERSION (version à épingler) et
# EPINGLAGE_NOTE (fichier dont le texte est ajouté à la PR). Tout est vérifié
# avant d'écrire : en cas d'erreur, rien n'est modifié, le moteur garde
# l'ancienne version et ouvre une issue avec le message.
set -euo pipefail

DOCKERFILE=.devcontainer/source/Dockerfile
INI=.devcontainer/source/amorcage/platformio.ini
CARTE=.devcontainer/source/boards/steami.json
BINAIRE=stm32f103xb_steami32_if_crc.bin
FORMAT_DAPLINK='^[0-9]{4}-[0-9]{2}-[0-9]{2}\.[0-9]+$'
FORMAT_PAQUET='^v[0-9]+\.[0-9]+\.[0-9]+$'
FORMAT_OUTIL='^[0-9]+\.[0-9]+\.[0-9]+$'

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

erreur() {
  echo "epingler : $*" >&2
  exit 1
}

# une_ligne <préfixe> <fichier> : une seule ligne commence par ce préfixe.
une_ligne() {
  local n
  n=$(grep -c "^$1" "$2" || true)
  [ "$n" -eq 1 ] || erreur "« $1 » absent ou répété dans $2 ($n lignes)."
}

valeur() { # <préfixe> <fichier>
  une_ligne "$1" "$2"
  sed -n "s|^$1||p" "$2"
}

ecrire() { # <préfixe> <valeur> <fichier>
  sed -i "s|^$1.*|$1$2|" "$3"
  grep -qxF "$1$2" "$3" || erreur "$1$2 non écrit dans $3."
}

# versions <ARG> <dépôt> <format> [<fichier attendu>] : le JSON lu par le moteur.
versions() {
  local ancienne nouvelle release v
  ancienne=$(valeur "ARG $1=" "$DOCKERFILE")
  release=$(gh api "repos/steamicc/$2/releases/latest")
  nouvelle=$(jq -r .tag_name <<<"$release")
  for v in "$ancienne" "$nouvelle"; do
    [[ "$v" =~ $3 ]] || erreur "$2 : version « $v » invalide."
  done
  if [ "$(printf '%s\n' "$ancienne" "$nouvelle" | sort -V | tail -n1)" != "$nouvelle" ]; then
    nouvelle=$ancienne
  elif [ "$ancienne" != "$nouvelle" ] && [ -n "${4:-}" ]; then
    jq -e --arg f "$4" 'any(.assets[]; .name == $f)' <<<"$release" >/dev/null \
      || erreur "la release $nouvelle de $2 n'a pas (encore) le fichier $4."
  fi
  jq -n --arg a "$ancienne" --arg n "$nouvelle" '{ancienne: $a, nouvelle: $n}'
}

# lire_lib <chemin> <fichier> : un fichier d'arduino-steami-lib, au tag du paquet.
lire_lib() {
  gh api -H "Accept: application/vnd.github.raw" \
    "repos/steamicc/arduino-steami-lib/contents/$1?ref=$EPINGLAGE_VERSION" >"$2" \
    || erreur "lecture de $1 d'arduino-steami-lib $EPINGLAGE_VERSION impossible."
  jq -es 'length == 1 and (.[0] | type == "object")' "$2" >/dev/null 2>&1 \
    || erreur "$1 d'arduino-steami-lib $EPINGLAGE_VERSION n'est pas un objet JSON."
}

case "${1:-}" in
  daplink-verifier)
    versions STEAMI_DAPLINK_RELEASE DAPLink "$FORMAT_DAPLINK" "$BINAIRE"
    ;;
  daplink)
    [[ "$EPINGLAGE_VERSION" =~ $FORMAT_DAPLINK ]] || erreur "release « $EPINGLAGE_VERSION » invalide."
    une_ligne "ARG STEAMI_DAPLINK_RELEASE=" "$DOCKERFILE"
    une_ligne "ARG STEAMI_DAPLINK_SHA256=" "$DOCKERFILE"
    empreinte=$(gh api "repos/steamicc/DAPLink/releases/tags/$EPINGLAGE_VERSION" \
      | jq -r --arg f "$BINAIRE" 'first(.assets[] | select(.name == $f)) | .digest // ""')
    gh release download "$EPINGLAGE_VERSION" -R steamicc/DAPLink -p "$BINAIRE" -O "$TMP/$BINAIRE"
    sha=$(sha256sum "$TMP/$BINAIRE" | cut -d' ' -f1)
    [ "$empreinte" = "sha256:$sha" ] \
      || erreur "$BINAIRE : sha256 $sha différent de l'empreinte publiée « $empreinte »."
    ecrire "ARG STEAMI_DAPLINK_RELEASE=" "$EPINGLAGE_VERSION" "$DOCKERFILE"
    ecrire "ARG STEAMI_DAPLINK_SHA256=" "$sha" "$DOCKERFILE"
    ;;
  paquet-verifier)
    versions STEAMI_PAQUET arduino-steami "$FORMAT_PAQUET"
    ;;
  paquet)
    [[ "$EPINGLAGE_VERSION" =~ $FORMAT_PAQUET ]] || erreur "tag « $EPINGLAGE_VERSION » invalide."
    # Clé d'outils.json, préfixe de la ligne qui porte sa version, fichier.
    lignes=(
      "platformio-core|ARG STEAMI_PIO=|$DOCKERFILE"
      "ststm32|platform = ststm32@|$INI"
      "framework-arduinoststm32|platform_packages = platformio/framework-arduinoststm32@|$INI"
      "STM32duinoBLE|ARG STEAMI_BLE=|$DOCKERFILE"
    )
    lire_lib outils.json "$TMP/outils.json"
    lire_lib boards/steami.json "$TMP/carte.json"
    declare -A nouvelle=()
    une_ligne "ARG STEAMI_PAQUET=" "$DOCKERFILE"
    [ -f "$CARTE" ] || erreur "$CARTE introuvable."
    for l in "${lignes[@]}"; do
      IFS='|' read -r cle prefixe f <<<"$l"
      une_ligne "$prefixe" "$f"
      v=$(jq -r --arg c "$cle" '.[$c] | if type == "string" then . else "" end' "$TMP/outils.json")
      [[ "$v" =~ $FORMAT_OUTIL ]] || erreur "outils.json : « $cle » absent ou hors format X.Y.Z (obtenu : « $v »)."
      nouvelle[$cle]=$v
    done

    ecrire "ARG STEAMI_PAQUET=" "$EPINGLAGE_VERSION" "$DOCKERFILE"
    : >"$TMP/note"
    for l in "${lignes[@]}"; do
      IFS='|' read -r cle prefixe f <<<"$l"
      v=${nouvelle[$cle]}
      ancienne=$(valeur "$prefixe" "$f")
      [ "$ancienne" != "$v" ] || continue
      ecrire "$prefixe" "$v" "$f"
      # shellcheck disable=SC2016 # des accents graves Markdown, pas une substitution
      printf -- '- `%s` : %s → %s\n' "$cle" "$ancienne" "$v" >>"$TMP/note"
    done
    if ! diff -u --label avant --label après "$CARTE" "$TMP/carte.json" >"$TMP/carte.diff"; then
      cp "$TMP/carte.json" "$CARTE"
      # shellcheck disable=SC2016
      printf '\nLa carte `boards/steami.json` change :\n\n```diff\n%s\n```\n' "$(cat "$TMP/carte.diff")" >>"$TMP/note"
    fi
    cat "$TMP/note" >>"$EPINGLAGE_NOTE"
    ;;
  *)
    echo "Usage : epingler.sh daplink-verifier | daplink | paquet-verifier | paquet" >&2
    exit 2
    ;;
esac
