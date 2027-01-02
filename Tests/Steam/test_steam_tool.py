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

loader = importlib.machinery.SourceFileLoader("perry_wpe_bwrap", str(ROOT / "Steam/perry-wpe-bwrap"))
spec = importlib.util.spec_from_loader(loader.name, loader)
bwrap = importlib.util.module_from_spec(spec)
loader.exec_module(bwrap)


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

    def test_fex_opengl_forwarding(self):
        fex = self.tool / "FEX-Emu/usr/bin/FEX"
        host = self.tool / "FEX-Emu/usr/lib/aarch64-linux-gnu/fex-emu/HostThunks_32"
        guest = self.tool / "FEX-Emu/usr/share/fex-emu/GuestThunks_32"
        for path in (fex, host / "libGL-host.so", guest / "libGL-guest.so"):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.touch()
        env = {"DISPLAY": ":0", "SDL_VIDEODRIVER": "wayland"}
        steam.forward_opengl(env, str(fex), self.tool)
        self.assertEqual(json.loads(Path(env["FEX_THUNKCONFIG"]).read_text()), {"ThunksDB": {"GL": 1}})
        self.assertEqual(env["FEX_THUNKHOSTLIBS"], str(host.resolve().parent / "HostThunks"))
        self.assertEqual(env["FEX_THUNKGUESTLIBS"], str(guest.resolve().parent / "GuestThunks"))
        self.assertEqual((env["SDL_VIDEODRIVER"], env["SDL_VIDEO_FORCE_EGL"]), ("x11", "0"))
        # A driver with no display is kept, with X11 and the libraries there.
        for driver in ("dummy", "offscreen"):
            env = {"DISPLAY": ":0", "SDL_VIDEODRIVER": driver}
            steam.forward_opengl(env, str(fex), self.tool)
            self.assertEqual(env, {"DISPLAY": ":0", "SDL_VIDEODRIVER": driver})
        # Without X11, with settings of the user's, or without the
        # libraries, nothing is changed.
        (host / "libGL-host.so").unlink()
        for env in ({}, {"DISPLAY": ":0", "FEX_THUNKCONFIG": ""}, {"DISPLAY": ":0"}):
            before = dict(env)
            steam.forward_opengl(env, str(fex), self.tool)
            self.assertEqual(env, before)

    def test_fex_folder_for_the_sandbox(self):
        env = {}
        steam.sandbox_fex(env, str(self.tool / "FEX-Emu/usr/bin/FEX"))
        self.assertEqual(env["PERRY_FEX_DIRECTORY"], str((self.tool / "FEX-Emu").resolve()))
        steam.sandbox_fex(env, "/usr/bin/FEXInterpreter")
        self.assertNotIn("PERRY_FEX_DIRECTORY", env)

    def test_fex_in_the_webkit_sandbox(self):
        self.assertEqual(bwrap.fex_arguments({}, []), [])
        config = self.tool / "fex.json"
        config.touch()
        env = {"FEX_APP_CONFIG": str(config), "FEX_THUNKCONFIG": "x", "PERRY_FEX_DIRECTORY": str(self.tool)}
        serialized = [b"--setenv", b"LD_LIBRARY_PATH", b"/guest"]
        arguments = bwrap.fex_arguments(env, serialized)
        for path in (config, self.tool):
            position = arguments.index(os.fsencode(path))
            self.assertEqual(arguments[position - 1:position + 2],
                             [b"--ro-bind", os.fsencode(path), os.fsencode(path)])
        self.assertEqual(env["FEX_NEEDSSECCOMP"], "1")
        self.assertNotIn("FEX_THUNKCONFIG", env)
        self.assertTrue(serialized[2].startswith(b"/guest:/usr/lib/pressure-vessel/"))

    def test_webkit_sandbox_binds_the_linked_payload(self):
        payload = self.tool / "payload/bin32"
        (payload / "webkit-2.0").mkdir(parents=True)
        shutil.copy2(ROOT / "Steam/perry-wpe-bwrap", payload / "webkit-2.0/perry-wpe-bwrap")
        recorder = payload / "webkit-2.0/bwrap"
        recorder.write_text("#!/bin/sh\ncat <&$2 > \"$RECORD\"\n")
        recorder.chmod(0o755)
        (self.tool / "x86").symlink_to(self.tool / "payload")
        linked = self.tool / "x86/bin32/webkit-2.0/perry-wpe-bwrap"
        record = self.tool / "arguments"
        reader, writer = os.pipe()
        os.write(writer, b"--unshare-pid\0")
        os.close(writer)
        env = {key: value for key, value in os.environ.items() if key != "FEX_APP_CONFIG"}
        subprocess.run([str(linked), "--args", str(reader), "--", "/bin/true"], pass_fds=(reader,),
                       env={**env, "RECORD": str(record)}, check=True)
        arguments = record.read_bytes().split(b"\0")
        for folder in (payload.resolve(), self.tool / "x86/bin32"):
            position = arguments.index(os.fsencode(folder))
            self.assertEqual(arguments[position - 1:position + 2],
                             [b"--ro-bind", os.fsencode(folder), os.fsencode(folder)])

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
