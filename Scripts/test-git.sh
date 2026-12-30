#!/bin/bash
# Linux x86_64 with bubblewrap, host Git and the dugite-native macOS x64 archive.
# Usage: bash Scripts/test-git.sh .build/debug/perry /path/to/extracted/dugite
set -euo pipefail
perry=$(realpath "${1:?expected Perry executable}")
pkg=$(realpath "${2:?expected dugite root}")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/home"
name=${GIT_AUTHOR_NAME:-$(git config user.name || echo Test)}
email=${GIT_AUTHOR_EMAIL:-$(git config user.email || echo test@example.invalid)}
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_EXEC_PATH
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
macgit() {
    bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / \
        --dev /dev --proc /proc --bind "$work" "$work" --chdir "$work" \
        --setenv HOME "$work/home" --setenv PERRY_CONTAINER "$work/home" \
        --setenv TMPDIR "$work" --setenv PERRY_TMP "$work" \
        --setenv GIT_EXEC_PATH "$pkg/libexec/git-core" \
        --setenv GIT_TEMPLATE_DIR "$pkg/share/git-core/templates" \
        timeout 60 "$perry" "$pkg/bin/git" -c user.name="$name" -c user.email="$email" "$@"
}
macgit --version
macgit init -q -b main source
printf 'First\n' >"$work/source/notes.txt"
macgit -C source add notes.txt
macgit -C source commit -qm first
macgit -C source switch -qc topic
printf 'Second\n' >>"$work/source/notes.txt"
macgit -C source commit -qam second
macgit -C source switch -q main
macgit -C source merge -q --ff-only topic
echo 'PASS commits, branch switch and fast-forward'

# Force upload-pack and index-pack to exchange a pack. A local hardlink
# clone would skip the child process that needs the newly set GIT_DIR.
macgit clone --quiet --no-local source copy
cmp "$work/source/notes.txt" "$work/copy/notes.txt"
echo 'PASS local transport clone and checkout'
macgit -C copy switch -qc review
printf 'Third\n' >>"$work/copy/notes.txt"
macgit -C copy commit -qam third
macgit -C copy push -q origin review
macgit -C source merge -q --ff-only review
macgit -C copy fetch -q origin main
tip=$(git -C "$work/source" rev-parse main)
test "$(macgit -C copy rev-parse origin/main)" = "$tip"
test "$(git -C "$work/copy" rev-list --count origin/main)" = 3
cmp "$work/source/notes.txt" "$work/copy/notes.txt"
echo 'PASS push, merge and fetch across local repositories'
for repo in source copy; do
    macgit -C "$repo" fsck --full --no-progress
    git -C "$work/$repo" fsck --full --no-progress
    test -z "$(git -C "$work/$repo" status --porcelain)"
done
echo 'PASS macOS and Linux Git integrity checks, both working trees clean'
