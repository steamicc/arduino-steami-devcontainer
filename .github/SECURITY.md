# Politique de sécurité

## Versions prises en charge

| Version | Prise en charge |
| --- | --- |
| dernière image publiée | Oui |
| images plus anciennes | Non |

Seule la dernière image publiée, `ghcr.io/steamicc/arduino-steami-devcontainer:AAAA.MM.N` (tag `devcontainer-AAAA.MM.N` de ce dépôt), reçoit les correctifs de sécurité. Une image publiée n'est jamais republiée ni écrasée : un correctif sort dans une nouvelle version (voir « Publier une nouvelle image » dans [CONTRIBUTING.md](https://github.com/steamicc/arduino-steami-devcontainer/blob/main/CONTRIBUTING.md)). Les dépôts d'élèves déjà créés gardent l'image qu'ils citent dans `.devcontainer/devcontainer.json` : pour profiter d'un correctif, y mettre la nouvelle version.

## Signaler une vulnérabilité

Toute vulnérabilité découverte dans ce projet est à signaler de manière responsable.

**Ne pas ouvrir d'issue publique.**

Utiliser plutôt l'un des moyens suivants :

1. **Avis de sécurité GitHub** (à privilégier) : le bouton [Report a vulnerability](https://github.com/steamicc/arduino-steami-devcontainer/security/advisories/new) de l'onglet Security de ce dépôt.
2. **Courriel** : écrire aux mainteneurs, à [sebastien.nedjar@univ-amu.fr](mailto:sebastien.nedjar@univ-amu.fr).

Indiquer si possible :

* une description de la vulnérabilité ;
* les étapes pour la reproduire, ou une preuve de concept ;
* la ou les versions de l'image concernées ;
* l'impact possible.

## Réponse

Un accusé de réception est envoyé sous **7 jours** ; un correctif ou une mesure d'atténuation est visé sous **30 jours**, selon la gravité.

## Périmètre

Cette politique couvre ce que ce dépôt fabrique et publie : l'image (`.devcontainer/source/`), les commandes `steami-*`, le serveur et la page « Téléverser » (`flasher/`), les configurations `devcontainer.json` distribuées et les workflows du dépôt. Elle ne couvre **pas** :

* l'image de base, PlatformIO, la toolchain, le core STM32 et STM32duinoBLE (à signaler en amont, à leurs mainteneurs) ;
* le paquet Arduino STeaMi embarqué ([steamicc/arduino-steami-lib](https://github.com/steamicc/arduino-steami-lib/security), qui a sa propre politique) ;
* le firmware DAPLink embarqué ([steamicc/DAPLink](https://github.com/steamicc/DAPLink)) : une vulnérabilité de ce firmware s'envoie au contact ci-dessus, pas dans une issue publique ;
* GitHub Codespaces lui-même et le matériel de la carte STeaMi ;
* les autres dépendances tierces (paquets npm, Python, extensions VS Code : à signaler en amont, à leurs mainteneurs).

## Sécurité automatisée

Ce dépôt active la fonction de sécurité GitHub suivante :

* **alertes Dependabot**, pour détecter les dépendances vulnérables.
