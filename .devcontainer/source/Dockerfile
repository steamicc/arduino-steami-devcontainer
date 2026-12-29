# Image du Codespace Arduino STeaMi : PlatformIO, toolchain STM32 et drivers
# sont installés ici, à la construction, pour que compiler ne demande aucun
# accès réseau. Contexte de construction : .devcontainer/source/ (en local,
# en CI et à la publication) ; tous les COPY sont relatifs à ce dossier.
#
# Chaque version est figée à l'exacte : changer une version, c'est publier une
# nouvelle image. Les versions des outils (STEAMI_PIO, STEAMI_BLE, et ststm32 /
# framework-arduinoststm32 dans amorcage/platformio.ini) viennent d'outils.json
# d'arduino-steami-lib, au tag du paquet : le workflow suivre-paquet.yml les
# réécrit avec STEAMI_PAQUET.
#
# amd64 seulement (architecture de Codespaces).

# Page « Téléverser » (flasher/) : construite à part, pour que l'image ne
# contienne ni Node ni node_modules. Ses dépendances (le paquet commun
# @steamicc/board-connection, DAP.js) sont figées par package-lock.json, que
# Dependabot met à jour. Image node:26-bookworm-slim, épinglée par digest.
FROM node@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214 AS page
WORKDIR /page
COPY flasher/package.json flasher/package-lock.json ./
RUN npm ci --ignore-scripts --no-audit --no-fund
COPY flasher ./
RUN npm run build

# Image de base des devcontainers Python 3.15 (Debian bookworm), étiquette
# 3.15-bookworm (version d'image 3.3.4, Python 3.15.2), épinglée sur le digest
# de l'index multi-architecture. Elle fournit l'utilisateur vscode (uid 1000),
# git, curl et sudo. Digest seul, sans le tag devant : la CLI devcontainer ne
# sait pas lire la forme `tag@sha256:...`.
FROM mcr.microsoft.com/devcontainers/python@sha256:b8311f1315c58c26a06e05fb44fe3f649e1df1ecceb86646d8b9f6a95c94ad07

# Rattache le paquet publié sur ghcr.io au dépôt de l'image.
LABEL org.opencontainers.image.source="https://github.com/steamicc/arduino-steami-devcontainer" \
      org.opencontainers.image.description="Environnement Arduino STeaMi : PlatformIO, toolchain STM32 et paquet Arduino STeaMi"

# Refuse tout de suite une autre architecture plutôt que d'échouer au milieu.
RUN [ "$(dpkg --print-architecture)" = amd64 ] \
    || { echo "Image amd64 seulement" >&2; exit 1; }

# Version de Python (majeure.mineure) de l'image de base, celle de python3 et
# du venv de PlatformIO (une seule source : le smoke-test la relit). Un nouveau
# digest qui changerait de version mineure échoue ici. Le python3 de Debian
# (/usr/bin/python3, tiré par mercurial et rsync dans l'image de base) reste
# présent, mais rien de l'image ne s'en sert : /usr/local/bin passe avant.
ARG STEAMI_PYTHON=3.15
RUN [ "$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')" = "$STEAMI_PYTHON" ] \
    || { echo "Python $STEAMI_PYTHON attendu, obtenu : $(python3 --version)" >&2; exit 1; }

# PlatformIO Core (version : STEAMI_PIO), dans son propre environnement
# virtuel, avec un lien dans /usr/local/bin (le /etc/profile de Debian remet
# PATH à zéro dans les shells de connexion). Pas de télémétrie, pas de
# vérification de version.
ENV PLATFORMIO_CORE_DIR=/opt/platformio \
    PLATFORMIO_SETTING_ENABLE_TELEMETRY=No \
    PLATFORMIO_SETTING_CHECK_PLATFORMIO_INTERVAL=36500

# /opt/steami et /opt/platformio appartiennent à vscode dès leur création, et
# tout ce qu'on y écrit l'est par vscode (USER vscode) : un chown -R après coup
# réécrirait dans une couche à part ~2 Go de fichiers, et chaque Codespace
# les télécharge deux fois. PlatformIO écrit <croquis>.ino.cpp dans le dossier
# de l'exemple, et git refuse un dépôt qui appartient à un autre utilisateur.
RUN set -eu; \
    mkdir -p /opt/steami /opt/platformio; \
    chown vscode:vscode /opt/steami /opt/platformio; \
    ln -s /opt/steami/venv/bin/pio /usr/local/bin/pio
USER vscode
# Version de PlatformIO Core (une seule source : le smoke-test la relit, le
# workflow suivre-paquet.yml la réécrit).
ARG STEAMI_PIO=6.1.19
RUN set -eu; \
    python -m venv /opt/steami/venv; \
    /opt/steami/venv/bin/pip install --no-cache-dir "platformio==${STEAMI_PIO}"; \
    [ "$(pio --version)" = "PlatformIO Core, version ${STEAMI_PIO}" ]

# Drivers : le paquet Arduino « STeaMi » (steamicc/arduino-steami), le même que
# celui de l'Arduino IDE, au tag fixé par STEAMI_PAQUET (une seule source de
# vérité : le workflow suivre-paquet.yml lit et met à jour cette ligne).
ARG STEAMI_PAQUET=v0.108.8
RUN git clone --depth 1 --branch "$STEAMI_PAQUET" \
      https://github.com/steamicc/arduino-steami.git /opt/steami/libs/STeaMi \
    && [ "$(git -C /opt/steami/libs/STeaMi describe --tags)" = "$STEAMI_PAQUET" ] \
    && grep -qx "version=${STEAMI_PAQUET#v}" /opt/steami/libs/STeaMi/library.properties

# Définition de la carte : absente du paquet, copiée dans le dépôt de l'image
# depuis boards/steami.json d'arduino-steami-lib, au tag du paquet (le workflow
# suivre-paquet.yml la recopie avec STEAMI_PAQUET, voir CONTRIBUTING.md).
COPY --chown=vscode:vscode boards /opt/steami/boards

# Bibliothèque tierce : STM32duinoBLE, que le paquet déclare (depends) et dont
# les exemples BLE ont besoin, à la version de STEAMI_BLE (une seule source : le
# smoke-test la relit, le workflow suivre-paquet.yml la réécrit).
ARG STEAMI_BLE=1.5.0
RUN mkdir -p /opt/steami/libs \
    && pio pkg install --storage-dir /opt/steami/libs -l "stm32duino/STM32duinoBLE@${STEAMI_BLE}"

# Compilation d'amorçage : télécharge la plateforme, le framework et la
# toolchain dans /opt/platformio, puis exporte le c_cpp_properties.json brut
# généré par PlatformIO avant de jeter le projet temporaire.
COPY --chown=vscode:vscode amorcage /tmp/amorcage
RUN set -eu; \
    cd /tmp/amorcage; \
    pio run -e steami; \
    pio project init --ide vscode --silent; \
    cp .vscode/c_cpp_properties.json /opt/steami/c_cpp_properties.raw.json; \
    cd /; \
    rm -rf /tmp/amorcage
USER root

# bats : lance les tests des commandes (tests/commandes.bats) dans l'image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends bats \
    && rm -rf /var/lib/apt/lists/*

# Commandes pour les élèves : steami-commun.sh (fonctions partagées) dans
# /usr/local/lib/steami/, les commandes dans /usr/local/bin. Placé après les
# couches lourdes pour que modifier une commande ne les reconstruise pas.
COPY steami-commun.sh /usr/local/lib/steami/steami-commun.sh
COPY steami_serveur.py /usr/local/lib/steami/steami_serveur.py
COPY steami_intellisense.py /usr/local/lib/steami/steami_intellisense.py
COPY steami-exemples steami-compiler steami-copier steami-sauver steami-serveur steami-televerser steami-intellisense /usr/local/bin/

# Configuration IntelliSense C/C++ (ms-vscode.cpptools) pré-générée pour la
# carte STeaMi : inclut Arduino.h, STM32duino, STeaMi et STM32duinoBLE hors ligne.
RUN set -eu; \
    python3 /usr/local/lib/steami/steami_intellisense.py \
      --source /opt/steami/c_cpp_properties.raw.json \
      --sortie /opt/steami/c_cpp_properties.json; \
    rm -f /opt/steami/c_cpp_properties.raw.json; \
    chown vscode:vscode /opt/steami/c_cpp_properties.json

# Page « Téléverser » (WebUSB + console série), servie par steami-serveur.
COPY --from=page --chown=vscode:vscode /page/dist /opt/steami/flasher

# Firmware DAPLink de la STeaMi, embarqué pour que la page propose la mise à jour
# sans réseau : release et SHA256 fixés ici (le smoke-test les relit).
ARG STEAMI_DAPLINK_RELEASE=2026-12-25.6
ARG STEAMI_DAPLINK_SHA256=d87764a4cf92af2b02bc70dbb2663f834e463aaaee09030e946e1f6ebf78f956
RUN mkdir -p /opt/steami/flasher/daplink \
    && curl -fsSL -o /opt/steami/flasher/daplink/firmware.bin \
      "https://github.com/steamicc/DAPLink/releases/download/${STEAMI_DAPLINK_RELEASE}/stm32f103xb_steami32_if_crc.bin" \
    && echo "${STEAMI_DAPLINK_SHA256}  /opt/steami/flasher/daplink/firmware.bin" | sha256sum -c - \
    && printf '{"release": "%s", "numero": %s, "date": %s, "taille": %s, "sha256": "%s"}\n' \
      "$STEAMI_DAPLINK_RELEASE" "${STEAMI_DAPLINK_RELEASE##*.}" \
      "$(printf '%s' "${STEAMI_DAPLINK_RELEASE%.*}" | tr -d '-')" \
      "$(stat -c %s /opt/steami/flasher/daplink/firmware.bin)" "$STEAMI_DAPLINK_SHA256" \
      > /opt/steami/flasher/daplink/firmware.json \
    && chown -R vscode:vscode /opt/steami/flasher/daplink

# Message d'accueil du premier terminal : l'image de base le lit à cet endroit.
COPY first-run-notice.txt /usr/local/etc/vscode-dev-containers/first-run-notice.txt

# zsh (avec oh-my-zsh, déjà installé dans l'image de base) est le shell de
# vscode. Historique conservé : steami-historique.sh est lu par zsh (zshenv, donc
# avant oh-my-zsh) et par bash (bash.bashrc, lu aussi par les shells de connexion
# via /etc/profile). Complétion des commandes steami-* installée pour zsh et bash.
COPY steami-historique.sh /usr/local/lib/steami/steami-historique.sh
COPY steami-completion.zsh /usr/local/lib/steami/steami-completion.zsh
COPY steami-completion.bash /usr/local/lib/steami/steami-completion.bash
COPY _steami /usr/local/share/zsh/site-functions/_steami
RUN set -eu; \
    chsh -s /usr/bin/zsh vscode; \
    chmod 644 /usr/local/share/zsh/site-functions/_steami; \
    rm -f /home/vscode/.zcompdump*; \
    printf '%s\n' '[ -r /usr/local/lib/steami/steami-historique.sh ] && . /usr/local/lib/steami/steami-historique.sh' \
      | tee -a /etc/zsh/zshenv /etc/bash.bashrc >/dev/null; \
    printf '%s\n' '[ -r /usr/local/lib/steami/steami-completion.zsh ] && . /usr/local/lib/steami/steami-completion.zsh' \
      >> /etc/zsh/zshrc; \
    printf '%s\n' '[ -r /usr/local/lib/steami/steami-completion.bash ] && . /usr/local/lib/steami/steami-completion.bash' \
      >> /etc/bash.bashrc
