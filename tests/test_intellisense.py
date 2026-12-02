"""Tests de steami_intellisense.py (génération de c_cpp_properties.json)."""

import json
import sys
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parent.parent / ".devcontainer" / "source"
sys.path.insert(0, str(SOURCE))

import steami_intellisense  # noqa: E402


class TestIntellisense(unittest.TestCase):
    def _decor(self, tmp: Path) -> tuple[Path, Path, Path, Path]:
        libs = tmp / "libs"
        (libs / "STeaMi" / "src").mkdir(parents=True)
        (libs / "STM32duinoBLE" / "src").mkdir(parents=True)
        (libs / "HeaderOnly").mkdir(parents=True)

        framework = tmp / "framework"
        (framework / "cores" / "arduino").mkdir(parents=True)
        (framework / "cores" / "arduino" / "Arduino.h").write_text("// ok\n")
        (framework / "libraries" / "Wire" / "src").mkdir(parents=True)
        (framework / "libraries" / "SPI" / "src").mkdir(parents=True)
        (framework / "libraries" / "SrcWrapper" / "inc").mkdir(parents=True)

        compiler = tmp / "arm-none-eabi-gcc"
        compiler.write_text("#!/bin/sh\n")

        brut = {
            "configurations": [
                {
                    "name": "PlatformIO",
                    "includePath": [
                        "/tmp/amorcage/include",
                        "/tmp/amorcage/src",
                        str(framework / "cores" / "arduino"),
                    ],
                    "browse": {
                        "limitSymbolsToIncludedHeaders": True,
                        "path": [
                            "/tmp/amorcage/include",
                            "/tmp/amorcage/src",
                        ],
                    },
                    "defines": ["STM32WB55xx", "ARDUINO_STEAM32_WB55RG"],
                    "cStandard": "c11",
                    "cppStandard": "c++17",
                    "compilerPath": str(compiler),
                    "compilerArgs": ["-mcpu=cortex-m4", "-mthumb"],
                }
            ],
            "version": 4,
        }
        source = tmp / "raw.json"
        entete = (
            "//\n"
            "// !!! WARNING !!! AUTO-GENERATED FILE!\n"
            "// PLEASE DO NOT MODIFY IT\n"
            "//\n"
        )
        source.write_text(entete + json.dumps(brut), encoding="utf-8")
        return source, libs, framework, compiler

    def test_normalisation_complete(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tmp = Path(d)
            source, libs, framework, compiler = self._decor(tmp)
            sortie = tmp / "out" / "c_cpp_properties.json"

            code = steami_intellisense.main(
                [
                    "--source",
                    str(source),
                    "--sortie",
                    str(sortie),
                    "--libs",
                    str(libs),
                    "--framework",
                    str(framework),
                ]
            )
            self.assertEqual(code, 0)
            res = json.loads(sortie.read_text(encoding="utf-8"))
            self.assertEqual(res["version"], 4)
            self.assertEqual(len(res["configurations"]), 1)
            cfg = res["configurations"][0]

            self.assertEqual(cfg["name"], "STeaMi")
            self.assertEqual(cfg["intelliSenseMode"], "linux-gcc-arm")
            self.assertEqual(cfg["compilerPath"], str(compiler))
            self.assertEqual(cfg["defines"], ["STM32WB55xx", "ARDUINO_STEAM32_WB55RG"])

            includes = cfg["includePath"]
            self.assertEqual(includes[:2], ["${workspaceFolder}/src", "${workspaceFolder}/include"])
            self.assertIn(str(libs / "STeaMi" / "src"), includes)
            self.assertIn(str(libs / "STM32duinoBLE" / "src"), includes)
            self.assertIn(str(libs / "HeaderOnly"), includes)
            self.assertIn(str(framework / "libraries" / "Wire" / "src"), includes)
            self.assertIn(str(framework / "libraries" / "SPI" / "src"), includes)
            self.assertIn(str(framework / "libraries" / "SrcWrapper" / "inc"), includes)
            self.assertFalse(any("/tmp/amorcage" in p for p in includes))
            self.assertEqual(len(includes), len(set(includes)))

            self.assertEqual(
                cfg["forcedInclude"], [str(framework / "cores" / "arduino" / "Arduino.h")]
            )
            self.assertFalse(any("/tmp/amorcage" in p for p in cfg["browse"]["path"]))

    def test_echoue_si_arduino_h_absent(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tmp = Path(d)
            source, libs, framework, _ = self._decor(tmp)
            (framework / "cores" / "arduino" / "Arduino.h").unlink()
            brut = steami_intellisense._charger_jsonc(source.read_text(encoding="utf-8"))
            with self.assertRaisesRegex(ValueError, "Arduino.h"):
                steami_intellisense.transformer_configuration(
                    brut,
                    amorcage="/tmp/amorcage",
                    dossier_libs=libs,
                    dossier_framework=framework,
                )

    def test_echoue_si_compilateur_absent(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tmp = Path(d)
            source, libs, framework, compiler = self._decor(tmp)
            compiler.unlink()
            brut = steami_intellisense._charger_jsonc(source.read_text(encoding="utf-8"))
            with self.assertRaisesRegex(ValueError, "compilerPath"):
                steami_intellisense.transformer_configuration(
                    brut,
                    amorcage="/tmp/amorcage",
                    dossier_libs=libs,
                    dossier_framework=framework,
                )

    def test_filtre_chemin_include_inexistant(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tmp = Path(d)
            source, libs, framework, _ = self._decor(tmp)
            brut = steami_intellisense._charger_jsonc(source.read_text(encoding="utf-8"))
            brut["configurations"][0]["includePath"].append("/chemin/qui/nexiste/pas")
            brut["configurations"][0]["browse"]["path"].append("/autre/inexistant")
            res = steami_intellisense.transformer_configuration(
                brut,
                amorcage="/tmp/amorcage",
                dossier_libs=libs,
                dossier_framework=framework,
            )
            cfg = res["configurations"][0]
            self.assertNotIn("/chemin/qui/nexiste/pas", cfg["includePath"])
            self.assertNotIn("/autre/inexistant", cfg["browse"]["path"])


if __name__ == "__main__":
    unittest.main()
