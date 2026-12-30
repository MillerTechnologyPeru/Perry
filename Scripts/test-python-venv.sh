#!/bin/bash
# Linux x86_64 with bubblewrap, libedit.so.2 and the standalone Intel macOS CPython distribution.
# Usage: bash Scripts/test-python-venv.sh .build/debug/perry /path/to/python/bin/python3.15
set -euo pipefail
perry=$(realpath "${1:?expected Perry executable}")
python=$(realpath "${2:?expected macOS Python executable}")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/home"
run() {
    bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / \
        --dev /dev --proc /proc --bind "$work" "$work" --chdir "$work" \
        --setenv HOME "$work/home" --setenv PERRY_CONTAINER "$work/home" \
        --setenv TMPDIR "$work" --setenv PERRY_TMP "$work" \
        timeout 60 "$perry" "$@"
}

run "$python" -I -B -m venv env
test -L "$work/env/bin/python"
run env/bin/python -I -B -m pip --version
run env/bin/python -I -B -m pip check
cat >"$work/check.py" <<'PY'
import pathlib
import pip
import readline
import subprocess
import sys
import sysconfig

root = pathlib.Path.cwd() / "env"
print(sys.version.split()[0], sysconfig.get_platform(), sys.executable)
if sys.prefix == sys.base_prefix or pathlib.Path(sys.prefix) != root:
    raise SystemExit("Expected the virtual environment, got the base interpreter")
if pathlib.Path(sys.executable).parent != root / "bin":
    raise SystemExit("Lost the interpreter symlink")
site = pathlib.Path(sysconfig.get_path("purelib"))
if not site.is_relative_to(root):
    raise SystemExit("Site packages outside the virtual environment")
if not pathlib.Path(pip.__file__).is_relative_to(site):
    raise SystemExit("pip came from outside the virtual environment")
history = root / "history"
readline.clear_history()
readline.add_history("one")
readline.add_history("two")
readline.replace_history_item(0, "first")
readline.write_history_file(history)
readline.clear_history()
readline.read_history_file(history)
if [readline.get_history_item(i) for i in (1, 2)] != ["first", "two"]:
    raise SystemExit("History did not survive a file round trip")
print("PASS local pip and readline history")
(site / "perry_venv_sample.py").write_text("value = 42\n")
code = "import perry_venv_sample as sample; print(sample.value)"
result = subprocess.check_output([sys.executable, "-I", "-B", "-c", code], timeout=15)
if result.strip() != b"42":
    raise SystemExit("Child interpreter did not load the local module")
print("PASS virtual environment and child import")
PY
run env/bin/python -I -B check.py
run "$work/env/bin/python" -I -B check.py
run "$python" -I -B -c '
import importlib.util
if importlib.util.find_spec("perry_venv_sample") is not None:
    raise SystemExit("Local module leaked into base interpreter")
print("PASS base interpreter isolation")'
