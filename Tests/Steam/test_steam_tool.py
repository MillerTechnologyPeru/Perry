import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
loader = importlib.machinery.SourceFileLoader("perry_steam", str(ROOT / "Steam/perry-steam"))
spec = importlib.util.spec_from_loader(loader.name, loader)
steam = importlib.util.module_from_spec(spec)
loader.exec_module(steam)


class SteamToolTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.tool = Path(self.tmp.name) / "Perry Tool"
        self.tool.mkdir()

    def macho(self, cpu, subtype=0):
        path = self.tool / "Game with spaces"
        path.write_bytes(struct.pack("<III", 0xFEEDFACF if cpu & 0x01000000 else 0xFEEDFACE,
                                     cpu, subtype))
        return path

    def test_macho_architectures(self):
        self.assertEqual(steam.architectures(self.macho(7)), {"i386"})
        self.assertEqual(steam.architectures(self.macho(0x01000007)), {"amd64"})
        self.assertEqual(steam.architectures(self.macho(0x0100000C)), {"arm64"})
        self.assertEqual(steam.architectures(self.macho(0x0100000C, 2)), set())

    def test_universal_bundle(self):
        contents = self.tool / "Universal.app/Contents"
        contents.mkdir(parents=True)
        (contents / "MacOS").mkdir()
        (contents / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Game"}))
        binary = contents / "MacOS/Game"
        binary.write_bytes(struct.pack(">II", 0xCAFEBABE, 2) +
                           struct.pack(">IIIII", 0x0100000C, 0, 4096, 4096, 12) +
                           struct.pack(">IIIII", 7, 3, 8192, 4096, 12))
        self.assertEqual(steam.architectures(steam.executable(contents.parent)), {"arm64", "i386"})

    def test_flat_app_bundle(self):
        app = self.tool / "Flat.app"
        app.mkdir()
        (app / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Game"}))
        (app / "Game").write_bytes(struct.pack("<III", 0xFEEDFACF, 0x0100000C, 0))
        self.assertEqual(steam.architectures(steam.executable(app)), {"arm64"})

    def test_native_and_fex_selection(self):
        (self.tool / "architecture").write_text("arm64\n")
        self.assertEqual(steam.selected_loader(self.tool, "aarch64", {"arm64", "amd64"}),
                         (self.tool, "bin", "perry", False))
        self.assertEqual(steam.selected_loader(self.tool, "aarch64", {"i386"}),
                         (self.tool / "x86", "bin32", "perry32.bin", True))
        self.assertEqual(steam.selected_loader(self.tool, "aarch64", {"amd64"}),
                         (self.tool / "x86", "bin", "perry", True))
        self.assertEqual(steam.selected_loader(self.tool, "x86_64", {"i386"}),
                         (self.tool / "x86", "bin32", "perry32.bin", False))
        with self.assertRaises(ValueError):
            steam.selected_loader(self.tool, "x86_64", {"arm64"})

    def test_steam_client_uses_matching_elf(self):
        home = self.tool / "home"
        sdk32 = home / ".steam/sdk32"
        sdk32.mkdir(parents=True)
        install = self.tool / "Steam/ubuntu12_32"
        install.mkdir(parents=True)
        wrong = sdk32 / "steamclient.so"
        correct = install / "steamclient.so"
        wrong.write_bytes(b"\x7fELF\x02\x01" + bytes(12) + struct.pack("<H", 183))
        correct.write_bytes(b"\x7fELF\x01\x01" + bytes(12) + struct.pack("<H", 3))
        env = {"PERRY_STEAM_HOME": str(home),
               "STEAM_COMPAT_CLIENT_INSTALL_PATH": str(install.parent)}
        steam.steam_client(env, "i386")
        self.assertEqual(env["PERRY_STEAMCLIENT"], str(correct))
        env["PERRY_STEAMCLIENT"] = "explicit"
        steam.steam_client(env, "amd64")
        self.assertEqual(env["PERRY_STEAMCLIENT"], "explicit")

    def test_fex_profile_preserves_repeated_scalar_keys(self):
        profile = ('{"Config": {"Env": "FIRST=one", "Env": "SECOND=two", '
                   '"HostEnv": "ONE=1", "HostEnv": "TWO=2"}, '
                   '"AppOverrides": {"perry": {"Env": "THIRD=three"}}}')
        parsed = json.loads(profile, object_pairs_hook=steam.fex_config_pairs)
        parsed["Config"]["Env"].append("LD_PRELOAD=/game path/libshim.so")
        serialized = steam.fex_config_json(parsed)
        self.assertIn('"Env": "FIRST=one", "Env": "SECOND=two"', serialized)
        self.assertIn('"Env": "LD_PRELOAD=/game path/libshim.so"', serialized)
        self.assertEqual(json.loads(serialized, object_pairs_hook=steam.fex_config_pairs), parsed)

    def test_steam_installed_fex_discovery(self):
        library = self.tool / "Other Steam Library"
        tool = library / "steamapps/common/FEX-Emu"
        executable = tool / "usr/bin/FEX"
        executable.parent.mkdir(parents=True)
        executable.write_text("#!/bin/sh\n")
        executable.chmod(0o755)
        (tool / "fex-compat-tool").touch()
        env = {"PATH": str(self.tool), "STEAM_COMPAT_LIBRARY_PATHS": str(library)}
        self.assertEqual(steam.find_fex(env), str(executable))
        self.assertEqual(env["FEX_PORTABLE"], "1")
        self.assertEqual(env["PATH"].split(":")[0], str(executable.parent))
        with self.assertRaisesRegex(ValueError, "requires FEX"):
            steam.find_fex({"PATH": str(self.tool)})

    def test_launch_quoting_and_exit(self):
        if os.uname().machine != "x86_64":
            self.skipTest("native i386 dispatch on the amd64 CI host")
        (self.tool / "architecture").write_text("amd64\n")
        (self.tool / "bin32").mkdir()
        runner = self.tool / "bin32/perry32.bin"
        runner.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\" \"$PERRY_CONTAINER\"\nexit 7\n")
        runner.chmod(0o755)
        entry = self.tool / "perry-steam"
        shutil.copy2(ROOT / "Steam/perry-steam", entry)
        image = self.macho(7)
        data = self.tool / "Game data"
        result = subprocess.run([str(entry), "waitforexitandrun", "--", str(image), "space arg"],
                                env={**os.environ, "STEAM_COMPAT_DATA_PATH": str(data)})
        self.assertEqual(result.returncode, 7)
        log = (data / "perry.log").read_text().splitlines()
        self.assertIn(str(image), log)
        self.assertIn("space arg", log)
        self.assertIn(str(data / "perry"), log)


if __name__ == "__main__":
    unittest.main()
