"""Plan or assemble the unsigned, self-contained standalone APK."""

from __future__ import annotations

import argparse
from contextlib import ExitStack, nullcontext
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zipfile
import zlib

if __package__:
    from . import package_apk as apk
    from . import build_host, native_manifest, project_inputs
else:
    import package_apk as apk
    import build_host
    import native_manifest
    import project_inputs


ROOT = project_inputs.ROOT
RESOURCE_VERSION = project_inputs.RESOURCE_VERSION
PACKAGE = "dev.fallstar.standalone"
LABEL = "星落单机版"
LAUNCHER = native_manifest.NATIVE_ACTIVITY
APPLICATION = "com.ano.gshell.AnoApplication"
HOST_ENTRY = PACKAGE + ".NativeBootstrap"
BRIDGE = PACKAGE + ".NativeBridge"
REMOVE_PERMISSIONS = native_manifest.REMOVE_PERMISSIONS
PLAYERASSETS_UPDATABLE = False
SDK_CONFIG = "assets/pnsdk/config.json"
SDK_TERM_METHOD = "none"
STUB_RESOURCE = project_inputs.LOGIN_BUNDLE
STAGE_MANIFEST = project_inputs.STAGE_MANIFEST
MANIFEST_ASSET = "assets/offline/manifest.json"
SEED_ASSET = "assets/offline/local-seed.json"
HOST_DEX_ASSET = "assets/offline/host.dex"
BOOTSTRAP_LIBRARY = f"lib{native_manifest.NATIVE_LIBRARY}.so"
NATIVE_ABIS = {"arm64-v8a": (2, 183), "armeabi-v7a": (1, 40)}
ORIGINAL_DEX = {"classes.dex", *(f"classes{index}.dex" for index in range(2, 7))}
RUNTIME_PATHS = {
    "entry.lua": ("offline/runtime/o", "o"),
    **{name: (f"offline/runtime/{name}", f"StarfallStandalone/lua/{name}") for name in
       ("StandaloneBootstrap.lua", "StandaloneStore.lua", "StandaloneJson.lua")},
}
STAGE_PATH = re.compile(r"(PlayerAssets|Bundles)/[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)+")
JSON_STRUCTURE_TOKENS = re.compile(apk.JSON_STRING.pattern + rb"|[{}\[\]]")
JSON_STRING_VALUE = re.compile(rb"[ \t\r\n]*:[ \t\r\n]*(" + apk.JSON_STRING.pattern + rb")")
DEX_INDEX_WIDTHS = {0: 112, 1: 4, 2: 4, 3: 12, 4: 8, 5: 8, 6: 32, 7: 4, 8: 8}
DEX_DATA_SECTIONS = {*range(0x1000, 0x1004), *range(0x2000, 0x2007), 0xF000}
DEX_WORD_ALIGNED_SECTIONS = {*DEX_INDEX_WIDTHS, *range(0x1000, 0x1004), 0x2001, 0x2006, 0xF000}


@dataclass(frozen=True)
class ReleaseInputs:
    project: Path
    source: Path
    stage_root: Path
    stub: Path
    host_dex: Path
    player_assets_from_apk: bool = False


@dataclass(frozen=True)
class FixedInputs:
    source_bytes: int
    source_sha256: str
    player_files: int
    player_bytes: int
    bundle_files: int
    bundle_bytes: int
    stub_bytes: int
    original_native_files: int


def production_inputs() -> ReleaseInputs:
    return ReleaseInputs(
        ROOT, project_inputs.CACHE_ROOT / project_inputs.APK_NAME,
        project_inputs.resource_root() / project_inputs.FROZEN_STAGE,
        project_inputs.CACHE_ROOT / "legacy" / Path(STUB_RESOURCE).name,
        ROOT / ".local/host/classes.dex", player_assets_from_apk=True,
    )


PRODUCTION_INPUTS = production_inputs()
PRODUCTION_IDENTITY = FixedInputs(
    *project_inputs.APK_IDENTITY,
    11, 1588042570, project_inputs.FROZEN_BUNDLES + 5, 2534071345, 7897630, 38,
)


@dataclass(frozen=True)
class StageEntry:
    name: str
    path: Path
    size: int
    md5: str
    sha256: str
    crc32: int


@dataclass(frozen=True)
class PlannedRelease:
    source: Path
    source_stamp: tuple[int, ...]
    input_files: tuple[Path, ...]
    replacements: dict[str, bytes]
    additions: dict[str, bytes | Path]
    manifest: bytes
    inventory: dict


def json_bytes(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8")


def read_json(data: bytes | str):
    return json.loads(data, object_pairs_hook=apk.unique_object, parse_constant=apk.reject_json_constant)


def descriptor(data: bytes) -> dict:
    return {"size": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def input_path(path: Path, label: str, *, within: Path | None = None) -> Path:
    try:
        resolved = path.resolve(strict=True)
    except OSError as error:
        raise ValueError(f"missing or inaccessible {label}: {path}") from error
    if within is not None and not resolved.is_relative_to(within):
        raise ValueError(f"{label} escapes its root: {path}")
    if not resolved.is_file():
        raise ValueError(f"{label} is not a regular file: {path}")
    return resolved


def hash_stream(file, *, with_md5_crc: bool = False) -> tuple[int, str, str, int]:
    sha256 = hashlib.sha256()
    md5 = hashlib.md5(usedforsecurity=False) if with_md5_crc else None
    size = crc32 = 0
    while block := file.read(apk.CHUNK):
        size += len(block)
        sha256.update(block)
        if md5 is not None:
            md5.update(block)
            crc32 = zlib.crc32(block, crc32)
    return size, sha256.hexdigest(), md5.hexdigest() if md5 is not None else "", crc32


def hash_file(path: Path, *, with_md5_crc: bool = False) -> tuple[int, str, str, int]:
    with path.open("rb") as file:
        return hash_stream(file, with_md5_crc=with_md5_crc)


def source_stamp(path: Path) -> tuple[int, ...]:
    stat = path.stat()
    return stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns


def check_source_stamp(path: Path, expected: tuple[int, ...]) -> None:
    try:
        actual = source_stamp(path)
    except OSError as error:
        raise ValueError("source APK changed or became inaccessible during the build") from error
    if actual != expected:
        raise ValueError("source APK changed during the build")


def stage_rows(data: bytes) -> dict[str, tuple[int, str]]:
    value = read_json(data)
    if (not isinstance(value, dict) or type(value.get("version")) is not int or value["version"] != 1
            or str(value.get("snapshot_timestamp")) != RESOURCE_VERSION or not isinstance(value.get("files"), list)):
        raise ValueError("invalid staging manifest schema or frozen resource version")
    rows, seen = {}, set()
    for row in value["files"]:
        if not isinstance(row, dict):
            raise ValueError("invalid stage entry")
        name, size, md5 = (row.get(key) for key in ("path", "size", "md5"))
        if not isinstance(name, str) or not STAGE_PATH.fullmatch(name):
            raise ValueError(f"invalid stage path {name!r}")
        if name.casefold() in seen:
            raise ValueError(f"duplicate stage entry {name!r}")
        if type(size) is not int or not 0 <= size <= apk.ZIP32_MAX:
            raise ValueError(f"invalid stage file size for {name!r}")
        if not isinstance(md5, str) or not re.fullmatch(r"[0-9a-f]{32}", md5):
            raise ValueError(f"invalid stage MD5 for {name!r}")
        seen.add(name.casefold())
        rows[name] = size, md5
    return rows


def read_stage(stage_root: Path, data: bytes, identity: FixedInputs, *,
               player_apk: Path | None = None) -> dict[str, StageEntry]:
    entries = {}
    with zipfile.ZipFile(player_apk) if player_apk is not None else nullcontext() as archive:
        for name, (size, md5) in sorted(stage_rows(data).items()):
            if archive is not None and name.startswith("PlayerAssets/"):
                path = player_apk
                member = archive.getinfo("assets/" + name)
                if member.file_size != size:
                    raise ValueError(f"stage file size mismatch for {name!r}")
                with archive.open(member) as stream:
                    measured = hash_stream(stream, with_md5_crc=True)
            else:
                path = input_path(stage_root / name, "stage file", within=stage_root)
                if path.stat().st_size != size:
                    raise ValueError(f"stage file size mismatch for {name!r}")
                measured = hash_file(path, with_md5_crc=True)
            actual_size, sha256, actual_md5, crc32 = measured
            if actual_size != size or actual_md5 != md5:
                raise ValueError(f"stage file size or MD5 mismatch for {name!r}")
            entries[name] = StageEntry(name, path, size, md5, sha256, crc32)
    groups = (("PlayerAssets", identity.player_files, identity.player_bytes),
              ("Bundles", identity.bundle_files, identity.bundle_bytes))
    for group, count, total in groups:
        sizes = [entry.size for entry in entries.values() if entry.name.startswith(group + "/")]
        if len(sizes) != count or sum(sizes) != total or f"{group}/versions.json" not in entries:
            raise ValueError(f"stage {group} count, total size or versions.json does not match the fixed input")
    if STUB_RESOURCE not in entries:
        raise ValueError(f"stage entry is missing for the required stub replacement: {STUB_RESOURCE}")
    return entries


def validate_seed(data: bytes) -> None:
    def integer(value: object) -> bool:
        return type(value) is int and -(1 << 63) <= value < 1 << 63

    try:
        seed = read_json(data.decode("utf-8"))
        if not isinstance(seed, dict) or type(seed.get("schema")) is not int or seed["schema"] != 1:
            raise ValueError("expected a schema 1 object")
        collections = {"cards", "items", "badges", "teams", "storyList", "scenes"}
        if (set(seed) != {"schema", "actor", "settings", *collections} or not isinstance(seed["settings"], str)
                or any(not isinstance(seed[key], list) for key in collections)):
            raise ValueError("expected the standalone profile fields")
        actor = seed["actor"]
        local_identity = {"openId": "standalone-local", "deviceId": "standalone-local",
                          "channel": "standalone", "uin": 10001}
        if (not isinstance(actor, dict) or any(actor.get(key) != value for key, value in local_identity.items())
                or not integer(actor.get("uin")) or not isinstance(actor.get("name"), str) or not actor["name"]
                or not integer(actor.get("createStamp")) or not integer(actor.get("level")) or actor["level"] < 1
                or not isinstance(actor.get("actorHead"), dict)):
            raise ValueError("expected the local standalone actor identity")
        card_fields = ("cardUid", "cardId", "level", "grade", "quality", "exp")
        card_ids = set()
        for card in seed["cards"]:
            if (not isinstance(card, dict) or not all(integer(card.get(key)) for key in card_fields)
                    or card["cardUid"] < 1 or card["level"] < 1 or card["cardUid"] in card_ids):
                raise ValueError("invalid initial card")
            card_ids.add(card["cardUid"])
        if not card_ids:
            raise ValueError("expected at least one initial card")
        scenes = seed["scenes"]
        if (not scenes or any(not isinstance(scene, dict) or not integer(scene.get("sceneType"))
                              or not integer(scene.get("currentStage")) for scene in scenes)
                or scenes[0]["sceneType"] != 1):
            raise ValueError("expected the main story scene")
    except ValueError as error:
        raise ValueError(f"invalid local seed: {error}") from error


def validate_dex_map(data: bytes, data_start: int) -> None:
    map_offset, = struct.unpack_from("<I", data, 52)
    if map_offset < data_start or map_offset % 4 or map_offset + 4 > len(data):
        raise ValueError("invalid host DEX map offset")
    count, = struct.unpack_from("<I", data, map_offset)
    start = map_offset + 4
    end = start + count * 12
    if not count or end > len(data):
        raise ValueError("invalid host DEX map length")

    sections = {}
    previous_end = 0
    for kind, reserved, size, offset in struct.iter_unpack("<HHII", memoryview(data)[start:end]):
        minimum_end = end if kind == 0x1000 else offset + size * DEX_INDEX_WIDTHS.get(kind, 1)
        if (reserved or not size or kind in sections or offset < previous_end or minimum_end > len(data)
                or kind in DEX_WORD_ALIGNED_SECTIONS and offset % 4):
            raise ValueError("invalid or overlapping host DEX map section")
        if kind in DEX_DATA_SECTIONS:
            if offset < data_start:
                raise ValueError("host DEX map data section lies outside the data area")
        elif kind not in DEX_INDEX_WIDTHS or minimum_end > data_start:
            raise ValueError("invalid host DEX map section type or index bounds")
        if kind == 0x1000 and (size, offset) != (1, map_offset):
            raise ValueError("invalid host DEX map self-reference")
        sections[kind] = size, offset
        previous_end = minimum_end

    if sections.get(0) != (1, 0) or 0x1000 not in sections:
        raise ValueError("host DEX map is missing the header or map list")
    for kind in range(1, 7):
        declared = struct.unpack_from("<II", data, 48 + kind * 8)
        if sections.get(kind, (0, 0)) != declared:
            raise ValueError("host DEX map disagrees with the header tables")


def dex_classes(data: bytes) -> set[str]:
    def u32(offset: int) -> int:
        return struct.unpack_from("<I", data, offset)[0]

    if (len(data) < 112 or not re.fullmatch(rb"dex\n03[5789]\0", data[:8]) or u32(32) != len(data)
            or u32(36) != 112 or u32(40) != 0x12345678 or u32(8) != zlib.adler32(data[12:])
            or data[12:32] != hashlib.sha1(data[32:]).digest()):
        raise ValueError("invalid host DEX header, size or checksum")

    def table(header_field: int, width: int) -> tuple[int, int]:
        count, start = struct.unpack_from("<II", data, header_field)
        if not count or start < 112 or start % 4 or start + count * width > len(data):
            raise ValueError("invalid host DEX table bounds")
        return count, start

    string_count, strings = table(56, 4)
    type_count, types = table(64, 4)
    class_count, classes = table(96, 32)
    data_size, data_start = struct.unpack_from("<II", data, 104)
    if not data_size or data_start < classes + class_count * 32 or data_start + data_size != len(data):
        raise ValueError("invalid host DEX data bounds")
    validate_dex_map(data, data_start)
    names = set()
    for index in range(class_count):
        type_index = u32(classes + index * 32)
        if type_index >= type_count:
            raise ValueError("invalid host DEX class type index")
        string_index = u32(types + type_index * 4)
        if string_index >= string_count:
            raise ValueError("invalid host DEX class descriptor index")
        offset = u32(strings + string_index * 4)
        length = re.match(rb"[\x80-\xff]{0,4}[\x00-\x7f]", data[offset:offset + 5])
        if not data_start <= offset < len(data) or length is None:
            raise ValueError("invalid host DEX class descriptor offset")
        start = offset + length.end()
        end = data.find(b"\0", start)
        encoded = data[start:end]
        expected = sum((value & 0x7F) << (index * 7) for index, value in enumerate(length[0]))
        if end < 0 or len(encoded) != expected or not re.fullmatch(rb"L[\w/$]+;", encoded):
            raise ValueError("invalid host DEX class descriptor")
        name = encoded.decode("ascii")
        if name in names:
            raise ValueError("duplicate host DEX class descriptor")
        names.add(name)
    return names


def validate_dex(path: Path, data: bytes) -> None:
    names = dex_classes(data)
    entry = "L" + HOST_ENTRY.replace(".", "/") + ";"
    required = {entry, "L" + BRIDGE.replace(".", "/") + ";"}
    prefix = "L" + PACKAGE.replace(".", "/") + "/"
    retired = {prefix + name + ";" for name in ("BootActivity", "StandaloneApplication")}
    if not required <= names or names & retired or any(not name.startswith(prefix) for name in names):
        raise ValueError("expected production standalone host DEX with no external class definitions")
    dexdump = build_host.sdk_executable(build_host.require_android_sdk() / "build-tools/35.0.0", "dexdump")
    result = subprocess.run([str(dexdump), str(path)], capture_output=True, encoding="utf-8", errors="replace")
    if result.returncode:
        raise ValueError("Android dexdump rejected the production host DEX")
    start = re.search(rf"\(in {re.escape(entry)}\)\s+name\s*:\s*'start'\s+type\s*:\s*"
                      r"'\(Landroid/app/Activity;\)V'\s+access\s*:\s*0x([0-9a-fA-F]+)", result.stdout)
    if start is None or int(start[1], 16) & 0x509 != 0x009:
        raise ValueError("host DEX must define public static NativeBootstrap.start(Activity)")


def validate_native(path: Path, data: bytes, abi: str) -> None:
    elf_class, machine = NATIVE_ABIS[abi]
    if (len(data) < 20 or data[:6] != b"\x7fELF" + bytes((elf_class, 1))
            or struct.unpack_from("<HH", data, 16) != (3, machine)):
        raise ValueError(f"invalid native bootstrap ELF class or machine for ABI {abi}")
    result = subprocess.run(["llvm-readelf", "--dyn-symbols", "--dynamic", str(path)], capture_output=True,
                            encoding="utf-8", errors="replace")
    if result.returncode:
        raise ValueError(f"llvm-readelf rejected the native bootstrap ELF for ABI {abi}")
    if not re.search(r"\bFUNC\s+GLOBAL\s+DEFAULT\s+\d+\s+ANativeActivity_onCreate\b", result.stdout):
        raise ValueError(f"native bootstrap for {abi} lacks the ANativeActivity_onCreate export")
    if not re.search(r"\(FLAGS_1\)[^\r\n]*\bNODELETE\b", result.stdout):
        raise ValueError(f"native bootstrap for {abi} lacks the ELF NODELETE flag")


def configure_sdk_terms(data: bytes) -> bytes:
    try:
        config = read_json(data.decode("utf-8-sig"))
    except ValueError as error:
        raise ValueError("invalid official SDK config UTF-8 JSON") from error
    expected = "luanch"  # The SDK in this APK uses this spelling for launch-time terms.
    if not isinstance(config, dict) or config.get("term_method") != expected:
        raise ValueError("official SDK config lacks the expected top-level term_method")

    depth = 0
    for match in JSON_STRUCTURE_TOKENS.finditer(data):
        token = match[0]
        if token in (b"{", b"["):
            depth += 1
        elif token in (b"}", b"]"):
            depth -= 1
        elif depth == 1 and json.loads(token) == "term_method":
            value = JSON_STRING_VALUE.match(data, match.end())
            if value is not None and json.loads(value[1]) == expected:
                start, end = value.span(1)
                return data[:start] + json_bytes(SDK_TERM_METHOD) + data[end:]
    raise ValueError("could not locate the top-level term_method token in the official SDK config")


def replacements_for(archive: zipfile.ZipFile, stage: dict[str, StageEntry]) -> dict[str, bytes]:
    names = set()
    for info in archive.infolist():
        name = info.orig_filename
        apk.validate_name(name)
        if name in names:
            raise ValueError(f"duplicate path in source APK: {name!r}")
        if name.casefold().removesuffix("/") == "assets/offline" or name.casefold().startswith("assets/offline/"):
            raise ValueError(f"source APK already uses a standalone asset path: {name!r}")
        names.add(name)
    if {name for name in names if re.fullmatch(r"classes\d*\.dex", name)} != ORIGINAL_DEX:
        raise ValueError("source APK must contain its six original DEX entries")
    original_assets = {name.removeprefix("assets/") for name in names
                       if name.startswith("assets/PlayerAssets/") and not name.endswith("/")}
    if original_assets != {name for name in stage if name.startswith("PlayerAssets/")}:
        raise ValueError("staged PlayerAssets paths differ from the original APK")
    for name in sorted(original_assets):
        item = stage[name]
        info = archive.getinfo("assets/" + name)
        if (info.file_size, info.CRC) != (item.size, item.crc32):
            raise ValueError(f"staged PlayerAssets metadata differs from the original APK: {name!r}")
    if descriptor(archive.read("assets/PlayerAssets/versions.json"))["sha256"] != stage["PlayerAssets/versions.json"].sha256:
        raise ValueError("PlayerAssets/versions.json differs from the original APK")
    manifest = archive.read(apk.MANIFEST)
    original_package = apk.BinaryManifest(manifest).package_name()
    return {
        apk.MANIFEST: native_manifest.rewrite_native_manifest(manifest, PACKAGE, LABEL),
        apk.RESOURCE_TABLE: apk.rewrite_resource_table(archive.read(apk.RESOURCE_TABLE), original_package, PACKAGE),
        apk.PLAYERASSETS: apk.override_playerassets(archive.read(apk.PLAYERASSETS), PLAYERASSETS_UPDATABLE),
        SDK_CONFIG: configure_sdk_terms(archive.read(SDK_CONFIG)),
    }


def projected_entries(raw, archive: zipfile.ZipFile, replacements: dict[str, bytes], additions: dict[str, dict]):
    """Use the packager's header rules for an exact unsigned ZIP32 projection."""
    if collisions := additions.keys() & set(archive.namelist()):
        raise ValueError(f"planned additions collide with the source APK: {sorted(collisions)}")
    local_size = central_size = 0
    entries = []

    def record(info: zipfile.ZipInfo, local_extra: bytes, row: dict) -> None:
        nonlocal local_size, central_size
        name_size = len(apk.encoded_name(info))
        local_size += apk.LOCAL.size + name_size + len(local_extra) + row["compressedSize"]
        central_size += apk.CENTRAL.size + name_size + len(info.extra) + len(info.comment)
        apk.check_zip32(local_size, central_size, row["size"], row["compressedSize"])
        entries.append(row)

    for original in archive.infolist():
        name = original.filename
        if apk.old_signature(name):
            continue
        info = apk.unchanged_info(original, local_size)
        item = {"path": name, "source": "original", "size": info.file_size, "compressedSize": info.compress_size,
                "crc32": f"{info.CRC:08x}"}
        if name in replacements:
            payload = replacements[name]
            compressed = zlib.compress(payload, wbits=-15) if info.compress_type == apk.DEFLATED else payload
            item = {**item, **descriptor(payload), "source": "replacement", "compressedSize": len(compressed),
                    "crc32": f"{zlib.crc32(payload):08x}"}
        record(info, apk.existing_local_extra(raw, original), item)

    for name, item in sorted(additions.items()):
        apk.validate_name(name)
        record(apk.new_zipinfo(name, local_size), b"", {"path": name, "source": "addition", **item,
                                                       "compressedSize": item["size"]})
    end = apk.end_record(len(entries), central_size, local_size, archive.comment)
    return entries, local_size + central_size + len(end)


def compressed_digests(raw, archive: zipfile.ZipFile, paths) -> dict[str, str]:
    digests = {}
    for name in sorted(paths):
        info = archive.getinfo(name)
        apk.existing_local_extra(raw, info)
        sha256 = hashlib.sha256()
        remaining = info.compress_size
        while remaining:
            block = raw.read(min(remaining, apk.CHUNK))
            if not block:
                raise ValueError(f"truncated preserved compressed payload: {name}")
            sha256.update(block)
            remaining -= len(block)
        digests[name] = sha256.hexdigest()
    return digests


def plan_release(inputs: ReleaseInputs, identity: FixedInputs) -> PlannedRelease:
    source = input_path(inputs.source, "source APK")
    fixed_source_stamp = source_stamp(source)
    if fixed_source_stamp[2] != identity.source_bytes:
        raise ValueError("source APK size does not match the fixed input")
    source_size, source_sha256, _, _ = hash_file(source)
    check_source_stamp(source, fixed_source_stamp)
    if (source_size, source_sha256) != (identity.source_bytes, identity.source_sha256):
        raise ValueError("source APK size or SHA-256 does not match the fixed input")

    project = inputs.project.resolve()
    seed = input_path(project / "config/local-seed.json", "local seed", within=project)
    if seed != project / "config/local-seed.json":
        raise ValueError("local seed must resolve to config/local-seed.json")
    seed_data = seed.read_bytes()
    validate_seed(seed_data)
    dex = input_path(inputs.host_dex, "host DEX")
    dex_data = dex.read_bytes()
    validate_dex(dex, dex_data)
    stub = input_path(inputs.stub, "offline stub")
    stub_size, stub_sha256, _, stub_crc = hash_file(stub, with_md5_crc=True)
    if stub_size != identity.stub_bytes:
        raise ValueError("offline stub size does not match the fixed input")

    stage_root = inputs.stage_root.resolve(strict=True)
    stage_manifest = input_path(stage_root / STAGE_MANIFEST, "stage manifest", within=stage_root)
    stage_data = stage_manifest.read_bytes()
    stage = read_stage(stage_root, stage_data, identity, player_apk=source if inputs.player_assets_from_apk else None)
    additions, added_info, resources = {}, {}, []

    def add_payload(name: str, payload: bytes | Path, content: dict, crc32: int) -> None:
        if name in additions:
            raise ValueError(f"duplicate planned APK path: {name!r}")
        additions[name] = payload
        added_info[name] = {**content, "crc32": f"{crc32:08x}"}

    def add_resource(asset: str, relative: str, payload: Path, content: dict, crc32: int) -> None:
        add_payload("assets/" + asset, payload, content, crc32)
        resources.append({"asset": asset, "path": relative, **content})

    stage_inventory = []
    for name, item in stage.items():
        record = {"path": name, "size": item.size, "md5": item.md5, "sha256": item.sha256}
        if name.startswith("Bundles/"):
            asset = "offline/" + name
            if name == STUB_RESOURCE:
                record["disposition"] = "replaced-by-stub"
                add_resource(asset, name, stub, {"size": stub_size, "sha256": stub_sha256}, stub_crc)
            else:
                record["disposition"] = "installed"
                add_resource(asset, name, item.path, {"size": item.size, "sha256": item.sha256}, item.crc32)
        else:
            asset = name
            record["disposition"] = "original-apk" if name != apk.PLAYERASSETS.removeprefix("assets/") else "update-toggle"
        record["apkPath"] = "assets/" + asset
        stage_inventory.append(record)

    runtime_inputs = []
    runtime_root = project / "runtime"
    for name, (asset, relative) in RUNTIME_PATHS.items():
        payload = input_path(runtime_root / name, "Lua runtime file", within=runtime_root)
        data = payload.read_bytes()
        add_resource(asset, relative, payload, descriptor(data), zlib.crc32(data))
        runtime_inputs.append(payload)

    resources.sort(key=lambda row: row["path"])
    if len({row["path"] for row in resources}) != len(resources):
        raise ValueError("duplicate planned installer path")
    contents = {"resourceVersion": RESOURCE_VERSION, "files": resources}
    seed_provenance = {"file": "config/local-seed.json", "apkPath": SEED_ASSET, **descriptor(seed_data)}
    dex_provenance = {"file": dex.name, "apkPath": HOST_DEX_ASSET, **descriptor(dex_data)}
    add_payload(SEED_ASSET, seed, descriptor(seed_data), zlib.crc32(seed_data))
    add_payload(HOST_DEX_ASSET, dex, descriptor(dex_data), zlib.crc32(dex_data))
    native_inputs, native_provenance = [], {}
    for abi in NATIVE_ABIS:
        path = input_path(project / ".local/native" / abi / BOOTSTRAP_LIBRARY, "native bootstrap library", within=project)
        data = path.read_bytes()
        validate_native(path, data, abi)
        apk_path = f"lib/{abi}/{BOOTSTRAP_LIBRARY}"
        details = descriptor(data)
        add_payload(apk_path, path, details, zlib.crc32(data))
        native_inputs.append(path)
        native_provenance[abi] = {"file": BOOTSTRAP_LIBRARY, "apkPath": apk_path, **details}
    startup_paths = [seed_provenance, dex_provenance, *native_provenance.values()]
    startup = [{field: item[field] for field in ("apkPath", "size", "sha256")} for item in startup_paths]
    release_id = hashlib.sha256(json_bytes({**contents, "startup": sorted(startup, key=lambda item: item["apkPath"])})).hexdigest()
    manifest = json_bytes({"schema": 1, "releaseId": release_id, **contents}) + b"\n"
    add_payload(MANIFEST_ASSET, manifest, descriptor(manifest), zlib.crc32(manifest))

    check_source_stamp(source, fixed_source_stamp)
    with source.open("rb") as raw, zipfile.ZipFile(raw) as archive:
        replacements = replacements_for(archive, stage)
        entries, estimated_size = projected_entries(raw, archive, replacements, added_info)
        original_libraries = {name for name in archive.namelist() if re.fullmatch(r"lib/[^/]+/[^/]+\.so", name)}
        if len(original_libraries) != identity.original_native_files:
            raise ValueError("source APK native library count does not match the fixed input")
        preserved = compressed_digests(raw, archive, ORIGINAL_DEX | original_libraries)
    check_source_stamp(source, fixed_source_stamp)
    inventory = {
        "schema": 1, "resourceVersion": RESOURCE_VERSION, "releaseId": release_id,
        "apkEntries": entries, "installedFiles": resources,
        "preservedCompressedSha256": preserved,
        "zip32": {"limitBytes": apk.ZIP32_MAX_ARCHIVE_SIZE, "estimatedBytes": estimated_size,
                  "estimatedHeadroomBytes": apk.ZIP32_MAX_ARCHIVE_SIZE - estimated_size,
                  "entryCount": len(entries)},
        "manifest": {"apkPath": MANIFEST_ASSET, **descriptor(manifest)},
        "android": {"packageName": PACKAGE, "label": LABEL, "launcherClass": LAUNCHER,
                    "applicationClass": APPLICATION, "removedPermissions": sorted(REMOVE_PERMISSIONS),
                    "playerAssetsUpdatable": PLAYERASSETS_UPDATABLE, "sdkTermMethod": SDK_TERM_METHOD,
                    "hostEntryClass": HOST_ENTRY, "nativeBootstrapLibrary": native_manifest.NATIVE_LIBRARY},
        "inputs": {
            "originalApk": {"file": source.name, "size": source_size, "sha256": source_sha256},
            "stage": {"manifest": STAGE_MANIFEST, **descriptor(stage_data),
                      "groups": {"PlayerAssets": {"count": identity.player_files, "size": identity.player_bytes},
                                 "Bundles": {"count": identity.bundle_files, "size": identity.bundle_bytes}},
                      "files": stage_inventory},
            "stub": {"file": stub.name, "replaces": STUB_RESOURCE, "size": stub_size, "sha256": stub_sha256},
            "hostDex": dex_provenance, "nativeLibraries": native_provenance, "seed": seed_provenance,
        },
    }
    input_files = (source, stage_manifest, stub, dex, seed, *native_inputs, *runtime_inputs,
                   *(item.path for item in stage.values()))
    return PlannedRelease(source, fixed_source_stamp, input_files, replacements, additions, manifest, inventory)


def validate_outputs(outputs: tuple[Path, ...], inputs: tuple[Path, ...]) -> None:
    paths = {path.resolve() for path in inputs}
    identities = {(stat.st_dev, stat.st_ino) for path in inputs if (stat := path.stat()).st_ino}
    resolved_outputs = tuple(path.resolve() for path in outputs)
    for output, resolved in zip(outputs, resolved_outputs):
        if resolved in paths:
            raise ValueError(f"output aliases a build input or another output: {output}")
        if any(other in resolved.parents for other in resolved_outputs):
            raise ValueError(f"output is inside another output path: {output}")
        for parent in resolved.parents:
            if parent.exists():
                if not parent.is_dir():
                    raise ValueError(f"output parent is not a directory: {parent}")
                break
        paths.add(resolved)
        if output.exists():
            if not output.is_file():
                raise ValueError(f"output is not a regular file: {output}")
            stat = output.stat()
            identity = stat.st_dev, stat.st_ino
            if stat.st_ino and identity in identities:
                raise ValueError(f"output aliases a build input or another output: {output}")
            identities.add(identity)


def assemble(plan: PlannedRelease, candidate: Path) -> None:
    check_source_stamp(plan.source, plan.source_stamp)
    written = apk.rebuild_apk(plan.source, candidate, replacements=plan.replacements, additions=plan.additions)
    check_source_stamp(plan.source, plan.source_stamp)
    expected = plan.inventory["apkEntries"]
    actual_size = candidate.stat().st_size
    if actual_size > apk.ZIP32_MAX_ARCHIVE_SIZE or actual_size != plan.inventory["zip32"]["estimatedBytes"]:
        raise ValueError("written APK size differs from its ZIP32 projection")
    if written != expected:
        raise ValueError("written APK inventory differs from the validated payloads")
    with candidate.open("rb") as raw, zipfile.ZipFile(raw) as archive:
        if archive.namelist() != [entry["path"] for entry in expected]:
            raise ValueError("written APK has missing, unexpected or duplicate entries")
        if archive.read(MANIFEST_ASSET) != plan.manifest:
            raise ValueError("written APK resource manifest differs from the validated manifest")
        preserved = plan.inventory["preservedCompressedSha256"]
        if compressed_digests(raw, archive, preserved) != preserved:
            raise ValueError("written APK differs from the original compressed DEX or native libraries")
    plan.inventory["zip32"]["actualBytes"] = actual_size


def write_release(inputs: ReleaseInputs, identity: FixedInputs, output: Path, inventory: Path, manifest: Path,
                  *, plan_only: bool = False) -> dict:
    plan = plan_release(inputs, identity)
    validate_outputs((output, inventory, manifest), plan.input_files)
    destinations = (manifest, inventory) if plan_only else (manifest, inventory, output)
    with ExitStack() as scratch:
        staged = {}
        for destination in destinations:
            destination.parent.mkdir(parents=True, exist_ok=True)
            directory = scratch.enter_context(tempfile.TemporaryDirectory(prefix=".standalone-", dir=destination.parent))
            staged[destination] = Path(directory) / destination.name
        staged[manifest].write_bytes(plan.manifest)
        if not plan_only:
            assemble(plan, staged[output])
        staged[inventory].write_bytes((json.dumps(plan.inventory, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
        for destination in destinations:
            os.replace(staged[destination], destination)
    return plan.inventory


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    output_root = ROOT / ".local/build"
    parser.add_argument("--plan-only", action="store_true", help="verify inputs and write both JSON files without an APK")
    parser.add_argument("--output", type=Path, default=output_root / "starfall-standalone-unsigned.apk")
    parser.add_argument("--inventory", type=Path, default=output_root / "inventory.json")
    parser.add_argument("--manifest", type=Path, default=output_root / "manifest.json")
    args = parser.parse_args()
    try:
        if __package__:
            from .legacy_login import prepare_legacy_stub
        else:
            from legacy_login import prepare_legacy_stub
        inputs = production_inputs()
        if not inputs.source.is_file():
            raise ValueError(f"Missing prepared APK: {inputs.source}. Run python -m tools.prepare_resources.")
        prepare_legacy_stub(inputs.stage_root / STUB_RESOURCE, inputs.stub)
        inventory = write_release(inputs, PRODUCTION_IDENTITY, args.output, args.inventory, args.manifest,
                                  plan_only=args.plan_only)
    except (ValueError, OSError, KeyError, zipfile.BadZipFile) as error:
        parser.exit(1, f"{error}\n")
    stage = inventory["inputs"]["stage"]
    original = inventory["inputs"]["originalApk"]
    print(f"Source {original['file']} ({original['size']} bytes, SHA-256 {original['sha256']})")
    print(f"Staged {len(stage['files'])} files (manifest SHA-256 {stage['sha256']})")
    print(f"Release {inventory['releaseId']} ({len(inventory['installedFiles'])} installed files)")
    size = inventory["zip32"]
    print(f"Unsigned ZIP32 {'estimate' if args.plan_only else 'APK'}: {size['estimatedBytes']} bytes, "
          f"{size['entryCount']} entries, {size['estimatedHeadroomBytes']} bytes of headroom")
    print(f"Manifest {args.manifest}")
    print(f"Inventory {args.inventory}")
    if not args.plan_only:
        print(f"APK {args.output}")


if __name__ == "__main__":
    main()
