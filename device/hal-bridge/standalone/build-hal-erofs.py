#!/usr/bin/env python3
"""Package the native Marble HAL closure from the pinned, extracted Lineage OTA."""
import argparse
import base64
from collections import Counter, defaultdict, deque
from contextlib import contextmanager
from fnmatch import fnmatchcase
import fcntl
import hashlib
import json
import mmap
import os
from pathlib import Path, PurePosixPath
import posixpath
import re
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import uuid
import zipfile

BLOCK = 4096
LIBRARY_LITERAL = re.compile(
    rb"\x00((?:/(?:vendor|system|system_ext|apex)/)?[a-zA-Z0-9_+@.,/-]{2,240}\.so(?:\.[0-9]+)?)(?=\x00)"
)
DYNAMIC = re.compile(r"\((NEEDED|RUNPATH|RPATH)\).*?\[([^]]+)\]")
INTERPRETER = re.compile(r"Requesting program interpreter: ([^\]]+)")


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def match_path(path, pattern):
    parts = path.split("/")
    return any(fnmatchcase("/".join(parts[:n]), pattern) for n in range(1, len(parts) + 1))


def command(*args):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE).stdout


class Closure:
    def __init__(self, ota, spec, apex_files):
        self.ota = ota
        self.spec = spec
        self.apex_files = apex_files
        self.selected = defaultdict(set)
        self.queue = deque()
        self.elf = {}
        self.edges = {}
        self.external_links = {}
        self.unresolved = set()
        self.literal_edges = set()
        self.library_paths = list(dict.fromkeys(
            spec["loader_paths"]["camera_radio"] + spec["loader_paths"]["default"]
        ))
        self.chroot_prefix = {"system": "system/system", "vendor": "vendor", "system_ext": "system_ext"}
        self.excluded = spec["exclude"]

    def source(self, name):
        return self.apex_files.get(name, self.ota / name)

    def excluded_path(self, name):
        return any(match_path(name, pattern) for pattern in self.excluded)

    def android_to_ota(self, name):
        name = posixpath.normpath(name)
        for alias, target in self.spec["runtime_aliases"].items():
            if name == alias or name.startswith(alias + "/"):
                name = target + name[len(alias):]
                break
        part, _, relative = name.lstrip("/").partition("/")
        if part in self.chroot_prefix:
            return posixpath.join(self.chroot_prefix[part], relative).rstrip("/")
        return None

    def ota_to_android(self, name):
        for part, prefix in self.chroot_prefix.items():
            if name == prefix or name.startswith(prefix + "/"):
                return f"/{part}" + name[len(prefix):]
        raise ValueError(f"Path outside the Android view: {name}")

    def link_target(self, name):
        link = os.readlink(self.source(name))
        if not link.startswith("/"):
            return posixpath.normpath(posixpath.join(posixpath.dirname(name), link))
        target = self.android_to_ota(link)
        if target:
            return target
        if any(link == root or link.startswith(root + "/") for root in self.spec["external_links"]):
            self.external_links[name] = link
            return None
        raise ValueError(f"{name}: unexpected external symlink {link}")

    def add(self, name, reason):
        path = PurePosixPath(name)
        if path.as_posix() != name or path.is_absolute() or ".." in path.parts or path.parts[0] not in self.chroot_prefix:
            raise ValueError(f"Invalid closure path {name}")
        if self.excluded_path(name):
            raise ValueError(f"Required path excluded: {name} ({reason})")
        file = self.source(name)
        if not os.path.lexists(file):
            raise ValueError(f"Missing {name} ({reason})")
        if not self.selected[name]:
            self.queue.append(name)
        self.selected[name].add(reason)
        if len(path.parts) > 1:
            parent = str(path.parent)
            if (self.ota / parent).is_symlink():
                raise ValueError(f"Symlink parent must be resolved explicitly: {name}")
            if parent not in self.selected:
                self.add(parent, "parent")

    def seed(self, pattern, reason):
        matches = sorted(self.ota.glob(pattern))
        if not matches:
            raise ValueError(f"Unmatched required {pattern} ({reason})")
        for file in matches:
            name = file.relative_to(self.ota).as_posix()
            self.add(name, reason)
            if file.is_symlink() or not file.is_dir():
                continue
            for root, dirs, files in os.walk(file, followlinks=False):
                children = sorted(dirs + files)
                dirs[:] = [d for d in sorted(dirs)
                           if not self.excluded_path((Path(root) / d).relative_to(self.ota).as_posix())]
                for child in children:
                    rel = (Path(root) / child).relative_to(self.ota).as_posix()
                    if not self.excluded_path(rel):
                        self.add(rel, reason)

    def resolved(self, name):
        seen = set()
        while (self.source(name)).is_symlink():
            if name in seen:
                raise ValueError(f"Symlink loop at {name}")
            seen.add(name)
            name = self.link_target(name)
            if name is None:
                return None
        return name

    def find_library(self, machine, dependency, paths):
        for directory in paths:
            if dependency.startswith("/"):
                candidate = self.android_to_ota(dependency)
            else:
                candidate = self.android_to_ota(posixpath.join(directory, dependency))
            if candidate is None or not os.path.lexists(self.source(candidate)):
                continue
            real = self.resolved(candidate)
            if real and (self.source(real)).is_file() and self.machine(self.source(real)) == machine:
                return candidate
        return None

    @staticmethod
    def machine(file):
        with file.open("rb") as stream:
            header = stream.read(20)
        if header.startswith(b"\x7fELF") and len(header) == 20 and header[5] == 1:
            return header[4], struct.unpack_from("<H", header, 18)[0]
        return None

    def inspect(self, name):
        file = self.source(name)
        machine = self.machine(file)
        if machine not in ((2, 183), (1, 40)):
            return
        # Qualcomm MDT/split segments may have an ELF header but are firmware, not Bionic.
        if name.startswith(("vendor/firmware/", "vendor/lib/rfsa/")):
            return
        dynamic = command("readelf", "-W", "-d", "-l", file)
        origin = posixpath.dirname(self.ota_to_android(name))
        fields = defaultdict(list)
        for key, value in DYNAMIC.findall(dynamic):
            fields[key].append(value)
        extra = [
            path.replace("${ORIGIN}", origin).replace("$ORIGIN", origin)
            for value in fields["RUNPATH"] + fields["RPATH"]
            for path in value.split(":") if path
        ]
        paths = self.library_paths + extra
        if machine == (1, 40):
            paths = [path.replace("/lib64", "/lib") for path in paths]
        edges = {}
        interpreter = INTERPRETER.search(dynamic)
        if interpreter:
            path = interpreter.group(1)
            target = self.android_to_ota(path)
            if not target or not os.path.lexists(self.source(target)):
                raise ValueError(f"{name}: absent ELF interpreter {path}")
            self.add(target, f"PT_INTERP:{name}")
        for dependency in fields["NEEDED"]:
            target = self.find_library(machine, dependency, paths)
            if target is None:
                self.unresolved.add((name, dependency))
            else:
                edges[dependency] = target
                self.add(target, f"DT_NEEDED:{name}")
        self.edges[name] = edges
        self.elf[name] = machine

        if not name.startswith("vendor/"):
            return
        # Stock binaries also ship strings for optional features of other devices and OS
        # services. Keep stock candidates that are actually present on this exact OTA.
        # Required hardware lookups and constructed plugin names are seeded in the spec.
        with file.open("rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
            literals = {item.decode("ascii") for item in LIBRARY_LITERAL.findall(data)}
        for literal in sorted(literals - set(fields["NEEDED"])):
            plugin_dirs = paths + ["/vendor/lib64/hw", origin, "/vendor/lib64/camera/components",
                                   "/vendor/lib64/camera/plugins", "/vendor/lib64/soundfx"]
            target = self.find_library(machine, literal, plugin_dirs)
            if target and target != name and not self.excluded_path(target):
                self.literal_edges.add((name, literal, target))
                self.add(target, f"ELF_LITERAL:{name}")

    def collect(self):
        prop = (self.ota / "system/system/build.prop").read_text()
        identity = self.spec["source_identity"]
        if f"ro.lineage.version={identity}" not in prop.splitlines():
            raise ValueError(f"OTA does not identify as {identity}")
        for domain, fields in self.spec["domains"].items():
            for kind in ("entrypoints", "plugins", "assets"):
                for path in fields[kind]:
                    self.seed(path, f"{domain}:{kind}")
        for source, pins in self.spec["pinned_inputs"].items():
            for name, expected in pins.items():
                self.add(name, f"pin:{source}")
                if digest(self.source(name)) != expected:
                    raise ValueError(f"Changed stock content {name} ({source})")
        for name in self.apex_files:
            self.add(name, "camera_graphics:stock-native-icu-from-i18n-apex")
        while self.queue:
            name = self.queue.popleft()
            path = self.source(name)
            mode = path.lstat().st_mode
            if stat.S_ISLNK(mode):
                self.resolved(name)
                target = self.link_target(name)
                if target is not None:
                    self.add(target, f"symlink:{name}")
            elif stat.S_ISREG(mode):
                if path.suffix.lower() in {".apk", ".apex", ".capex", ".jar", ".dex", ".oat", ".odex", ".vdex", ".art"}:
                    raise ValueError(f"Managed Android app/runtime content selected: {name}")
                self.inspect(name)
            elif not stat.S_ISDIR(mode):
                raise ValueError(f"Unexpected special inode {name}")
        if self.unresolved:
            raise ValueError("Unresolved DT_NEEDED entries:\n" + "\n".join(
                f"{file}: {library}" for file, library in sorted(self.unresolved)
            ))

    def write_inventory(self, out):
        catalog = {}
        with (out / "closure-manifest.txt").open("w") as stream:
            stream.write("# type mode uid gid size sha256 path [symlink target]\n")
            for name in sorted(self.selected):
                path = self.source(name)
                info = path.lstat()
                if path.is_symlink():
                    kind, value, size = "l", os.readlink(path), 0
                    sha = hashlib.sha256(os.fsencode(value)).hexdigest()
                elif path.is_dir():
                    kind, value, size, sha = "d", None, 0, "-"
                else:
                    kind, value, size, sha = "f", None, info.st_size, digest(path)
                attrs = {attr: base64.b64encode(os.getxattr(path, attr, follow_symlinks=False)).decode("ascii")
                         for attr in sorted(os.listxattr(path, follow_symlinks=False))}
                entry = f"{kind} {stat.S_IMODE(info.st_mode):04o} {info.st_uid} {info.st_gid} {size} {sha} {name}"
                stream.write(entry + ("" if value is None else f" -> {value}") + "\n")
                catalog[name] = {"entry": entry, "link": value, "xattrs_base64": attrs,
                                 "included_by": sorted(self.selected[name])}
        audit = {"source_profile": self.spec["source_profile"], "paths": catalog, "elf_dependencies": self.edges,
                 "literal_plugin_matches": sorted(self.literal_edges), "external_links": self.external_links}
        (out / "closure-audit.json").write_text(json.dumps(audit, sort_keys=True, indent=2) + "\n")
        return catalog

    def write_tar(self, target, catalog):
        with tarfile.open(target, "w", format=tarfile.PAX_FORMAT) as archive:
            root = tarfile.TarInfo(".")
            root.type, root.mode = tarfile.DIRTYPE, 0o755
            archive.addfile(root)
            for name, metadata in catalog.items():
                path = self.source(name)
                item = archive.gettarinfo(str(path), name)
                item.mtime = 0
                item.uname = item.gname = ""
                for attr, value in metadata["xattrs_base64"].items():
                    raw = base64.b64decode(value)
                    item.pax_headers["SCHILY.xattr." + attr] = raw.decode("utf-8", "surrogateescape")
                if item.isfile():
                    with path.open("rb") as stream:
                        archive.addfile(item, stream)
                else:
                    archive.addfile(item)


@contextmanager
def native_icu(ota, spec, out):
    icu = spec["native_apex"]
    with tempfile.TemporaryDirectory(dir=out, prefix=".apex-") as temp:
        work = Path(temp)
        with zipfile.ZipFile(ota / icu["archive"]) as archive:
            payload = Path(archive.extract("apex_payload.img", work))
        root = work / "mount"
        root.mkdir()
        command("mount", "-t", "ext4", "-o", "loop,ro,noload,nodev,nosuid,noexec", payload, root)
        try:
            yield {destination: root / source for source, destination in icu["export"].items()}
        finally:
            command("umount", root)


def verify_inode_metadata(image, root, catalog):
    root.mkdir()
    command("mount", "-t", "erofs", "-o", "loop,ro,nodev,nosuid", image, root)
    try:
        for name, metadata in catalog.items():
            path = root / name
            info = path.lstat()
            _, mode, uid, gid, *_ = metadata["entry"].split()
            actual = (stat.S_IMODE(info.st_mode), info.st_uid, info.st_gid, info.st_mtime_ns)
            expected = (int(mode, 8), int(uid), int(gid), 0)
            if actual != expected:
                raise ValueError(f"EROFS inode metadata mismatch: {name}: {actual} != {expected}")
            for attr, value in metadata["xattrs_base64"].items():
                if os.getxattr(path, attr, follow_symlinks=False) != base64.b64decode(value):
                    raise ValueError(f"EROFS xattr mismatch: {name}: {attr}")
    finally:
        command("umount", root)
        root.rmdir()


def build_outputs(args, spec, closure):
    closure.collect()
    with tempfile.TemporaryDirectory(dir=args.out_dir, prefix=".build-") as temp:
        work = Path(temp)
        catalog = closure.write_inventory(work)
        archive = work / "content.tar"
        closure.write_tar(archive, catalog)
        source_digest = digest(work / "closure-audit.json")
        image_uuid = str(uuid.uuid5(uuid.NAMESPACE_URL, f"marble-hal:{source_digest}"))
        image = work / "marble-hal.erofs"
        tree = work / "marble-hal.verity"
        print(command("mkfs.erofs", "-zlz4hc", "-b4096", "-T0", "-U" + image_uuid,
                      "-L", "marble-hal", "--tar=f", image, archive), end="")
        archive.unlink()
        verify_inode_metadata(image, work / "verify-mount", catalog)
        blocks = (image.stat().st_size + BLOCK - 1) // BLOCK
        with image.open("r+b") as stream:
            stream.truncate(blocks * BLOCK)
        image_digest = digest(image)
        salt = hashlib.sha256(f"marble-hal:verity:v1:{image_digest}".encode("ascii")).hexdigest()
        tree.touch()
        options = ("--no-superblock", "--format=1", "--data-block-size=4096", "--hash-block-size=4096",
                   "--hash=sha256", f"--data-blocks={blocks}", f"--salt={salt}")
        result = command("veritysetup", "format", *options, image, tree)
        print(result, end="")
        root_hash = re.search(r"^Root hash:\s+([0-9a-f]{64})$", result, re.MULTILINE)[1]
        command("veritysetup", "verify", *options, image, tree, root_hash)
        manifest = {
            "FORMAT_VERSION": 1, "FSTYPE": "erofs", "DATA_BLOCK_SIZE": BLOCK, "HASH_BLOCK_SIZE": BLOCK,
            "DATA_BLOCKS": blocks, "DATA_SECTORS": blocks * 8, "HASH_ALG": "sha256", "ROOT_HASH": root_hash,
            "SALT": salt, "EROFS_SHA256": image_digest, "VERITY_SHA256": digest(tree),
            "SOURCE_PROFILE": spec["source_profile"],
        }
        (work / "marble-hal.manifest").write_text("".join(f"{k}={v}\n" for k, v in manifest.items()), encoding="ascii")
        files = sorted(work.iterdir())
        manifest_path = work / "marble-hal.manifest"
        (work / "SHA256SUMS").write_text("".join(f"{digest(path)}  {path.name}\n" for path in files))
        for path in files:
            if path != manifest_path:
                path.replace(args.out_dir / path.name)
        manifest_path.replace(args.out_dir / manifest_path.name)
        (work / "SHA256SUMS").replace(args.out_dir / "SHA256SUMS")
    owners = Counter((value["entry"].split()[2], value["entry"].split()[3]) for value in catalog.values())
    print(f"closure_paths={len(catalog)} elf={len(closure.elf)} dt_needed={sum(map(len, closure.edges.values()))}"
          f" literal_plugin_edges={len(closure.literal_edges)} runtime_links={len(closure.external_links)}")
    print("inode_owners=" + ",".join(f"{uid}:{gid}={count}" for (uid, gid), count in sorted(owners.items())))
    print(f"erofs_bytes={blocks * BLOCK} verity_bytes={(args.out_dir / tree.name).stat().st_size}")


def build(args):
    spec = json.loads(args.spec.read_text())
    args.out_dir.mkdir(parents=True, exist_ok=True)
    ota = args.ota_dir.resolve(strict=True)
    with (args.out_dir / ".build.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with native_icu(ota, spec, args.out_dir) as files:
            build_outputs(args, spec, Closure(ota, spec, files))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ota-dir", required=True, type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--spec", type=Path, default=Path(__file__).with_name("closure-spec.json"))
    args = parser.parse_args()
    os.environ["LC_ALL"] = "C"
    try:
        build(args)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"build-hal-erofs: {error}")


if __name__ == "__main__":
    main()
