#!/usr/bin/env bats
# Tests de la commande steami-intellisense.
# Lancer : bats tests/intellisense.bats

bats_require_minimum_version 1.5.0

setup() {
  export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.org
  export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.org
  SRC="$BATS_TEST_DIRNAME/../.devcontainer/source"
  export PATH="$SRC:$PATH"
  TMP="$(mktemp -d)"
  export STEAMI_CPP_PROPERTIES="$TMP/modele.json"
  cat > "$STEAMI_CPP_PROPERTIES" <<'JSON'
{
  "configurations": [
    {
      "name": "STeaMi",
      "includePath": ["${workspaceFolder}/src"]
    }
  ],
  "version": 4
}
JSON
  DEPOT="$TMP/depot"
  mkdir -p "$DEPOT/src"
  echo '[env:steami]' > "$DEPOT/platformio.ini"
  echo 'void setup(){}' > "$DEPOT/src/main.cpp"
  git -C "$DEPOT" init -q
  git -C "$DEPOT" add -A
  git -C "$DEPOT" commit -q -m init
  cd "$DEPOT" || return 1
}

teardown() {
  cd /
  rm -rf "$TMP"
}

@test "installe_modele_et_ignore_dans_git_exclude" {
  run steami-intellisense
  [ "$status" -eq 0 ]
  cmp -s "$STEAMI_CPP_PROPERTIES" .vscode/c_cpp_properties.json
  # git status reste propre (ignoré via .git/info/exclude)
  [ -z "$(git status --porcelain)" ]
  grep -qxF ".vscode/c_cpp_properties.json" .git/info/exclude
}

@test "n_ajoute_pas_a_info_exclude_si_deja_dans_gitignore" {
  printf '.vscode/c_cpp_properties.json\n' > .gitignore
  git add .gitignore
  git commit -q -m gitignore
  run steami-intellisense
  [ "$status" -eq 0 ]
  cmp -s "$STEAMI_CPP_PROPERTIES" .vscode/c_cpp_properties.json
  run ! grep -qxF ".vscode/c_cpp_properties.json" .git/info/exclude 2>/dev/null
  [ -z "$(git status --porcelain)" ]
}

@test "met_a_jour_un_fichier_gere_par_steami" {
  steami-intellisense
  printf '{"configurations": [{"name": "STeaMi", "includePath": ["/nouveau"]}], "version": 4}\n' > "$STEAMI_CPP_PROPERTIES"
  run steami-intellisense
  [ "$status" -eq 0 ]
  cmp -s "$STEAMI_CPP_PROPERTIES" .vscode/c_cpp_properties.json
}

@test "respecte_une_configuration_personnalisee" {
  mkdir -p .vscode
  printf '{"configurations": [{"name": "Perso"}], "version": 4}\n' > .vscode/c_cpp_properties.json
  run steami-intellisense
  [ "$status" -eq 0 ]
  grep -q '"Perso"' .vscode/c_cpp_properties.json
}

@test "fonctionne_depuis_src" {
  cd src
  run steami-intellisense
  [ "$status" -eq 0 ]
  cmp -s "$STEAMI_CPP_PROPERTIES" "$DEPOT/.vscode/c_cpp_properties.json"
  [ ! -e "$DEPOT/src/.vscode" ]
}

@test "ne_fait_rien_hors_projet_platformio" {
  mkdir -p "$TMP/sans_pio"
  cd "$TMP/sans_pio"
  run steami-intellisense
  [ "$status" -eq 0 ]
  [ ! -e .vscode ]
}

@test "aide" {
  run steami-intellisense -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage : steami-intellisense"* ]]
}
