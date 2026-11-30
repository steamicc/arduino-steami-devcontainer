#!/usr/bin/env bats
# Tests des décisions du robot suivre-paquet (PR dépassées, PR en conflit).
# Lancer : bats tests/suivre-paquet.bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="$BATS_TEST_DIRNAME/../.github/scripts/suivre-paquet.sh"
}

liste() {
  cat <<'EOT'
[
 {"number":10,"headRefName":"chore/paquet-v0.47.0","isCrossRepository":false,"author":{"login":"app/robot"}},
 {"number":11,"headRefName":"chore/paquet-v0.48.0","isCrossRepository":false,"author":{"login":"app/robot"}},
 {"number":12,"headRefName":"chore/paquet-v0.46.0","isCrossRepository":true,"author":{"login":"app/robot"}},
 {"number":13,"headRefName":"chore/paquet-v0.45.0","isCrossRepository":false,"author":{"login":"alice"}},
 {"number":14,"headRefName":"chore/image-2026.11.1","isCrossRepository":false,"author":{"login":"app/robot"}},
 {"number":15,"headRefName":"chore/paquet-v0.44.0","isCrossRepository":false,"author":{"login":"robot[bot]"}}
]
EOT
}

@test "anciennes : seules les PR du robot, de ce dépôt, chore/paquet-*, autres que la courante" {
  run bash -c "'$SCRIPT' anciennes chore/paquet-v0.48.0 robot <<< \"\$(cat <<'EOT'
$(liste)
EOT
)\""
  [ "$status" -eq 0 ]
  [ "$output" = $'10\n15' ]
}

@test "anciennes : rien à fermer s'il n'y a que la PR courante" {
  run bash -c "echo '[{\"number\":11,\"headRefName\":\"chore/paquet-v0.48.0\",\"isCrossRepository\":false,\"author\":{\"login\":\"app/robot\"}}]' | '$SCRIPT' anciennes chore/paquet-v0.48.0 robot"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

pr() { # état, logins des auteurs des commits ; EXTRA = champs JSON en plus
  local m=$1; shift
  local c="" l
  for l in "$@"; do c="$c{\"authors\":[{\"login\":\"$l\"}]},"; done
  printf '{"mergeable":"%s","commits":[%s]%s}' "$m" "${c%,}" "${EXTRA:-}"
}

@test "conflit : PR mergeable, ok" {
  run bash -c "$(declare -f pr); pr MERGEABLE 'robot[bot]' | '$SCRIPT' conflit robot"
  [ "$output" = ok ]
}

@test "conflit : état inconnu, ok (on réessaiera)" {
  run bash -c "$(declare -f pr); pr UNKNOWN 'robot[bot]' | '$SCRIPT' conflit robot"
  [ "$output" = ok ]
}

@test "conflit : en conflit, commits du robot seulement, recreer" {
  run bash -c "$(declare -f pr); pr CONFLICTING 'robot[bot]' robot | '$SCRIPT' conflit robot"
  [ "$output" = recreer ]
}

@test "conflit : en conflit avec un commit d'une personne, humain" {
  run bash -c "$(declare -f pr); pr CONFLICTING 'robot[bot]' alice | '$SCRIPT' conflit robot"
  [ "$output" = humain ]
}

@test "conflit : en brouillon, garde (pas de recréation)" {
  run bash -c "$(declare -f pr); EXTRA=',\"isDraft\":true,\"labels\":[]' pr CONFLICTING 'robot[bot]' | '$SCRIPT' conflit robot"
  [ "$output" = garde ]
}

@test "conflit : étiquette garder-ouverte, garde" {
  run bash -c "$(declare -f pr); EXTRA=',\"isDraft\":false,\"labels\":[{\"name\":\"garder-ouverte\"}]' pr CONFLICTING 'robot[bot]' | '$SCRIPT' conflit robot"
  [ "$output" = garde ]
}

@test "conflit : liste de commits vide, humain" {
  run bash -c "echo '{\"mergeable\":\"CONFLICTING\",\"commits\":[]}' | '$SCRIPT' conflit robot"
  [ "$output" = humain ]
}

@test "conflit : commit sans auteur, humain" {
  run bash -c "echo '{\"mergeable\":\"CONFLICTING\",\"commits\":[{\"authors\":[]}]}' | '$SCRIPT' conflit robot"
  [ "$output" = humain ]
}

@test "usage : commande inconnue refusée" {
  run "$SCRIPT" bidule
  [ "$status" -eq 2 ]
}

# ---------------------------------------------------------------------------
# outils : versions d'outils (outils.json d'arduino-steami-lib) et carte
# (boards/steami.json), écrites dans une copie des vrais fichiers du dépôt,
# suivie par git pour vérifier ce qui change.

VRAIE_RACINE="$BATS_TEST_DIRNAME/.."

# depot : copie du Dockerfile, de amorcage/platformio.ini et de la carte dans
# un dépôt git temporaire ($DEPOT), tout committé.
depot() {
  DEPOT="$BATS_TEST_TMPDIR/depot"
  mkdir -p "$DEPOT/.devcontainer/source/amorcage" "$DEPOT/.devcontainer/source/boards"
  cp "$VRAIE_RACINE/.devcontainer/source/Dockerfile" "$DEPOT/.devcontainer/source/Dockerfile"
  cp "$VRAIE_RACINE/.devcontainer/source/amorcage/platformio.ini" "$DEPOT/.devcontainer/source/amorcage/platformio.ini"
  cp "$VRAIE_RACINE/.devcontainer/source/boards/steami.json" "$DEPOT/.devcontainer/source/boards/steami.json"
  git -C "$DEPOT" init -q
  git -C "$DEPOT" add -A
  git -C "$DEPOT" -c user.name=t -c user.email=t@example.invalid commit -qm initial
  DOCKERFILE="$DEPOT/.devcontainer/source/Dockerfile"
  INI="$DEPOT/.devcontainer/source/amorcage/platformio.ini"
  CARTE="$DEPOT/.devcontainer/source/boards/steami.json"
}

# outils_json <pio> <ststm32> <framework> <ble> : un outils.json complet, avec
# les deux clés que le devcontainer n'utilise pas.
outils_json() {
  OUTILS="$BATS_TEST_TMPDIR/outils.json"
  cat > "$OUTILS" <<EOT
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

carte_json() {
  NOUVELLE_CARTE="$BATS_TEST_TMPDIR/carte.json"
  jq '.build.extra_flags = "-DSTEAMI_TEST"' "$CARTE" > "$NOUVELLE_CARTE"
}

inchange() {
  git -C "$DEPOT" diff --quiet
  [ -z "$(git -C "$DEPOT" status --porcelain)" ]
}

@test "outils écrit STEAMI_PIO et STEAMI_BLE" {
  depot
  grep -qx 'ARG STEAMI_PIO=6.1.19' "$DOCKERFILE"
  grep -qx 'ARG STEAMI_BLE=1.5.0' "$DOCKERFILE"
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  run "$SCRIPT" outils "$OUTILS" - "$DEPOT"
  [ "$status" -eq 0 ]
  grep -qx 'ARG STEAMI_PIO=6.1.20' "$DOCKERFILE"
  grep -qx 'ARG STEAMI_BLE=1.5.1' "$DOCKERFILE"
  [ "$(grep -c '^ARG STEAMI_PIO=' "$DOCKERFILE")" -eq 1 ]
  [ "$(grep -c '^ARG STEAMI_BLE=' "$DOCKERFILE")" -eq 1 ]
}

@test "outils réécrit amorcage" {
  depot
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  run "$SCRIPT" outils "$OUTILS" - "$DEPOT"
  [ "$status" -eq 0 ]
  grep -qx 'platform = ststm32@20.0.1' "$INI"
  grep -qx 'platform_packages = platformio/framework-arduinoststm32@4.30101.0' "$INI"
  # Seules ces deux lignes changent dans platformio.ini.
  [ "$(git -C "$DEPOT" diff -U0 -- .devcontainer/source/amorcage/platformio.ini | grep -c '^[-+][^-+]')" -eq 4 ]
}

@test "outils : n'écrit que les quatre lignes, et liste les versions changées" {
  depot
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  run --separate-stderr "$SCRIPT" outils "$OUTILS" - "$DEPOT"
  [ "$status" -eq 0 ]
  [ "$(git -C "$DEPOT" diff --name-only | LC_ALL=C sort | paste -sd' ')" = ".devcontainer/source/Dockerfile .devcontainer/source/amorcage/platformio.ini" ]
  [ "$(git -C "$DEPOT" diff -U0 | grep -c '^[-+][^-+]')" -eq 8 ]
  [ "$output" = "$(printf '%s\n' \
    '- `platformio-core` : 6.1.19 → 6.1.20' \
    '- `ststm32` : 20.0.0 → 20.0.1' \
    '- `framework-arduinoststm32` : 4.30100.0 → 4.30101.0' \
    '- `STM32duinoBLE` : 1.5.0 → 1.5.1')" ]
}

@test "outils : versions identiques, rien ne change et rien n'est listé" {
  depot
  outils_json 6.1.19 20.0.0 4.30100.0 1.5.0
  run --separate-stderr "$SCRIPT" outils "$OUTILS" - "$DEPOT"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  inchange
}

@test "outils : une seule version changée, une seule ligne" {
  depot
  outils_json 6.1.19 20.0.0 4.30100.0 1.5.1
  run --separate-stderr "$SCRIPT" outils "$OUTILS" - "$DEPOT"
  [ "$status" -eq 0 ]
  [ "$output" = '- `STM32duinoBLE` : 1.5.0 → 1.5.1' ]
  [ "$(git -C "$DEPOT" diff --name-only)" = ".devcontainer/source/Dockerfile" ]
}

@test "outils copie la carte" {
  depot
  carte_json
  if cmp -s "$NOUVELLE_CARTE" "$CARTE"; then return 1; fi
  outils_json 6.1.19 20.0.0 4.30100.0 1.5.0
  run "$SCRIPT" outils "$OUTILS" "$NOUVELLE_CARTE" "$DEPOT"
  [ "$status" -eq 0 ]
  cmp "$NOUVELLE_CARTE" "$CARTE"
  [ "$(git -C "$DEPOT" diff --name-only)" = ".devcontainer/source/boards/steami.json" ]
}

@test "outils : carte seule (outils.json absent au tag), copiée sans toucher aux versions" {
  depot
  carte_json
  run "$SCRIPT" outils - "$NOUVELLE_CARTE" "$DEPOT"
  [ "$status" -eq 0 ]
  cmp "$NOUVELLE_CARTE" "$CARTE"
  [ "$(git -C "$DEPOT" diff --name-only)" = ".devcontainer/source/boards/steami.json" ]
}

@test "outils absent ne change rien" {
  depot
  run --separate-stderr "$SCRIPT" outils - - "$DEPOT"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  inchange
}

@test "outils invalide échoue sans rien écrire" {
  depot
  carte_json
  # Clé manquante.
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  jq 'del(.STM32duinoBLE)' "$OUTILS" > "$BATS_TEST_TMPDIR/sans-ble.json"
  run "$SCRIPT" outils "$BATS_TEST_TMPDIR/sans-ble.json" "$NOUVELLE_CARTE" "$DEPOT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"STM32duinoBLE"* ]]
  inchange
  # Plage au lieu d'une version exacte.
  outils_json '^6.1.19' 20.0.1 4.30101.0 1.5.1
  run "$SCRIPT" outils "$OUTILS" "$NOUVELLE_CARTE" "$DEPOT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"platformio-core"* ]]
  inchange
  # Autres formes refusées : nombre, préfixe v, deux composantes, vide.
  for mauvaise in '6' 'v6.1.19' '6.1' '' '6.1.19 '; do
    outils_json 6.1.20 "$mauvaise" 4.30101.0 1.5.1
    run "$SCRIPT" outils "$OUTILS" - "$DEPOT"
    [ "$status" -ne 0 ]
    inchange
  done
  jq '.["framework-arduinoststm32"] = 4' "$OUTILS" > "$BATS_TEST_TMPDIR/nombre.json"
  run "$SCRIPT" outils "$BATS_TEST_TMPDIR/nombre.json" - "$DEPOT"
  [ "$status" -ne 0 ]
  inchange
  # Pas du JSON.
  echo 'pas du json' > "$BATS_TEST_TMPDIR/casse.json"
  run "$SCRIPT" outils "$BATS_TEST_TMPDIR/casse.json" - "$DEPOT"
  [ "$status" -ne 0 ]
  inchange
  # Fichier introuvable.
  run "$SCRIPT" outils "$BATS_TEST_TMPDIR/absent.json" - "$DEPOT"
  [ "$status" -ne 0 ]
  inchange
}

@test "outils : carte invalide, échec sans rien écrire (pas même les versions)" {
  depot
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  echo '{ pas du json' > "$BATS_TEST_TMPDIR/carte.json"
  run "$SCRIPT" outils "$OUTILS" "$BATS_TEST_TMPDIR/carte.json" "$DEPOT"
  [ "$status" -ne 0 ]
  inchange
  : > "$BATS_TEST_TMPDIR/vide.json"
  run "$SCRIPT" outils "$OUTILS" "$BATS_TEST_TMPDIR/vide.json" "$DEPOT"
  [ "$status" -ne 0 ]
  inchange
  run "$SCRIPT" outils "$OUTILS" "$BATS_TEST_TMPDIR/absente.json" "$DEPOT"
  [ "$status" -ne 0 ]
  inchange
}

@test "ARG absent ou en double échoue" {
  depot
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  for cas in 'absent:^ARG STEAMI_PIO=' 'double:^ARG STEAMI_BLE=' \
             'absent:^platform = ststm32@' 'double:^platform_packages = platformio/framework-arduinoststm32@'; do
    git -C "$DEPOT" checkout -q -- .
    motif=${cas#*:}
    case "$motif" in *ARG*) f=$DOCKERFILE ;; *) f=$INI ;; esac
    if [ "${cas%%:*}" = absent ]; then
      sed -i "\\|$motif|d" "$f"
    else
      sed -i "\\|$motif|p" "$f"
    fi
    cp "$f" "$BATS_TEST_TMPDIR/avant"
    run "$SCRIPT" outils "$OUTILS" - "$DEPOT"
    [ "$status" -eq 2 ]
    cmp "$BATS_TEST_TMPDIR/avant" "$f"
    # L'autre fichier n'a pas été écrit non plus.
    [ "$(git -C "$DEPOT" diff --name-only)" = "${f#"$DEPOT"/}" ]
  done
}

@test "outils ne touche pas DAPLink" {
  depot
  grep '^ARG STEAMI_DAPLINK_' "$DOCKERFILE" > "$BATS_TEST_TMPDIR/daplink-avant"
  [ "$(wc -l < "$BATS_TEST_TMPDIR/daplink-avant")" -eq 2 ]
  carte_json
  outils_json 6.1.20 20.0.1 4.30101.0 1.5.1
  run "$SCRIPT" outils "$OUTILS" "$NOUVELLE_CARTE" "$DEPOT"
  [ "$status" -eq 0 ]
  grep '^ARG STEAMI_DAPLINK_' "$DOCKERFILE" | cmp - "$BATS_TEST_TMPDIR/daplink-avant"
  # « ! grep » ne fait pas échouer un test bats : test explicite.
  if git -C "$DEPOT" diff -U0 | grep -q 'DAPLINK'; then return 1; fi
  # STEAMI_PAQUET non plus : c'est le workflow qui l'écrit.
  if git -C "$DEPOT" diff -U0 | grep -q 'STEAMI_PAQUET'; then return 1; fi
}

@test "outils : usage incomplet refusé (sortie 2)" {
  depot
  run "$SCRIPT" outils - -
  [ "$status" -eq 2 ]
  run "$SCRIPT" outils - - "$BATS_TEST_TMPDIR/pas-un-depot"
  [ "$status" -eq 2 ]
}

# ---------------------------------------------------------------------------
# telecharger : un fichier d'arduino-steami-lib à un tag, par l'API GitHub
# (faux gh). 404 → « - » (fichier absent à ce tag) ; autre erreur → échec.

faux_gh() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/gh" <<'GH'
#!/bin/bash
printf '%s\n' "$*" >> "$GH_JOURNAL"
case "$FAUX_GH" in
  ok) printf '%s' '{"a": 1}' | base64 ;;
  absent)
    echo '{"message":"Not Found","status":"404"}'
    echo 'gh: Not Found (HTTP 404)' >&2
    exit 1 ;;
  panne)
    echo '{"message":"Server Error","status":"502"}'
    echo 'gh: Server Error (HTTP 502)' >&2
    exit 1 ;;
esac
GH
  chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  export GH_JOURNAL="$BATS_TEST_TMPDIR/gh.log"
}

@test "telecharger : fichier présent au tag, écrit et chemin affiché" {
  faux_gh
  FAUX_GH=ok PATH="$BATS_TEST_TMPDIR/bin:$PATH" run --separate-stderr \
    "$SCRIPT" telecharger outils.json v0.51.0 "$BATS_TEST_TMPDIR/outils.json"
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/outils.json" ]
  [ "$(cat "$BATS_TEST_TMPDIR/outils.json")" = '{"a": 1}' ]
  grep -qF 'api repos/steamicc/arduino-steami-lib/contents/outils.json?ref=v0.51.0 --jq .content' "$GH_JOURNAL"
}

@test "telecharger : absent au tag (404), « - » et rien d'écrit" {
  faux_gh
  FAUX_GH=absent PATH="$BATS_TEST_TMPDIR/bin:$PATH" run --separate-stderr \
    "$SCRIPT" telecharger boards/steami.json v0.50.1 "$BATS_TEST_TMPDIR/carte.json"
  [ "$status" -eq 0 ]
  [ "$output" = "-" ]
  [ ! -e "$BATS_TEST_TMPDIR/carte.json" ]
}

@test "telecharger : autre erreur de l'API, échec" {
  faux_gh
  FAUX_GH=panne PATH="$BATS_TEST_TMPDIR/bin:$PATH" run --separate-stderr \
    "$SCRIPT" telecharger outils.json v0.51.0 "$BATS_TEST_TMPDIR/outils.json"
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  [[ "$stderr" == *"HTTP 502"* ]]
  [ ! -s "$BATS_TEST_TMPDIR/outils.json" ]
}

@test "telecharger : tag hors format refusé (sortie 2)" {
  faux_gh
  FAUX_GH=ok PATH="$BATS_TEST_TMPDIR/bin:$PATH" run \
    "$SCRIPT" telecharger outils.json 'main' "$BATS_TEST_TMPDIR/outils.json"
  [ "$status" -eq 2 ]
  [ ! -e "$GH_JOURNAL" ]
}

# ---------------------------------------------------------------------------
# Le workflow : outils et carte au tag, dans le même commit que l'ARG ;
# plus de comparaison de carte ni de coupure de la fusion automatique.

WORKFLOW="$BATS_TEST_DIRNAME/../.github/workflows/suivre-paquet.yml"

# etape_wf <nom> : le bloc d'une étape du workflow.
etape_wf() {
  awk -v nom="      - name: $1" '$0 == nom { dedans = 1; print; next }
       dedans && /^      - / { exit }
       dedans { print }' "$WORKFLOW"
}

@test "workflow : outils.json et la carte lus dans la lib au tag, écrits avant le commit" {
  bloc=$(etape_wf "Crée la branche et met à jour l'ARG")
  [ -n "$bloc" ]
  grep -qF 'suivre-paquet.sh telecharger outils.json "$DERNIERE"' <<<"$bloc"
  grep -qF 'suivre-paquet.sh telecharger boards/steami.json "$DERNIERE"' <<<"$bloc"
  grep -qF 'suivre-paquet.sh outils "$outils" "$carte" .' <<<"$bloc"
  # L'écriture des outils précède le commit, et les fichiers touchés sont ajoutés.
  ligne_outils=$(grep -nF 'suivre-paquet.sh outils ' <<<"$bloc" | cut -d: -f1)
  ligne_commit=$(grep -nF 'git commit' <<<"$bloc" | cut -d: -f1)
  [ "$ligne_outils" -lt "$ligne_commit" ]
  grep -qF '.devcontainer/source/amorcage/platformio.ini' <<<"$bloc"
  grep -qF '.devcontainer/source/boards/steami.json' <<<"$bloc"
}

@test "workflow : plus de comparaison de carte ni de coupure de la fusion automatique" {
  for motif in 'BOARDS' 'boards=' 'outputs.boards' 'Fusion automatique désactivée' 'fusion automatique non activée'; do
    if grep -qF "$motif" "$WORKFLOW"; then
      echo "Le workflow contient encore « $motif »."
      return 1
    fi
  done
  bloc=$(etape_wf "Active la fusion automatique")
  [ -n "$bloc" ]
  if grep -q 'exit 0' <<<"$bloc"; then return 1; fi
}

@test "workflow : le corps de PR cite les versions d'outils et le diff de la carte" {
  bloc=$(etape_wf "Ouvre la PR")
  [ -n "$bloc" ]
  grep -qF 'pour information' <<<"$bloc"
  grep -qF 'outils.json' <<<"$bloc"
}
