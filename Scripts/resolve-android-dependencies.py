#!/usr/bin/env python3
"""Fetches Maven artifacts and the dependencies they declare, for an app built without Gradle.

Usage: resolve-android-dependencies.py <directory> <group:artifact:version>...

For each artifact, and what its POM lists (compile and runtime scope, not optional; the highest version of an
artifact wins), the .aar or .jar is downloaded from Google's Maven or Maven Central, checked against the
repository's SHA-1, and taken apart into <directory>:

    classes-<n>.jar      the classes
    res-<n>/             the resources of an .aar
    manifest-<n>.xml     the .aar's manifest

and <directory>/index.json lists them, with each .aar's package. Run with python3 -I.
"""
import hashlib, json, os, re, sys, urllib.request, urllib.error, zipfile
import xml.etree.ElementTree as ET

# Kotlin 1.8 and later have these in kotlin-stdlib itself: both would define its classes.
MERGED = {("org.jetbrains.kotlin", "kotlin-stdlib-common"), ("org.jetbrains.kotlin", "kotlin-stdlib-jdk7"), ("org.jetbrains.kotlin", "kotlin-stdlib-jdk8")}
REPOSITORIES = ["https://maven.google.com", "https://repo1.maven.org/maven2"]


def fetch(path):
    for repository in REPOSITORIES:
        try:
            with urllib.request.urlopen(f"{repository}/{path}") as response:
                return repository, response.read()
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
    return None, None


def checked(path):
    repository, data = fetch(path)
    if data is None:
        return None
    with urllib.request.urlopen(f"{repository}/{path}.sha1") as response:
        expected = response.read().decode().split()[0]
    if hashlib.sha1(data).hexdigest() != expected:
        sys.exit(f"{path}: the checksum is not the repository's")
    return data


def version_key(version):
    return [int(part) if part.isdigit() else part for part in re.split(r"[.\-]", version)]


def pom_dependencies(group, artifact, version):
    path = f"{group.replace('.', '/')}/{artifact}/{version}/{artifact}-{version}.pom"
    _, data = fetch(path)
    if data is None:
        return None, []
    root = ET.fromstring(re.sub(rb'xmlns="[^"]+"', b"", data, count=1))
    packaging = (root.findtext("packaging") or "jar").strip()
    properties = {"project.version": version, "project.groupId": group}
    for node in root.findall("properties/*"):
        properties[node.tag] = (node.text or "").strip()
    def substitute(text):
        return re.sub(r"\$\{([^}]+)\}", lambda match: properties.get(match.group(1), match.group(0)), text or "").strip()
    found = []
    for dependency in root.findall("dependencies/dependency"):
        if (dependency.findtext("scope") or "compile").strip() not in ("compile", "runtime"):
            continue
        if (dependency.findtext("optional") or "").strip() == "true":
            continue
        dgroup, dartifact, dversion = (substitute(dependency.findtext(tag)) for tag in ("groupId", "artifactId", "version"))
        if dversion and "${" not in dversion:
            found.append((dgroup, dartifact, dversion.strip("[]()").split(",")[0]))
    return packaging, found


def main():
    out = sys.argv[1]
    wanted = {}
    queue = [tuple(argument.split(":")) for argument in sys.argv[2:]]
    seen = set()
    while queue:
        group, artifact, version = queue.pop(0)
        key = (group, artifact)
        if key in MERGED:
            continue
        if key in wanted and version_key(wanted[key]) >= version_key(version):
            continue
        wanted[key] = version
        packaging, dependencies = pom_dependencies(group, artifact, version)
        for dependency in dependencies:
            queue.append(dependency)
    os.makedirs(out, exist_ok=True)
    index = []
    for number, ((group, artifact), version) in enumerate(sorted(wanted.items())):
        base = f"{group.replace('.', '/')}/{artifact}/{version}/{artifact}-{version}"
        cache = os.path.join(out, "downloads")
        os.makedirs(cache, exist_ok=True)
        entry = {"artifact": f"{group}:{artifact}:{version}"}
        for extension in ("aar", "jar"):
            file = os.path.join(cache, f"{artifact}-{version}.{extension}")
            data = open(file, "rb").read() if os.path.exists(file) else checked(f"{base}.{extension}")
            if data is None:
                continue
            open(file, "wb").write(data)
            if extension == "jar":
                open(os.path.join(out, f"classes-{number}.jar"), "wb").write(data)
            else:
                with zipfile.ZipFile(file) as archive:
                    names = archive.namelist()
                    if "classes.jar" in names:
                        open(os.path.join(out, f"classes-{number}.jar"), "wb").write(archive.read("classes.jar"))
                    manifest = archive.read("AndroidManifest.xml")
                    open(os.path.join(out, f"manifest-{number}.xml"), "wb").write(manifest)
                    match = re.search(rb'package="([^"]+)"', manifest)
                    entry["package"] = match.group(1).decode() if match else None
                    if any(name.startswith("res/") and not name.endswith("/") for name in names):
                        for name in names:
                            if name.startswith("res/") and not name.endswith("/"):
                                target = os.path.join(out, f"res-{number}", name[4:])
                                os.makedirs(os.path.dirname(target), exist_ok=True)
                                open(target, "wb").write(archive.read(name))
                        entry["res"] = f"res-{number}"
                    for name in names:
                        if name.startswith("jni/arm64-v8a/") and name.endswith(".so"):
                            target = os.path.join(out, "lib", os.path.basename(name))
                            os.makedirs(os.path.dirname(target), exist_ok=True)
                            open(target, "wb").write(archive.read(name))
            entry["number"] = number
            entry["type"] = extension
            break
        else:
            print(f"{group}:{artifact}:{version}: no .aar or .jar (a Kotlin Multiplatform or BOM artifact?)", file=sys.stderr)
        index.append(entry)
    json.dump(index, open(os.path.join(out, "index.json"), "w"), indent=1)
    print(f"{len(index)} artifacts in {out}")


main()
