#!/usr/bin/env python3
"""Test VSCodium 1.143.17232 save conflicts on an isolated, offline display.

Run on Linux with bubblewrap, xvfb-run, xauth, xdotool, ImageMagick and Tesseract in PATH.
    xvfb-run -a -s "-screen 0 1600x900x24" python3 Scripts/test-vscodium.py .build/debug/perry /path/to/VSCodium.app
Use --compare to inspect a plain text conflict after a clean initial save.
Use --reload to test external updates followed by another local save.
Combine --reload and --compare to test an atomic replacement conflict after live plain text updates.
Use --compare-saved to inspect the disk copy before attempting a save.
Add --same-size to either comparison mode to check for silent overwrites in a disposable file.
Add --plain-text to run the conflict or reload check without HTML extension activation.
Use --reopen to replace a plain text file while its tab is closed and reopen it.
Use --paste-draft with tkinter to paste external UTF-8 text and check the saved bytes.
Add --vscode to --paste-draft for Visual Studio Code 1.150.0, including undo and redo.
Use --save-as with Zenity and xprop on a private display to save a draft beside an equal-size replacement.
Use --copy-draft on a private display with tkinter to verify UTF-8 copy without saving.
Use --recover to interrupt the editor with a backed-up dirty tab and save its restored text after a fresh launch.
Add --cancel-first to --save-as to cancel, retry and verify a subsequent Save updates only the copy.
Add --changed-on-disk to --recover to compare an equal-size replacement without saving.
Add --revise to --recover to check a second edit replaces the first backup.
Use --explorer on a 1280x800 display to import a folder and check live file changes.
Use --screenshots DIR to keep the captured editor windows.
"""

import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time


def own_clipboard(text, ready):
    # X11 requests the data from the owner at paste time.
    import tkinter
    owner = tkinter.Tk()
    owner.withdraw()
    owner.clipboard_clear()
    owner.clipboard_append(text)
    owner.after_idle(ready.set)
    owner.mainloop()


def compare_button(path):
    # The warning also says "compare" in its body. Look for the standalone
    # action label on blue, never click a fixed point near Overwrite.
    image = subprocess.check_output([
        "convert", path, "-colorspace", "gray", "-threshold", "58%",
        "-negate", "-resize", "200%", "png:-",
    ], timeout=10)
    words = subprocess.check_output([
        "tesseract", "stdin", "stdout", "--psm", "11", "tsv",
    ], input=image, env=dict(os.environ, OMP_THREAD_LIMIT="1"), timeout=30).decode()
    for line in words.splitlines():
        fields = line.split("\t")
        if fields[-1] != "Compare":
            continue
        left, top, width, height = map(int, fields[6:10])
        x, y = (2 * left + width) // 4, (2 * top + height) // 4
        r, g, b = subprocess.check_output([
            "convert", path, "-crop", f"1x1+{left // 2 - 4}+{y}", "-depth", "8", "rgb:-",
        ], timeout=5)
        if b > 150 and b - r > 100 and b > g:
            return x, y
    return None


def conflict_panes(path):
    # The default 1200 x 826 editor shows the file on the left, buffer
    # on the right. Read just the first lines, excluding tabs and notices.
    def read_pane(x):
        image = subprocess.check_output([
            "convert", path, "-crop", f"390x125+{x}+115", "+repage",
            "-resize", "300%", "-colorspace", "gray", "-threshold", "48%", "-negate", "png:-",
        ], timeout=5)
        return subprocess.check_output([
            "tesseract", "stdin", "stdout", "--psm", "6",
        ], input=image, env=dict(os.environ, OMP_THREAD_LIMIT="1"), timeout=15).decode().lower()

    return read_pane(55), read_pane(620)


def check_editor(perry, app, root, screenshots, reload=False, reopen=False, plain_text=False, compare=False,
                 same_size=False, recover=False, compare_saved=False, copy_draft=False, paste_draft=False, vscode=False,
                 explorer=False, revise=False, changed_on_disk=False, save_as=False, cancel_first=False):
    profile = root / "profile"
    (profile / "User").mkdir(parents=True)
    executable = "Code" if vscode else "VSCodium"
    window_class = r"^com\.microsoft\.VSCode$" if vscode else r"^com\.vscodium$"
    (profile / "User/settings.json").write_text(json.dumps({
        "update.mode": "none", "telemetry.telemetryLevel": "off",
        "workbench.startupEditor": "none", "extensions.autoCheckUpdates": False,
        "extensions.autoUpdate": False,
        **({"chat.disableAIFeatures": True} if vscode else {}),
    }))
    compare = compare or compare_saved
    plain = reopen or plain_text or compare or recover or copy_draft or paste_draft or save_as
    page = root / ("notes.txt" if plain else "index.html")
    original = ("Plan\nCafé" if plain else "<h1>Plan</h1>\n<p>Café</p>").encode()
    if explorer:
        page = root / "Project"
        page.mkdir()
        (page / "north.txt").write_text("Cedar path\n")
        (page / "west.txt").write_text("Maple\n")
    else:
        page.write_bytes(original)
    home = root / "home"
    home.mkdir(mode=0o700)
    env = dict(os.environ, HOME=str(home), PERRY_CONTAINER=str(home),
               XDG_RUNTIME_DIR=str(home), PERRY_OS_VERSION="14.5",
               PERRY_URL_BLOCK_WRITES="https://,http://", SDL_VIDEO_DRIVER="x11",
               SDL_RENDER_DRIVER="software", PERRY_BITMAP_RENDERER="cairo",
               LANGUAGE="en", LC_ALL="C.UTF-8")
    for key in ("PERRY_UNIMPLEMENTED", "PERRY_OBJC_UNRECOGNIZED"):
        env.pop(key, None)

    def wait_for(description, condition, seconds=20):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"Editor exited while waiting for {description}")
            result = condition()
            if result:
                return result
            time.sleep(0.5)
        raise TimeoutError(description)

    def html_ready():
        return any("activationEvent: 'onLanguage:html'" in log.read_text(errors="replace")
                   for log in profile.glob("logs/*/window*/exthost/exthost.log"))

    def key(combo):
        subprocess.run(["xdotool", "key", combo], check=True, timeout=5)
        time.sleep(0.5)

    def compare_with_saved():
        # File: Compare Active File with Saved. Never send Save after replacement.
        key("Super_L+k")
        time.sleep(0.4)
        key("d")

    def capture(name):
        path = (screenshots or root) / (name + ".png")
        subprocess.run(["import", "-window", window, path], check=True, timeout=10)
        return path

    def screen_text(name):
        return subprocess.check_output([
            "tesseract", capture(name), "stdout", "--psm", "6",
        ], text=True, env=dict(os.environ, OMP_THREAD_LIMIT="1"), timeout=30).lower()

    def dirty_badge(path):
        # VSCodium 1.143 on the default 1x display shows a blue unsaved
        # count on Explorer. Check it appears before relying on its removal.
        pixels = subprocess.check_output([
            "convert", path, "-crop", "18x18+23+84", "-depth", "8", "rgb:-",
        ], timeout=5)
        return sum(b > 150 and b - r > 100 for r, g, b in
                   zip(pixels[::3], pixels[1::3], pixels[2::3])) > 60

    def conflict_visible():
        actual = page.read_bytes()
        if actual != external:
            if screenshots:
                capture("overwritten")
            raise RuntimeError(f"Expected {external!r} on disk, found {actual!r}")
        result = screen_text("conflict")
        return "failed to save" in result and "newer" in result

    def append_line(text):
        key("Super_L+Down")
        key("Return")
        subprocess.run(["xdotool", "type", "--delay", "110", text], check=True, timeout=5)
        time.sleep(0.5)

    # Electron runs inside private PID and network namespaces.
    mounts = ["--tmpfs", "/tmp", "--ro-bind", "/tmp/.X11-unix", "/tmp/.X11-unix"]
    if env.get("XAUTHORITY"):
        mounts.extend(["--ro-bind", env["XAUTHORITY"], "/tmp/Xauthority"])
        env["XAUTHORITY"] = "/tmp/Xauthority"
    env["TMPDIR"] = "/tmp"
    command = [
        "bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid", "--ro-bind", "/", "/",
        "--dev", "/dev", "--proc", "/proc", *mounts, "--bind", root, root,
        perry, app / "Contents/MacOS" / executable, "--disable-extensions",
        "--disable-gpu", "--disable-remote-core-animation", "--no-sandbox",
        f"--user-data-dir={profile}", "--skip-welcome", "--skip-release-notes",
    ]
    process = subprocess.Popen([*command, page], env=env, start_new_session=True)
    try:
        if not plain and not explorer:
            wait_for("HTML extension activation", html_ready, 120)

        def visible_editor():
            result = subprocess.run(
                ["xdotool", "search", "--onlyvisible", "--class", window_class],
                text=True, stdout=subprocess.PIPE, timeout=5)
            if result.returncode == 1:
                return False
            result.check_returncode()
            return result.stdout.splitlines()[0]

        window = wait_for("visible editor", visible_editor, 120)
        subprocess.run(["xdotool", "windowfocus", window], check=True, timeout=5)
        if explorer:
            def find_row(name, label):
                # Read only the Explorer tree so an open tab cannot match.
                image = subprocess.check_output([
                    "convert", capture(name), "-crop", "250x240+72+86", "+repage",
                    "-colorspace", "Gray", "-negate", "-resize", "200%", "png:-",
                ], timeout=10)
                words = subprocess.check_output([
                    "tesseract", "stdin", "stdout", "--psm", "6", "tsv",
                ], input=image, env=dict(os.environ, OMP_THREAD_LIMIT="1"), timeout=30)
                for line in words.decode().splitlines():
                    fields = line.split("\t")
                    if fields[-1].lower() == label:
                        x, y, width, height = map(int, fields[6:10])
                        return 72 + (2 * x + width) // 4, 86 + (2 * y + height) // 4

            def open_row(name, label):
                x, y = wait_for(label, lambda: find_row(name, label), 90)
                subprocess.run(["xdotool", "mousemove", "--window", window, str(x), str(y),
                                "sleep", "0.5", "click", "1"], check=True, timeout=5)

            wait_for("initial project", lambda: find_row("project", "north.txt"), 120)
            staged = root / "Staged"
            staged.mkdir()
            (staged / "Valley").mkdir()
            (staged / "forest.txt").write_text("Redwood forest\n")
            (staged / "trail.txt").symlink_to("../north.txt")
            atlas = page / "Atlas"
            staged.rename(atlas)
            open_row("imported", "atlas")
            open_row("expanded", "forest.txt")
            wait_for("imported text", lambda: "redwood" in screen_text("forest"), 90)
            (atlas / "forest.txt").write_text("Sequoia woodland trail\n")
            (atlas / "lake.txt").write_text("Birch\n")
            wait_for("sibling file", lambda: find_row("sibling", "lake.txt"), 90)
            wait_for("reloaded editor", lambda: "woodland" in screen_text("updated"), 90)
            open_row("link", "trail.txt")
            wait_for("link contents", lambda: "cedar" in screen_text("followed"), 60)
            open_row("empty-folder", "valley")
            (atlas / "Valley" / "river.txt").write_text("Waterfall\n")
            open_row("new-child", "river.txt")
            wait_for("new child contents", lambda: "waterfall" in screen_text("river"), 60)
            (atlas / "path.txt").symlink_to("lake.txt")
            open_row("direct", "path.txt")
            wait_for("direct link contents", lambda: "birch" in screen_text("birch"), 60)
            print("PASS Explorer import, external reload, new file in empty folder and imported and live links")
            return

        if plain:
            wait_for("document rendered", lambda: "plan" in screen_text("open"), 90)

        if paste_draft:
            import multiprocessing
            if vscode:
                time.sleep(8)  # Code can display the file before handling Paste.
            text = "Pasted café\nTokyo 東京 🐧"
            ready = multiprocessing.Event()
            owner = multiprocessing.Process(target=own_clipboard, args=(text, ready))
            owner.start()
            try:
                if not ready.wait(10):
                    raise TimeoutError("X11 clipboard owner")
                key("Super_L+a")
                key("Super_L+v")
                wait_for("pasted text", lambda: "pasted" in screen_text("pasted"), 60)
            finally:
                owner.terminate()
                owner.join()
            if vscode:
                key("Super_L+z")
                key("Right")  # Collapse the restored selection for OCR.
                wait_for("original after undo", lambda: "plan" in screen_text("undo"))
                key("Super_L+Shift_L+z")
                wait_for("paste after redo", lambda: "pasted" in screen_text("redo"))
            if page.read_bytes() != original:
                raise RuntimeError("Paste changed the source before Save")
            key("Super_L+s")
            wait_for("exact UTF-8 paste on disk", lambda: page.exists() and page.read_bytes() == text.encode(), 60)
            wait_for("clean saved tab", lambda: not dirty_badge(capture("saved")), 60)
            if page.read_bytes() != text.encode():
                raise RuntimeError("Pasted text changed after Save")
            print("PASS pasted external text and saved exact UTF-8 bytes", flush=True)
            return

        if recover or copy_draft or save_as:
            append_line("Draft")
            expected = original + b"\nDraft"
            wait_for("unsaved draft badge", lambda: dirty_badge(capture("draft")))

            if save_as:
                key("Escape")  # Dismiss completion suggestions before invoking Save As.
                disk = original.replace(b"Plan", b"Lake")
                replacement = page.with_suffix(".tmp")
                replacement.write_bytes(disk)
                replacement.replace(page)
                target = root / "rescue.txt"
                key("Super_L+Shift_L+s")

                def save_panel():
                    result = subprocess.run(
                        ["xdotool", "search", "--onlyvisible", "--name", "^Save As$"],
                        text=True, stdout=subprocess.PIPE, timeout=5)
                    if result.returncode == 1:
                        return False
                    result.check_returncode()
                    panel, = result.stdout.splitlines()
                    identity = subprocess.check_output(["xprop", "-id", panel, "WM_CLASS"], text=True, timeout=5)
                    if '"zenity"' not in identity.lower():
                        raise RuntimeError("Expected a Zenity file chooser")
                    return panel

                def enter_destination():
                    panel = wait_for("Zenity Save As dialog", save_panel, 60)
                    subprocess.run(["xdotool", "windowfocus", panel], check=True, timeout=5)
                    key("ctrl+a")
                    subprocess.run(["xdotool", "type", "--delay", "70", target.name], check=True, timeout=5)
                    time.sleep(0.5)

                enter_destination()
                if cancel_first:
                    key("Escape")
                    wait_for("dismissed chooser", lambda: not save_panel())
                    subprocess.run(["xdotool", "windowfocus", window], check=True, timeout=5)
                    if target.exists() or page.read_bytes() != disk or not dirty_badge(capture("cancelled")):
                        raise RuntimeError("Cancelling Save As changed the files or cleared the dirty tab")
                    print("PASS cancelled Save As with pending changes", flush=True)
                    key("Super_L+Shift_L+s")
                    enter_destination()
                if screenshots:
                    subprocess.run(["import", "-window", "root", screenshots / "chooser.png"], check=True, timeout=10)
                key("Return")
                wait_for("exact UTF-8 copy", lambda: target.exists() and target.read_bytes() == expected, 60)
                wait_for("clean saved copy", lambda: not dirty_badge(capture("rescued")), 60)
                if target.read_bytes() != expected or page.read_bytes() != disk:
                    raise RuntimeError("Save As changed the source or lost draft bytes")
                print("PASS saved draft separately and preserved the external replacement", flush=True)
                if cancel_first:
                    subprocess.run(["xdotool", "windowfocus", window], check=True, timeout=5)
                    wait_for("active saved copy", lambda: target.name in subprocess.check_output(
                        ["xdotool", "getwindowname", window], text=True, timeout=10), 60)
                    append_line("Reviewed")
                    wait_for("edited copy", lambda: dirty_badge(capture("edited-copy")))
                    key("Escape")
                    key("Super_L+s")
                    revised = expected + b"\nReviewed"
                    wait_for("saved revision", lambda: target.exists() and target.read_bytes() == revised, 60)
                    wait_for("clean revised copy", lambda: not dirty_badge(capture("revised-copy")), 60)
                    if page.read_bytes() != disk or target.read_bytes() != revised:
                        raise RuntimeError("Save after Save As did not preserve both files")
                    print("PASS subsequent Save updated only the copy", flush=True)
                return

            if copy_draft:
                # Read from a separate X11 client so an in-process cache
                # cannot satisfy the check. The display must be disposable.
                import tkinter
                reader = tkinter.Tk()
                reader.withdraw()
                try:
                    key("Super_L+a")
                    key("Super_L+c")

                    def copied():
                        try:
                            return reader.clipboard_get(type="UTF8_STRING").encode() == expected
                        except tkinter.TclError:
                            return False

                    wait_for("complete UTF-8 draft on clipboard", copied)
                    capture("copied")
                    if page.read_bytes() != original:
                        raise RuntimeError("Copy changed the source file")
                    print("PASS copied UTF-8 draft to X11 without saving", flush=True)
                finally:
                    reader.destroy()
                return

            def backed_up():
                for backup in (profile / "Backups").glob("*/file/*"):
                    try:
                        header, _, body = backup.read_bytes().partition(b"\n")
                    except FileNotFoundError:
                        continue
                    if header.split(b" ", 1)[0] == page.as_uri().encode() and body == expected:
                        return True
                return False

            wait_for("complete UTF-8 draft backup", backed_up, 90)
            if page.read_bytes() != original:
                raise RuntimeError("Draft changed the source before saving")
            print("PASS draft backed up separately from source", flush=True)

            if revise:
                key("Escape")  # Dismiss word suggestions before Return.
                append_line("Reviewed")
                expected += b"\nReviewed"
                wait_for("updated draft backup", backed_up, 90)
                capture("revised")
                if page.read_bytes() != original:
                    raise RuntimeError("Revision changed the source before saving")
                print("PASS latest revision backed up separately from source", flush=True)

            # Simulate an interruption only in this disposable editor group.
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
            # Namespace teardown can outlive the launcher. Wait for X11
            # to drop the old window before looking for a restored tab.
            deadline = time.monotonic() + 30
            while visible_editor():
                if time.monotonic() >= deadline:
                    raise TimeoutError("interrupted editor still visible")
                time.sleep(0.1)
            disk = original
            if changed_on_disk:
                disk = original.replace(b"Plan", b"Lake")
                replacement = page.with_suffix(".tmp")
                replacement.write_bytes(disk)
                replacement.replace(page)
            process = subprocess.Popen(command, env=env, start_new_session=True)
            window = wait_for("new editor window", visible_editor, 120)
            subprocess.run(["xdotool", "windowfocus", window], check=True, timeout=5)

            def draft_visible():
                text = screen_text("restored")
                if revise and "reviewed" not in text:
                    return False
                return "draft" in text and "plan" in text and dirty_badge((screenshots or root) / "restored.png")

            wait_for("restored dirty draft", draft_visible, 90)
            if page.read_bytes() != disk:
                raise RuntimeError("Relaunch changed the source before saving")
            print("PASS dirty draft restored without opening the file explicitly", flush=True)
            if changed_on_disk:
                compare_with_saved()

                def recovered_comparison():
                    left, right = conflict_panes(capture("compare"))
                    if page.read_bytes() != disk:
                        raise RuntimeError("Comparing the restored draft changed the disk file")
                    return ("lake" in left and "draft" not in left and "plan" in right
                            and "draft" in right and (not revise or "reviewed" in right))

                wait_for("disk file beside restored draft", recovered_comparison, 120)
                print("PASS compared restored draft without overwriting the external edit", flush=True)
                return
            key("Super_L+s")
            wait_for("exact UTF-8 draft on disk", lambda: page.exists() and page.read_bytes() == expected, 90)
            wait_for("clean restored tab", lambda: not dirty_badge(capture("recovered")), 60)
            if page.read_bytes() != expected:
                raise RuntimeError("Recovered contents changed after Save")
            print("PASS recovered draft saved with original UTF-8 intact", flush=True)
            return

        if reopen:
            def title():
                return subprocess.check_output(
                    ["xdotool", "getwindowname", window], text=True, timeout=5)

            wait_for("active document title", lambda: page.name in title())
            key("Super_L+w")
            wait_for("closed tab", lambda: page.name not in title())
            capture("closed")
            replacement = page.with_suffix(".tmp")
            expected = original.replace(b"Plan", b"Rivers") + b"\nUpdated"
            replacement.write_bytes(expected)
            replacement.replace(page)
            key("Super_L+Shift_L+t")
            wait_for("reopened document title", lambda: page.name in title(), 60)

            def reopened():
                text = screen_text("reopened")
                return "rivers" in text and "updated" in text and "plan" not in text

            wait_for("replacement contents on screen", reopened)
            if page.read_bytes() != expected:
                raise RuntimeError("Reopening changed the replacement file")
            print("PASS reopened replacement and preserved UTF-8 bytes", flush=True)
            return

        capture("open")
        append_line("Saved")
        if reload or compare:
            wait_for("unsaved change badge", lambda: dirty_badge(capture("edited")))
        key("Super_L+s")
        saved = original + b"\nSaved"
        # A visible plain text buffer can accept edits while services are
        # still starting. Measure the write separately from badge removal.
        started = time.monotonic()
        try:
            wait_for("initial save", lambda: page.exists() and page.read_bytes() == saved,
                     60 if plain else 20)
        except TimeoutError as error:
            # The temporary profile disappears when the test exits. Preserve
            # the visible save state and distinguish stalled from partial writes.
            actual = page.read_bytes() if page.exists() else None
            if screenshots:
                capture("save-timeout")
            raise TimeoutError(f"initial save: expected {saved!r}, found {actual!r}") from error
        print(f"Initial save reached disk in {time.monotonic() - started:.1f}s", flush=True)
        if reload or compare:
            # File bytes can be visible before the model finishes saving.
            wait_for("editor save completion", lambda: not dirty_badge(capture("saving")), 60)
            print(f"Editor marked clean in {time.monotonic() - started:.1f}s", flush=True)
        wait_for("saved line on screen", lambda: "saved" in screen_text("saved"))
        print("PASS initial UTF-8 save", flush=True)

        if reload:
            # An atomic save replaces the inode. Check that the next write
            # to its replacement also reaches the editor.
            for word, atomic in [("Rivers", False), ("Mountains", True), ("Forests", False)]:
                target = page.with_suffix(".tmp") if atomic else page
                expected = saved.replace(b"Plan", word.encode())
                target.write_bytes(expected)
                if atomic:
                    target.replace(page)

                def update_visible():
                    if page.read_bytes() != expected:
                        raise RuntimeError(f"Disk contents changed after the update to {word}")
                    return word.lower() in screen_text(word)

                wait_for(f"external update to {word}", update_visible)
                print(f"PASS external update to {word}", flush=True)

            # A stale editor can display an update but save the previous model.
            # Check the bytes of a new edit against the last external version.
            append_line("Reviewed")
            wait_for("edit after reload", lambda: dirty_badge(capture("review")))
            key("Super_L+s")
            final = expected + b"\nReviewed"
            wait_for("save after reload", lambda: page.exists() and page.read_bytes() == final)
            wait_for("final save completion", lambda: not dirty_badge(capture("final")), 60)
            if page.read_bytes() != final:
                raise RuntimeError("Final save did not retain the external changes")
            print("PASS local save preserved the reloaded UTF-8 document", flush=True)
            if not compare:
                return
            saved = final

        # Modify the disk copy only after the local buffer is dirty.
        if compare:
            # Use a single marker so a delayed Return cannot change the
            # document shape between the local edit and the comparison.
            key("Super_L+Down")
            subprocess.run(["xdotool", "type", "--delay", "110", "Local"], check=True, timeout=5)
        else:
            append_line("Local")
        wait_for("local edit on screen", lambda: "local" in screen_text("local"))
        if compare:
            wait_for("dirty local buffer", lambda: dirty_badge(capture("local")))
        # This VSCodium build checks the new size against the old etag
        # using the old mtime. A same-size change can bypass the warning.
        local_heading = "Forests" if reload else "Plan"
        disk_heading = "External version"
        if same_size:
            disk_heading = "Valleys" if reload else "Lake"
        external = saved.replace(local_heading.encode(), disk_heading.encode(), 1)
        if page.read_bytes() != saved:
            raise RuntimeError("Disk contents changed before the external edit")
        if reload:
            replacement = page.with_suffix(".tmp")
            replacement.write_bytes(external)
            replacement.replace(page)
        else:
            page.write_bytes(external)
        if page.read_bytes() != external:
            raise RuntimeError("External edit did not reach disk before saving")
        print(f"External edit: {len(saved)} -> {len(external)} bytes", flush=True)
        if compare_saved:
            compare_with_saved()
        else:
            key("Super_L+s")
            wait_for("newer file warning", conflict_visible, 60)
            if page.read_bytes() != external:
                raise RuntimeError("The editor overwrote the external version")
            print("PASS conflict warning and unchanged external bytes", flush=True)
            if compare:
                button = wait_for("Compare action", lambda: compare_button(capture("warning")))
                subprocess.run(["xdotool", "mousemove", "--window", window, *map(str, button),
                                "click", "1"], check=True, timeout=5)

        if compare:
            def both_versions():
                left, right = conflict_panes(capture("compare"))
                if page.read_bytes() != external:
                    raise RuntimeError("Comparing versions changed the external file")
                marker = "reviewedlocal" if reload else "savedlocal"
                return (disk_heading.lower() in left and "local" not in left
                        and local_heading.lower() in right and marker in right.replace(" ", ""))

            wait_for("both versions in conflict editor", both_versions, 120)
            print("PASS conflict editor displayed both versions and preserved disk bytes", flush=True)
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("app", type=Path)
    parser.add_argument("--screenshots", type=Path)
    parser.add_argument("--plain-text", action="store_true", help="use notes.txt instead of index.html")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--explorer", action="store_true", help="open a project and watch an imported directory")
    mode.add_argument("--compare", action="store_true", help="open a plain text conflict diff after a clean initial save")
    mode.add_argument("--compare-saved", action="store_true", help="compare the dirty buffer with disk before saving")
    mode.add_argument("--paste-draft", action="store_true", help="paste from another X11 client and save")
    mode.add_argument("--save-as", action="store_true", help="save a dirty draft separately via Zenity")
    mode.add_argument("--copy-draft", action="store_true", help="copy a dirty draft to the private display")
    parser.add_argument("--revise", action="store_true", help="edit a backed-up draft again before interruption")
    mode.add_argument("--recover", action="store_true", help="restore and save a draft after interruption")
    mode.add_argument("--reopen", action="store_true", help="reopen a tab after replacing its file")
    parser.add_argument("--reload", action="store_true", help="check in-place and atomic external saves")
    parser.add_argument("--same-size", action="store_true", help="check equal-length edits in either comparison mode")
    parser.add_argument("--vscode", action="store_true", help="run the paste test with Visual Studio Code")
    parser.add_argument("--changed-on-disk", action="store_true", help="replace the file before recovery and compare without saving")
    parser.add_argument("--cancel-first", action="store_true", help="cancel Save As, retry and edit the saved copy")
    args = parser.parse_args()
    if args.cancel_first and not args.save_as:
        parser.error("--cancel-first requires --save-as")
    if args.changed_on_disk and not args.recover:
        parser.error("--changed-on-disk requires --recover")
    if args.explorer and (args.reload or args.plain_text):
        parser.error("--explorer requires a project instead of a plain text file")
    if args.vscode and not args.paste_draft:
        parser.error("--vscode requires --paste-draft")
    if args.same_size and not (args.compare or args.compare_saved):
        parser.error("--same-size requires --compare or --compare-saved")
    if args.paste_draft and args.reload:
        parser.error("--paste-draft and --reload cannot be combined")
    if args.save_as and args.reload:
        parser.error("--save-as and --reload cannot be combined")
    if args.copy_draft and args.reload:
        parser.error("--copy-draft and --reload cannot be combined")
    if args.revise and not args.recover:
        parser.error("--revise requires --recover")
    if args.recover and args.reload:
        parser.error("--recover and --reload cannot be combined")
    if args.reopen and args.reload:
        parser.error("--reopen and --reload cannot be combined")
    if args.screenshots:
        args.screenshots.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        check_editor(args.perry.resolve(), args.app.resolve(), Path(directory), args.screenshots,
                     reload=args.reload, reopen=args.reopen, plain_text=args.plain_text, compare=args.compare,
                     same_size=args.same_size, recover=args.recover, compare_saved=args.compare_saved,
                     copy_draft=args.copy_draft, paste_draft=args.paste_draft, vscode=args.vscode,
                     explorer=args.explorer, revise=args.revise, changed_on_disk=args.changed_on_disk,
                     save_as=args.save_as, cancel_first=args.cancel_first)
