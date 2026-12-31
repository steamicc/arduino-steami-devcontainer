#!/usr/bin/env bats
# Tests de .github/scripts/epingler.sh et de .github/epinglages.json, que lit
# le moteur d'épinglage. Sans réseau : `gh` est un faux.
# Lancer : bats tests/epingler.bats

bats_require_minimum_version 1.5.0

RACINE="$BATS_TEST_DIRNAME/.."
BINAIRE=stm32f103xb_steami32_if_crc.bin

# Versions de départ de la copie, fixées ici : les tests ne dépendent pas des
# versions du dépôt, que le robot change.
PIO_FIXE=6.1.10
STSTM32_FIXE=19.0.0
FRAMEWORK_FIXE=4.20000.0
BLE_FIXE=1.4.0
PAQUET_FIXE=v0.41.0
DAPLINK_FIXE=2026-11-25.3

# setup : copie des fichiers épinglés dans un dépôt git temporaire, qui sert de
# répertoire courant, et faux gh.
setup() {
  SCRIPT="$(cd "$RACINE" && pwd)/.github/scripts/epingler.sh"
  DEPOT="$BATS_TEST_TMPDIR/depot"
  DOCKERFILE="$DEPOT/.devcontainer/source/Dockerfile"
  INI="$DEPOT/.devcontainer/source/amorcage/platformio.ini"
  CARTE="$DEPOT/.devcontainer/source/boards/steami.json"
  mkdir -p "${INI%/*}" "${CARTE%/*}"
  cp "$RACINE/.devcontainer/source/Dockerfile" "$DOCKERFILE"
  cp "$RACINE/.devcontainer/source/amorcage/platformio.ini" "$INI"
  cp "$RACINE/.devcontainer/source/boards/steami.json" "$CARTE"
  sed -i -e "s|^ARG STEAMI_PIO=.*|ARG STEAMI_PIO=$PIO_FIXE|" \
         -e "s|^ARG STEAMI_BLE=.*|ARG STEAMI_BLE=$BLE_FIXE|" \
         -e "s|^ARG STEAMI_PAQUET=.*|ARG STEAMI_PAQUET=$PAQUET_FIXE|" \
         -e "s|^ARG STEAMI_DAPLINK_RELEASE=.*|ARG STEAMI_DAPLINK_RELEASE=$DAPLINK_FIXE|" "$DOCKERFILE"
  sed -i -e "s|^platform = ststm32@.*|platform = ststm32@$STSTM32_FIXE|" \
         -e "s|^platform_packages = platformio/framework-arduinoststm32@.*|platform_packages = platformio/framework-arduinoststm32@$FRAMEWORK_FIXE|" "$INI"
  git -C "$DEPOT" init -q
  git -C "$DEPOT" add -A
  git -C "$DEPOT" -c user.name=t -c user.email=t@example.invalid commit -qm initial

  # Faux gh : ses réponses sont les fichiers de $REPONSES ; un fichier absent
  # est une erreur de l'API.
  export REPONSES="$BATS_TEST_TMPDIR/reponses"
  mkdir -p "$REPONSES" "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/gh" <<'GH'
#!/bin/bash
echo "$*" >> "$REPONSES/journal"
servir() { cat "$REPONSES/$1" 2>/dev/null || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; }
case "$*" in
  *releases/latest) servir derniere ;;
  *releases/tags/*) servir release ;;
  *contents/outils.json*) servir outils.json ;;
  *contents/boards/steami.json*) servir carte.json ;;
  "release download"*) servir binaire > "${@: -1}" ;;
  *) echo "appel inattendu : $*" >&2; exit 1 ;;
esac
GH
  chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"

  export EPINGLAGE_NOTE="$BATS_TEST_TMPDIR/note"
  : > "$EPINGLAGE_NOTE"
  cd "$DEPOT" || return 1
}

# release <tag> [<fichier> <empreinte>] : le JSON d'une release.
release() {
  jq -n --arg t "$1" --arg f "${2:-}" --arg d "${3:-}" \
    '{tag_name: $t, assets: (if $f == "" then [] else [{name: $f, digest: (if $d == "" then null else $d end)}] end)}'
}

# outils_json <pio> <ststm32> <framework> <ble> : avec les deux clés que
# l'image n'utilise pas.
outils_json() {
  cat > "$REPONSES/outils.json" <<EOT
{
  "platformio-core": "$1",
  "ststm32": "$2",
  "framework-arduinoststm32": "$3",
  "stm32duino": "3.1.1",
  "STM32duinoBLE": "$4",
  "arduino-cli": "1.6.1"
}
EOT
}

inchange() {
  [ -z "$(git -C "$DEPOT" status --porcelain)" ]
}

lignes_changees() {
  git -C "$DEPOT" diff -U0 | grep -c '^[-+][^-+]'
}

# ---------------------------------------------------------------------------
# Configuration du moteur

@test "epinglages.json : chaque commande existe dans le script" {
  local n=0 commande
  while read -r commande; do
    n=$((n + 1))
    [[ "$commande" == "bash .github/scripts/epingler.sh "* ]]
    grep -qxF "  ${commande##* })" "$SCRIPT"
  done < <(jq -r '.sources[] | select(.type == "commande") | .verifier, .appliquer' "$RACINE/.github/epinglages.json")
  [ "$n" -eq 4 ]
}

@test "epinglages.json : les paquets npm sont des dépendances de la page" {
  local n=0 dossier paquet
  while IFS=$'\t' read -r dossier paquet; do
    n=$((n + 1))
    jq -e --arg p "$paquet" '.dependencies[$p]' "$RACINE/$dossier/package.json"
  done < <(jq -r '.sources[] | select(.type == "npm") | .dossier as $d | .paquets[] | [$d, .] | @tsv' \
    "$RACINE/.github/epinglages.json")
  [ "$n" -eq 2 ]
}

@test "epinglages.json : les checks sont des jobs de leur workflow, lancé sur les PR" {
  local check fichier
  while IFS=$'\t' read -r check fichier; do
    grep -qxF "    name: $check" "$RACINE/.github/workflows/$fichier"
    grep -qxF "  pull_request:" "$RACINE/.github/workflows/$fichier"
  done < <(jq -r '.checks | to_entries[] | [.key, .value] | @tsv' "$RACINE/.github/epinglages.json")
}

# ---------------------------------------------------------------------------
# Lecture des versions

@test "verifier : release plus récente proposée" {
  release v0.42.0 > "$REPONSES/derniere"
  run --separate-stderr bash "$SCRIPT" paquet-verifier
  [ "$status" -eq 0 ]
  [ "$(jq -c . <<<"$output")" = "{\"ancienne\":\"$PAQUET_FIXE\",\"nouvelle\":\"v0.42.0\"}" ]
}

@test "verifier : versions comparées en nombre, jamais de retour en arrière" {
  propose() { # <commande> <dernière release>
    release "$2" "$BINAIRE" > "$REPONSES/derniere"
    bash "$SCRIPT" "$1" | jq -r .nouvelle
  }
  [ "$(propose paquet-verifier v0.100.0)" = v0.100.0 ]
  [ "$(propose paquet-verifier v0.9.0)" = "$PAQUET_FIXE" ]
  [ "$(propose paquet-verifier "$PAQUET_FIXE")" = "$PAQUET_FIXE" ]
  [ "$(propose daplink-verifier 2026-11-25.10)" = 2026-11-25.10 ]
  [ "$(propose daplink-verifier 2026-11-28.1)" = 2026-11-28.1 ]
  [ "$(propose daplink-verifier 2026-11-24.99)" = "$DAPLINK_FIXE" ]
}

@test "verifier : format inattendu, panne de l'API ou ARG répété, échec" {
  release 2026-11-28 "$BINAIRE" > "$REPONSES/derniere"
  run bash "$SCRIPT" daplink-verifier
  [ "$status" -ne 0 ]
  run bash "$SCRIPT" paquet-verifier
  [ "$status" -ne 0 ]
  rm "$REPONSES/derniere"
  run bash "$SCRIPT" paquet-verifier
  [ "$status" -ne 0 ]
  release v0.42.0 > "$REPONSES/derniere"
  sed -i '/^ARG STEAMI_PAQUET=/p' "$DOCKERFILE"
  run bash "$SCRIPT" paquet-verifier
  [ "$status" -ne 0 ]
}

@test "daplink-verifier : release sans son firmware, échec en attendant" {
  release 2026-11-28.4 > "$REPONSES/derniere"
  run bash "$SCRIPT" daplink-verifier
  [ "$status" -ne 0 ]
  [[ "$output" == *"$BINAIRE"* ]]
}

# ---------------------------------------------------------------------------
# daplink

@test "daplink : change les deux ARG et rien d'autre" {
  echo firmware > "$REPONSES/binaire"
  sha=$(sha256sum < "$REPONSES/binaire" | cut -d' ' -f1)
  release 2026-11-28.4 "$BINAIRE" "sha256:$sha" > "$REPONSES/release"
  EPINGLAGE_VERSION=2026-11-28.4 run bash "$SCRIPT" daplink
  [ "$status" -eq 0 ]
  grep -qx "ARG STEAMI_DAPLINK_RELEASE=2026-11-28.4" "$DOCKERFILE"
  grep -qx "ARG STEAMI_DAPLINK_SHA256=$sha" "$DOCKERFILE"
  [ "$(lignes_changees)" -eq 4 ]
}

@test "daplink : empreinte différente ou absente, échec sans rien écrire" {
  echo firmware > "$REPONSES/binaire"
  for empreinte in "sha256:$(printf 'a%.0s' {1..64})" ""; do
    release 2026-11-28.4 "$BINAIRE" "$empreinte" > "$REPONSES/release"
    EPINGLAGE_VERSION=2026-11-28.4 run bash "$SCRIPT" daplink
    [ "$status" -ne 0 ]
    [[ "$output" == *"empreinte publiée"* ]]
    inchange
  done
}

@test "daplink : ARG absent, échec sans rien écrire" {
  sed -i '/^ARG STEAMI_DAPLINK_SHA256=/d' "$DOCKERFILE"
  cp "$DOCKERFILE" "$BATS_TEST_TMPDIR/avant"
  EPINGLAGE_VERSION=2026-11-28.4 run bash "$SCRIPT" daplink
  [ "$status" -ne 0 ]
  cmp "$BATS_TEST_TMPDIR/avant" "$DOCKERFILE"
}

# ---------------------------------------------------------------------------
# paquet

# paquet : épingle v0.42.0, avec les réponses déjà préparées.
paquet() {
  [ -e "$REPONSES/carte.json" ] || cp "$CARTE" "$REPONSES/carte.json"
  EPINGLAGE_VERSION=v0.42.0 run bash "$SCRIPT" paquet
}

@test "paquet : ARG et versions d'outils, lus au même tag, et rien d'autre" {
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  paquet
  [ "$status" -eq 0 ]
  grep -qx 'ARG STEAMI_PAQUET=v0.42.0' "$DOCKERFILE"
  grep -qx 'ARG STEAMI_PIO=6.1.20' "$DOCKERFILE"
  grep -qx 'ARG STEAMI_BLE=1.5.1' "$DOCKERFILE"
  grep -qx 'platform = ststm32@20.0.1' "$INI"
  grep -qx 'platform_packages = platformio/framework-arduinoststm32@4.30101.0' "$INI"
  [ "$(lignes_changees)" -eq 10 ]
  [ "$(grep -c 'arduino-steami-lib/contents/.*?ref=v0.42.0$' "$REPONSES/journal")" -eq 2 ]
  [ "$(cat "$EPINGLAGE_NOTE")" = "$(printf '%s\n' \
    "- \`platformio-core\` : $PIO_FIXE → 6.1.20" \
    "- \`ststm32\` : $STSTM32_FIXE → 20.0.1" \
    "- \`framework-arduinoststm32\` : $FRAMEWORK_FIXE → 4.30101.0" \
    "- \`STM32duinoBLE\` : $BLE_FIXE → 1.5.1")" ]
}

@test "paquet : outils et carte inchangés, seul l'ARG du paquet change, sans note" {
  outils_json "$PIO_FIXE" "$STSTM32_FIXE" "$FRAMEWORK_FIXE" "$BLE_FIXE"
  paquet
  [ "$status" -eq 0 ]
  [ "$(lignes_changees)" -eq 2 ]
  [ ! -s "$EPINGLAGE_NOTE" ]
}

@test "paquet : carte recopiée, différences dans la PR" {
  outils_json "$PIO_FIXE" "$STSTM32_FIXE" "$FRAMEWORK_FIXE" "$BLE_FIXE"
  jq '.build.extra_flags = "-DSTEAMI_TEST"' "$CARTE" > "$REPONSES/carte.json"
  paquet
  [ "$status" -eq 0 ]
  cmp "$REPONSES/carte.json" "$CARTE"
  grep -qF 'STEAMI_TEST' "$EPINGLAGE_NOTE"
}

@test "paquet : outils.json invalide, échec sans rien écrire" {
  jq '.name = "autre"' "$CARTE" > "$REPONSES/carte.json"
  for mauvaise in '^6.1.19' '6' 'v6.1.19' '6.1' '' '6.1.19 '; do
    outils_json 6.1.20 "$mauvaise" 4.30101.0 1.5.1
    paquet
    [ "$status" -ne 0 ]
    [[ "$output" == *ststm32* ]]
    inchange
  done
  for filtre in 'del(.STM32duinoBLE)' '.["platformio-core"] = 6'; do
    outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
    jq "$filtre" "$REPONSES/outils.json" > "$BATS_TEST_TMPDIR/o" && mv "$BATS_TEST_TMPDIR/o" "$REPONSES/outils.json"
    paquet
    [ "$status" -ne 0 ]
    inchange
  done
  echo 'pas du json' > "$REPONSES/outils.json"
  paquet
  [ "$status" -ne 0 ]
  inchange
}

@test "paquet : carte invalide ou fichier absent au tag, échec sans rien écrire" {
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  for contenu in '{ pas du json' ''; do
    printf '%s' "$contenu" > "$REPONSES/carte.json"
    paquet
    [ "$status" -ne 0 ]
    inchange
  done
  cp "$CARTE" "$REPONSES/carte.json"
  rm "$REPONSES/outils.json"
  paquet
  [ "$status" -ne 0 ]
  [[ "$output" == *outils.json* ]]
  inchange
}

@test "paquet : ligne à réécrire absente ou en double, échec sans rien écrire" {
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  for cas in 'd:^ARG STEAMI_PIO=' 'p:^ARG STEAMI_BLE=' 'd:^platform = ststm32@' \
             'p:^platform_packages = platformio/framework-arduinoststm32@'; do
    git checkout -q -- .
    motif=${cas#*:}
    case "$motif" in *ARG*) f=$DOCKERFILE ;; *) f=$INI ;; esac
    sed -i "\\|$motif|${cas%%:*}" "$f"
    git diff > "$BATS_TEST_TMPDIR/avant"
    paquet
    [ "$status" -ne 0 ]
    git diff | cmp - "$BATS_TEST_TMPDIR/avant"
  done
}

# autre_que <voulue> <actuelle> : <voulue>, ou <actuelle> au patch suivant si
# les deux sont égales (pour qu'une version change toujours).
autre_que() {
  if [ "$1" != "$2" ]; then echo "$1"; else echo "${2%.*}.$((${2##*.} + 1))"; fi
}

@test "paquet : après une vraie mise à jour des versions, toute la suite passe encore" {
  # Ce que fait la PR du robot dans les vrais fichiers du dépôt : un test qui
  # dépendrait des versions d'aujourd'hui bloquerait cette PR, et toute la chaîne
  # (image, starter, wiki) avec elle. Pas de récursion dans la copie.
  if [ -n "${STEAMI_SUITE_COPIE:-}" ]; then
    skip "déjà dans la copie du dépôt"
  fi
  COPIE="$BATS_TEST_TMPDIR/copie"
  mkdir -p "$COPIE"
  cp -a "$RACINE/." "$COPIE/"
  # Pas de variable « i » : le « run » à options de bats 1.8.2 (Debian, dans
  # l'image) l'écrase (boucle sans « local » dans bats_version_lt).
  local dockerfile="$COPIE/.devcontainer/source/Dockerfile"
  local ini="$COPIE/.devcontainer/source/amorcage/platformio.ini"
  outils_json \
    "$(autre_que 6.1.20 "$(sed -n 's/^ARG STEAMI_PIO=//p' "$dockerfile")")" \
    "$(autre_que 20.0.1 "$(sed -n 's/^platform = ststm32@//p' "$ini")")" \
    "$(autre_que 4.30101.0 "$(sed -n 's|^platform_packages = platformio/framework-arduinoststm32@||p' "$ini")")" \
    "$(autre_que 1.5.1 "$(sed -n 's/^ARG STEAMI_BLE=//p' "$dockerfile")")"
  cd "$COPIE"
  paquet
  [ "$status" -eq 0 ]
  # Les quatre versions ont bien changé (sinon le test ne prouve rien).
  [ "$(grep -c ' → ' "$EPINGLAGE_NOTE")" -eq 4 ]
  STEAMI_SUITE_COPIE=1 run bats "$COPIE/tests/"
  echo "$output" | grep -E '^not ok' || true
  [ "$status" -eq 0 ]
  # La suite a bien tourné, ce test seul sauté.
  [ "$(grep -c '^ok .*toute la suite passe encore # skip' <<<"$output")" -eq 1 ]
  [ "$(grep -c '^ok ' <<<"$output")" -gt 90 ]
}

@test "usage : commande inconnue refusée" {
  run bash "$SCRIPT" bidule
  [ "$status" -eq 2 ]
}
