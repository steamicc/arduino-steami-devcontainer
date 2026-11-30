#!/usr/bin/env bats
# Les versions d'outils de l'image n'ont qu'une source dans ce dépôt :
# `ARG STEAMI_PIO` et `ARG STEAMI_BLE` du Dockerfile, et les deux lignes
# `platform` / `platform_packages` de amorcage/platformio.ini. Toutes viennent
# d'outils.json d'arduino-steami-lib, écrites par le robot suivre-paquet
# (.github/scripts/suivre-paquet.sh outils). Aucune autre copie ne doit traîner.
# Lancer : bats tests/versions-outils.bats

bats_require_minimum_version 1.5.0

setup() {
  RACINE="$BATS_TEST_DIRNAME/.."
  DOCKERFILE="$RACINE/.devcontainer/source/Dockerfile"
  INI="$RACINE/.devcontainer/source/amorcage/platformio.ini"
  SMOKE="$RACINE/.devcontainer/smoke-test.sh"
  CONTRIBUTING="$RACINE/CONTRIBUTING.md"
  PIO=$(sed -n 's/^ARG STEAMI_PIO=//p' "$DOCKERFILE")
  BLE=$(sed -n 's/^ARG STEAMI_BLE=//p' "$DOCKERFILE")
  STSTM32=$(sed -n 's/^platform = ststm32@//p' "$INI")
  FRAMEWORK=$(sed -n 's|^platform_packages = platformio/framework-arduinoststm32@||p' "$INI")
}

# absent <motif ERE> <fichier> : échoue si le motif est trouvé
# (« ! grep » ne fait pas échouer un test bats).
absent() {
  if grep -nE "$1" "$2"; then
    echo "« $1 » trouvé dans $2"
    return 1
  fi
}

# version_entiere <version> : motif ERE de la version comme mot entier
# (2.0.0 ne doit pas se trouver dans 12.0.0 ni dans 2.0.0.1).
version_entiere() {
  printf '(^|[^0-9.])%s([^0-9.]|$)' "${1//./\\.}"
}

# absente <version> <fichier> : comme absent, pour une version exacte (non vide).
absente() {
  [ -n "$1" ] || { echo "chaîne vide"; return 1; }
  if grep -nE -- "$(version_entiere "$1")" "$2"; then
    echo "« $1 » trouvé dans $2"
    return 1
  fi
}

# une_fois <version> <fichier> : la version n'apparaît que sur une ligne.
une_fois() {
  [ -n "$1" ] || { echo "chaîne vide"; return 1; }
  local n
  n=$(grep -cE -- "$(version_entiere "$1")" "$2")
  [ "$n" -eq 1 ] || { echo "« $1 » : $n lignes dans $2"; return 1; }
}

@test "Dockerfile : ARG STEAMI_PIO et STEAMI_BLE, une fois chacun, versions exactes X.Y.Z" {
  [ "$(grep -c '^ARG STEAMI_PIO=' "$DOCKERFILE")" -eq 1 ]
  [ "$(grep -c '^ARG STEAMI_BLE=' "$DOCKERFILE")" -eq 1 ]
  [[ "$PIO" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  [[ "$BLE" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "Dockerfile : plus de version écrite en dur pour PlatformIO ni STM32duinoBLE" {
  absent 'platformio==[0-9]' "$DOCKERFILE"
  absent 'STM32duinoBLE@[0-9]' "$DOCKERFILE"
  absent 'version [0-9]' "$DOCKERFILE"
}

@test "Dockerfile : les ARG servent à l'installation et à la vérification" {
  # shellcheck disable=SC2016 # les lignes exactes, sans expansion
  grep -qF '"platformio==${STEAMI_PIO}"' "$DOCKERFILE"
  # shellcheck disable=SC2016
  grep -qF '"PlatformIO Core, version ${STEAMI_PIO}"' "$DOCKERFILE"
  # shellcheck disable=SC2016
  grep -qF '"stm32duino/STM32duinoBLE@${STEAMI_BLE}"' "$DOCKERFILE"
}

@test "Dockerfile : les valeurs des ARG n'apparaissent nulle part ailleurs (commentaires compris)" {
  une_fois "$PIO" "$DOCKERFILE"
  une_fois "$BLE" "$DOCKERFILE"
  absente "$STSTM32" "$DOCKERFILE"
  absente "$FRAMEWORK" "$DOCKERFILE"
}

@test "amorcage/platformio.ini : versions exactes, seulement sur les lignes platform et platform_packages" {
  [[ "$STSTM32" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  [[ "$FRAMEWORK" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  if grep -vE '^(platform|platform_packages) = ' "$INI" | grep -nE '[0-9]+\.[0-9]+\.[0-9]+'; then
    echo "version en dehors des lignes platform et platform_packages"
    return 1
  fi
}

@test "smoke-test.sh : plus de 6.1.19, versions relues dans le Dockerfile" {
  absent '6\.1\.19' "$SMOKE"
  absente "$PIO" "$SMOKE"
  absente "$BLE" "$SMOKE"
  grep -qF "s/^ARG STEAMI_PIO=//p" "$SMOKE"
  grep -qF "s/^ARG STEAMI_BLE=//p" "$SMOKE"
}

@test "CONTRIBUTING.md : aucune version d'outil recopiée" {
  for v in "$PIO" "$BLE" "$STSTM32" "$FRAMEWORK"; do
    absente "$v" "$CONTRIBUTING"
  done
  grep -qF 'outils.json' "$CONTRIBUTING"
}
