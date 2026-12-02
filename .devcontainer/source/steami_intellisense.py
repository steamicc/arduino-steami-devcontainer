#!/usr/bin/env python3
"""Prépare /opt/steami/c_cpp_properties.json à partir de PlatformIO.

PlatformIO génère .vscode/c_cpp_properties.json dans le projet d'amorçage
(/tmp/amorcage) avec les chemins, macros et compilateur exacts de la carte
STeaMi. Ce script :
  - remplace le chemin d'amorçage par ${workspaceFolder} ;
  - ajoute les dossiers d'en-têtes de toutes les bibliothèques installées
    (/opt/steami/libs) et du core STM32duino (Wire, SPI, etc.), car le projet
    d'amorçage n'inclut que Arduino.h ;
  - force Arduino.h dans forcedInclude pour que les croquis .ino copiés par
    steami-copier n'aient aucun faux soulignement rouge ;
  - fixe le nom de configuration « STeaMi » et intelliSenseMode « linux-gcc-arm ».
"""

from __future__ import annotations

import argparse
import json
import shlex
import sys
from pathlib import Path


def _dedoublonner(elements: list[str]) -> list[str]:
    vus: set[str] = set()
    resultat: list[str] = []
    for item in elements:
        if item and item not in vus:
            vus.add(item)
            resultat.append(item)
    return resultat


def _remplacer_amorcage(chemin: str, amorcage: str) -> str:
    prefixe = amorcage.rstrip("/")
    if chemin == prefixe:
        return "${workspaceFolder}"
    if chemin.startswith(prefixe + "/"):
        return "${workspaceFolder}" + chemin[len(prefixe) :]
    return chemin


def _chemins_bibliotheques(dossier_libs: Path) -> list[str]:
    """Retourne les dossiers d'en-têtes des bibliothèques de /opt/steami/libs."""
    chemins: list[str] = []
    if not dossier_libs.is_dir():
        return chemins
    for entree in sorted(dossier_libs.iterdir()):
        if not entree.is_dir():
            continue
        src = entree / "src"
        if src.is_dir():
            chemins.append(str(src))
        else:
            chemins.append(str(entree))
    return chemins


def _chemins_framework_libs(dossier_framework: Path) -> list[str]:
    """Retourne les dossiers d'en-têtes des bibliothèques intégrées au core."""
    chemins: list[str] = []
    libs_dir = dossier_framework / "libraries"
    if not libs_dir.is_dir():
        return chemins
    for entree in sorted(libs_dir.iterdir()):
        if not entree.is_dir():
            continue
        ajoute = False
        for sous in ("src", "inc"):
            candidat = entree / sous
            if candidat.is_dir():
                chemins.append(str(candidat))
                ajoute = True
        if not ajoute:
            chemins.append(str(entree))
    return chemins


def transformer_configuration(
    brut: dict,
    *,
    amorcage: str,
    dossier_libs: Path,
    dossier_framework: Path,
    verifier_chemins: bool = True,
) -> dict:
    """Normalise le JSON c_cpp_properties.json produit par PlatformIO."""
    configs = brut.get("configurations")
    if not isinstance(configs, list) or not configs:
        raise ValueError("c_cpp_properties.json source sans configurations")
    cfg = dict(configs[0])

    compiler_path = cfg.get("compilerPath")
    if not isinstance(compiler_path, str) or not compiler_path.strip():
        raise ValueError("compilerPath absent de c_cpp_properties.json")
    if verifier_chemins:
        binaire = Path(shlex.split(compiler_path)[0])
        if not binaire.is_file():
            raise ValueError(f"compilerPath introuvable : {binaire}")

    arduino_h = dossier_framework / "cores" / "arduino" / "Arduino.h"
    if verifier_chemins and not arduino_h.is_file():
        raise ValueError(f"Arduino.h introuvable : {arduino_h}")

    chemins_extra = _chemins_bibliotheques(dossier_libs) + _chemins_framework_libs(
        dossier_framework
    )

    include_brut = [
        _remplacer_amorcage(str(p), amorcage) for p in cfg.get("includePath", [])
    ]
    if verifier_chemins:
        # PlatformIO peut émettre des -I optionnels absents pour une famille MCU donnée.
        include_brut = [
            p
            for p in include_brut
            if p.startswith("${workspaceFolder}") or Path(p).exists()
        ]
    include_path = _dedoublonner(
        ["${workspaceFolder}/src", "${workspaceFolder}/include"]
        + include_brut
        + chemins_extra
    )

    browse = dict(cfg.get("browse") or {})
    browse_brut = [
        _remplacer_amorcage(str(p), amorcage) for p in browse.get("path", [])
    ]
    if verifier_chemins:
        browse_brut = [
            p
            for p in browse_brut
            if p.startswith("${workspaceFolder}") or Path(p).exists()
        ]
    browse["path"] = _dedoublonner(
        ["${workspaceFolder}/src", "${workspaceFolder}/include"]
        + browse_brut
        + include_path
    )
    browse.setdefault("limitSymbolsToIncludedHeaders", True)

    forced_include = _dedoublonner(
        [str(p) for p in cfg.get("forcedInclude", [])] + [str(arduino_h)]
    )

    cfg["name"] = "STeaMi"
    cfg["includePath"] = include_path
    cfg["browse"] = browse
    cfg["intelliSenseMode"] = "linux-gcc-arm"
    cfg["forcedInclude"] = forced_include

    return {
        "configurations": [cfg],
        "version": int(brut.get("version", 4)),
    }


def _charger_jsonc(texte: str) -> dict:
    """Charge le c_cpp_properties.json généré par PlatformIO (en-tête //)."""
    lignes = [ligne for ligne in texte.splitlines() if not ligne.lstrip().startswith("//")]
    return json.loads("\n".join(lignes))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Génère /opt/steami/c_cpp_properties.json depuis PlatformIO."
    )
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--sortie", required=True, type=Path)
    parser.add_argument("--amorcage", default="/tmp/amorcage")
    parser.add_argument("--libs", default=Path("/opt/steami/libs"), type=Path)
    parser.add_argument(
        "--framework",
        default=Path("/opt/platformio/packages/framework-arduinoststm32"),
        type=Path,
    )
    parser.add_argument(
        "--sans-verif-chemins",
        action="store_true",
        help="Ne vérifie pas l'existence des chemins sur le disque (tests).",
    )
    args = parser.parse_args(argv)

    brut = _charger_jsonc(args.source.read_text(encoding="utf-8"))
    resultat = transformer_configuration(
        brut,
        amorcage=args.amorcage,
        dossier_libs=args.libs,
        dossier_framework=args.framework,
        verifier_chemins=not args.sans_verif_chemins,
    )
    args.sortie.parent.mkdir(parents=True, exist_ok=True)
    tmp = args.sortie.with_suffix(args.sortie.suffix + ".tmp")
    tmp.write_text(
        json.dumps(resultat, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    tmp.replace(args.sortie)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"✗ {exc}", file=sys.stderr)
        raise SystemExit(1) from exc
