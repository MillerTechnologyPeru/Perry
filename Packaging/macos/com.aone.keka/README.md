# Keka on Linux

Tested with Keka 1.6.8 for Intel macOS on x86_64 Debian 13, using
Thunar on X11. The desktop entry offers Keka for ZIP, compressed tar
(.tar.gz) and 7z files. The launcher passes one local file to AppKit.
It also starts Keka without a file. A colon in a path is unsupported
because Perry treats it as a separator between files.

## Setup

Build Perry in debug mode and put your copy of Keka at
`~/Applications/Keka.app`. Make sure `~/.local/bin` is on the desktop
session's PATH. From the checkout root, run the following commands.
Check for an existing desktop entry first. If Perry generated one
when you ran Keka, back it up and move it aside before installing.

```sh
package="$PWD/Packaging/macos/com.aone.keka/linux"
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
mkdir -p "$HOME/.local/bin" "$apps"
ln -s "$package/run.sh" "$HOME/.local/bin/com.aone.keka"
cp -n "$package/com.aone.keka.desktop" "$apps/"
update-desktop-database "$apps"
gio mime application/zip
```

Right-click an archive in Thunar and choose Open With Keka. Select
the destination in the extraction dialog. To see the extracted folder
selected automatically, use a session with busctl and a file manager
that implements org.freedesktop.FileManager1.

The launcher finds the checkout through its symlink. To use other
locations, set `PERRY_ROOT` to the checkout and `GAME` to the absolute
path of Keka.app in the desktop session. The launcher defaults to
`PERRY_OS_VERSION=14.5`. The compatibility test used a scripted Zenity
destination in an isolated profile.
