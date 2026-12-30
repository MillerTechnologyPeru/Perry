---
name: Git
executable: "git"
platform: macos
kind: tool
developer: Git project
reports:
  - pr: 1211
    date: 2026-12-30
    perry: "78f62708"
    platform: macos
    cpu: x86_64
    app_version: "2.56.1"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    level: 4
    source: body
    notes: Commits, branch switches, fast-forward merges, clone, push and fetch work locally. Both Git builds passed fsck on both repositories. Remote hosting and authentication remain untested.
---

Extract the macOS x64 tarball from
[dugite-native v2.56.1-1](https://github.com/desktop/dugite-native/releases/tag/v2.56.1-1).
On x86_64 Linux with bubblewrap and Git installed, run

```sh
bash Scripts/test-git.sh .build/debug/perry /path/to/extracted/dugite
```

The script sets GIT_EXEC_PATH and GIT_TEMPLATE_DIR to the archive’s
helper and template directories. Keep libPerryExecShim.so beside the
loader so shell commands can start Mach-O helpers.

The test creates two commits on separate branches and fast-forwards
main. It uses `git clone --no-local` to exercise pack transfer over
local pipes. Previously index-pack missed the destination GIT_DIR
and failed outside a repository. It now checks out the expected file.

The clone adds a third commit and pushes a branch back to the source.
After a fast-forward and fetch, the tips and file contents matched.
Both macOS and Linux Git passed `fsck --full` on both repositories.
The working trees were clean. All transfers stayed offline.
