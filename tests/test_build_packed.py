from collections import Counter
import hashlib
import io
import json
import subprocess
import sys
import zipfile

import pytest

from tools import build_packed as packed


ORIGINAL = packed.build.PRODUCTION_INPUTS.stage_root / packed.build.STUB_RESOURCE


def test_merged_catalog_covers_original_and_jp_bundles():
    inputs = packed.project_inputs
    root = inputs.resource_root()
    if not (root / "inventory.json").is_file():
        pytest.skip("the pinned game resource submodule is not available")
    stage = root / inputs.FROZEN_STAGE
    rows = packed.build.stage_rows((stage / inputs.STAGE_MANIFEST).read_bytes())
    versions = packed.stage_file(stage, rows, "Bundles/versions.json")
    assert packed.md5_bytes(versions) == packed.FROZEN_VERSIONS_MD5
    contract = json.loads((inputs.ROOT / "config/runtime-contract.json").read_text(encoding="utf-8"))
    version = json.loads(versions)
    assert str(version["timestamp"]) == contract["catalogTimestamp"]
    assert ".".join(f"{row['name'][0]}{row['ver']}" for row in version["data"]) == contract["versionDisplay"]
    catalogs = {name: packed.stage_file(stage, rows, f"Bundles/{name}") for name in packed.catalog_files(versions)}
    sizes = packed.read_catalog_sizes(catalogs)
    assert len(sizes) == inputs.FROZEN_CATALOG_KEYS
    original = root / "base/official-build23/apk" / packed.apk.PLAYERASSETS
    keys = {row["key"] for row in json.loads(original.read_bytes())["data"]}
    required = {key: size for key, size in sizes.items() if key not in keys}
    assert len(required) == inputs.FROZEN_BUNDLES
    assert {f"Bundles/{key}.bundle": (size, key) for key, size in required.items()} == {
        name: row for name, row in rows.items() if name.startswith("Bundles/") and name.endswith(".bundle")
    }
    merge = json.loads((inputs.ROOT / "config/jp-merge.json").read_text(encoding="utf-8"))
    for item in merge["extraBundles"]:
        assert required[item["hash"]] == item["size"]
        assert item["hash"] == item["md5"]
    for item in merge["extraCategoryManifests"]:
        assert rows[item["path"]] == (item["size"], item["md5"])


def test_packed_manifest_keeps_import_permissions_and_original_components(tmp_path):
    from test_package_apk import read_binary_elements

    official = packed.build.PRODUCTION_INPUTS.source
    if not official.is_file():
        pytest.skip("the original binary manifest is not available")
    with zipfile.ZipFile(official) as source:
        manifest = source.read(packed.apk.MANIFEST)
        sdk_config = source.read(packed.build.SDK_CONFIG)
    original = read_binary_elements(manifest)
    original_package = next(attrs["package"] for _, tag, attrs in original if tag == "manifest")
    original_app = next(attrs["name"] for _, tag, attrs in original if tag == "application")

    def permission_nodes(nodes, package):
        found = Counter()
        for _, tag, attrs in nodes:
            if tag in packed.apk.USES_PERMISSIONS:
                name = attrs["name"]
                if name.startswith(package + "."):
                    name = "<package>" + name[len(package):]
                found[tag, name] += 1
        return found

    def launchers(nodes):
        return {parents for parents, tag, attrs in nodes
                if tag == "category" and attrs["name"] == "android.intent.category.LAUNCHER"}

    sample = tmp_path / "original.apk"
    result = tmp_path / "packed.apk"
    with zipfile.ZipFile(sample, "w") as source:
        source.writestr(packed.apk.MANIFEST, manifest)
        source.writestr(packed.build.SDK_CONFIG, sdk_config)
        for name in sorted(packed.build.ORIGINAL_DEX):
            source.writestr(name, name.encode(), compress_type=zipfile.ZIP_DEFLATED)
    rewritten = packed.rewrite_packed_manifest(manifest)
    packed.write_packed_zip(sample, result, b"return 42", {packed.apk.MANIFEST: rewritten}, {}, set())

    with zipfile.ZipFile(result) as assembled:
        updated = read_binary_elements(assembled.read(packed.apk.MANIFEST))
        assert assembled.read(packed.build.SDK_CONFIG) == sdk_config
        dex_names = {name for name in assembled.namelist() if name.endswith(".dex")}
        assert dex_names == packed.build.ORIGINAL_DEX
        assert all(assembled.read(name) == name.encode() for name in dex_names)

    from tools import import_module
    assert import_module.audit_manifest(rewritten)
    removed = Counter({("uses-permission", "android.permission.READ_PHONE_STATE"): 1})
    before = permission_nodes(original, original_package)
    assert before["uses-permission", "android.permission.INTERNET"] == 1
    assert before["uses-permission", "android.permission.ACCESS_NETWORK_STATE"] == 1
    assert before & removed == removed
    assert permission_nodes(updated, packed.build.PACKAGE) == before - removed
    assert next(attrs["name"] for _, tag, attrs in updated if tag == "application") == original_app
    assert launchers(updated) == launchers(original)

    def components(nodes):
        return [(tag, attrs.get("name")) for _, tag, attrs in nodes if tag in packed.apk.COMPONENTS]

    assert components(updated) == components(original)


@pytest.mark.parametrize("missing", ["documents", "importer"])
def test_release_build_rejects_stale_runtime_before_packing(tmp_path, missing):
    from tools.compose_packed_runtime import compose
    root = packed.project_inputs.ROOT
    runtime = compose(root / "runtime", root / "config/local-seed.json")
    runtime = runtime.replace(f"slots.{missing} =".encode(), b"slots.outdated =")
    source = tmp_path / "fixture.apk"
    source.touch()
    with pytest.raises(ValueError, match="compose_packed_runtime"):
        packed.prepare(source, tmp_path, tmp_path, runtime, None, True)


@pytest.mark.parametrize("missing", [None, "import.dex", "documents.dex", "permissions"])
def test_release_verify_checks_both_save_modules(tmp_path, monkeypatch, capsys, missing):
    from tools.compose_packed_runtime import compose
    root = packed.project_inputs.ROOT
    runtime = tmp_path / "standalone.lua"
    runtime.write_bytes(compose(root / "runtime", root / "config/local-seed.json"))
    manifest = (root / "base/official-build23/apk/AndroidManifest.xml").read_bytes()
    sample = tmp_path / "input.apk"
    result = tmp_path / "packed.apk"
    with zipfile.ZipFile(sample, "w") as source:
        source.writestr(packed.apk.MANIFEST, manifest if missing == "permissions" else packed.rewrite_packed_manifest(manifest))
    assets = {"assets/standalone/" + name: b"dex\nfixture" for name in ("import.dex", "documents.dex")
              if name != missing}
    packed.write_packed_zip(sample, result, runtime.read_bytes(), {}, assets, set())
    monkeypatch.setattr(sys, "argv", ["build_packed", "--verify-apk", str(result), "--runtime-source-file", str(runtime)])
    if missing:
        with pytest.raises(SystemExit, match="^1$"):
            packed.main()
        assert missing in capsys.readouterr().err
    else:
        packed.main()
        assert "byte 128" in capsys.readouterr().out


def config(rows):
    return json.dumps({"packed": True, "splitMode": 1, "updatable": True,
                       "dataPath": "PlayerAssets", "data": rows}).encode()


def test_large_offsets_keep_exact_integers_and_the_original_video_entry():
    old = [{"key": "0" * 32, "offset": 32}, {"key": "1" * 32, "offset": 0}]
    new = {"2" * 32: 99}
    updated, total = packed.extend_offsets(config(old), 2**31 + 3, new)
    result = json.loads(updated)
    assert result["updatable"] is False
    assert result["packed"] is True
    assert result["splitMode"] == 1
    assert result["data"] == [*old, {"key": "2" * 32, "offset": 2**31 + 35}]
    assert total == 2**31 + 102
    with pytest.raises(ValueError, match="ZIP32"):
        packed.extend_offsets(config(old), 2**32 - 100, new)


def test_duplicate_packed_key_is_rejected():
    row = {"key": "0" * 32, "offset": 32}
    with pytest.raises(ValueError, match="duplicate"):
        packed.extend_offsets(config([row, row]), 50, {})
    with pytest.raises(ValueError, match="duplicate"):
        packed.extend_offsets(config([row]), 50, {row["key"]: 96})


def test_append_verifies_unityfs_prefix_and_the_input_digest():
    raw = b"x" * 32 + b"UnityFS\x00tail"
    output = io.BytesIO()
    size = len(raw)
    md5 = hashlib.md5(raw).hexdigest()
    info = packed.copy_payload(io.BytesIO(raw), output, size, md5, unityfs=True)
    assert output.getvalue() == raw
    assert info["sha256"] == hashlib.sha256(raw).hexdigest()
    with pytest.raises(ValueError, match="UnityFS"):
        packed.copy_payload(io.BytesIO(b"x" * size), io.BytesIO(), size, md5, unityfs=True)
    with pytest.raises(ValueError, match="MD5"):
        packed.copy_payload(io.BytesIO(raw), io.BytesIO(), size, "0" * 32, unityfs=True)


def test_first_entry_is_stored_at_128_and_preserves_original_payloads(tmp_path):
    input_path, output_path = [tmp_path / name for name in ("input.apk", "output.apk")]
    runtime = b"return 42"
    keep = {"classes.dex", "lib/arm64-v8a/libgame.so", "assets/PlayerAssets/raw.bundle"}
    with zipfile.ZipFile(input_path, "w") as output:
        output.writestr(packed.PACK_ASSET, b"original pack")
        for name in sorted(keep):
            output.writestr(name, (name + "\n").encode() * 40, compress_type=zipfile.ZIP_DEFLATED, compresslevel=0)
        output.writestr("assets/PlayerAssets/versions.json", b"old version")
        output.writestr("META-INF/MANIFEST.MF", b"old signature")
    video = "assets/PlayerAssets/raw.bundle"
    additions = {"assets/PlayerAssets/data_frozen.json": b"catalog"}
    replacements = {"assets/PlayerAssets/versions.json": b"frozen version", packed.PACK_ASSET: b"expanded pack"}
    packed.write_packed_zip(input_path, output_path, runtime, replacements, additions, {"META-INF/MANIFEST.MF"})
    assert packed.verify_runtime_entry(output_path, runtime) == 128
    with zipfile.ZipFile(input_path) as before, zipfile.ZipFile(output_path) as after:
        assert after.infolist()[0].filename == packed.RUNTIME_ASSET
        assert after.read(video) == before.read(video)
        assert after.read(next(iter(additions))) == b"catalog"
        assert after.read(next(iter(replacements))) == b"frozen version"
        assert max(after.infolist(), key=lambda entry: entry.header_offset).filename == packed.PACK_ASSET
        assert after.read(packed.PACK_ASSET) == b"expanded pack"
        with input_path.open("rb") as old_raw, output_path.open("rb") as new_raw:
            assert packed.build.compressed_digests(old_raw, before, keep) == packed.build.compressed_digests(new_raw, after, keep)
        assert "META-INF/MANIFEST.MF" not in after.namelist()


def test_login_stub_stays_in_the_textasset_slot():
    for length in (8, 97613, 1024 * 1024):
        stub = packed.login_stub(length)
        assert len(stub) == 193
        assert b"Application.dataPath" in stub
        assert b":sub(129)" in stub and str(length + 128).encode() in stub
    with pytest.raises(ValueError):
        packed.login_stub(0)


@pytest.mark.parametrize("mode", ["--prepare", "--build", "--emit-stub"])
@pytest.mark.parametrize(("stage_layout", "placement"), [
    ("configured", "root"),
    ("configured", "nested"),
    ("configured", "redirected"),
    ("explicit", "root"),
    ("explicit", "nested"),
    ("checkout", "root"),
    ("checkout", "nested"),
])
def test_packed_cli_keeps_outputs_outside_fixed_resources(
        tmp_path, monkeypatch, capsys, mode, stage_layout, placement):
    from test_prepare_resources import link_directory

    checkout = tmp_path / "checkout"
    monkeypatch.setattr(packed.project_inputs, "ROOT", checkout)
    configured = tmp_path / "configured"
    monkeypatch.setenv("STARFALL_RESOURCE_ROOT", str(configured))
    resources = tmp_path / "alternate" if stage_layout == "explicit" else configured
    stage = resources / "frozen"
    stage.mkdir(parents=True)
    protected = checkout / "resources/game" if stage_layout == "checkout" else resources
    protected.mkdir(parents=True, exist_ok=True)
    inventory = protected / "inventory.json"
    original = b'{"kind":"fixed resource inventory"}\n'
    inventory.write_bytes(original)
    fixed_paths = set(protected.rglob("*"))
    runtime = tmp_path / "runtime.lua"
    runtime.write_bytes(b"return 42\n")
    source = tmp_path / "fixture.apk"
    source.touch()
    output = protected
    if placement == "nested":
        output = protected / "generated" / "nested"
    elif placement == "redirected":
        redirect = tmp_path / "redirect"
        link_directory(resources, redirect)
        output = redirect / "generated"

    prepare_calls = []

    def prepare(*args, **kwargs):
        prepare_calls.append(args)
        return {"resources": [], "packedVolume": {"size": 0}, "unsignedApk": {"path": "fixture.apk", "size": 0}}

    monkeypatch.setattr(packed, "prepare", prepare)
    arguments = ["build_packed", mode, "--source", str(source), "--runtime-source-file", str(runtime),
                 "--output-dir", str(output)]
    if stage_layout == "explicit":
        arguments.extend(["--stage-root", str(stage)])
    monkeypatch.setattr(sys, "argv", arguments)

    with pytest.raises(SystemExit, match="^1$"):
        packed.main()

    assert "outside the immutable resource" in capsys.readouterr().err
    assert not prepare_calls
    assert inventory.read_bytes() == original
    assert set(protected.rglob("*")) == fixed_paths


def test_packed_cli_emits_stub_in_output_parent_of_resources(tmp_path, monkeypatch):
    resources = tmp_path / "resources"
    resources.mkdir()
    monkeypatch.setenv("STARFALL_RESOURCE_ROOT", str(resources))
    runtime = tmp_path / "runtime.lua"
    runtime.write_bytes(b"return 42\n")
    monkeypatch.setattr(sys, "argv", ["build_packed", "--emit-stub", "--runtime-source-file", str(runtime),
                                     "--output-dir", str(tmp_path)])

    packed.main()

    assert (tmp_path / "login-stub.lua").read_bytes() == packed.login_stub(len(runtime.read_bytes()))
    assert not list(resources.iterdir())


@pytest.mark.parametrize("mode", ["--emit-stub", "--prepare", "--build"])
@pytest.mark.parametrize("placement", ["base child", "redirected target"])
def test_packed_cli_protects_the_program_base(tmp_path, monkeypatch, capsys, mode, placement):
    from test_prepare_resources import link_directory

    base = tmp_path / "base/official-build23"
    base.mkdir(parents=True)
    fixed = base / "manifest.json"
    fixed.write_bytes(b"immutable program manifest")
    monkeypatch.setenv("STARFALL_BASE_ROOT", str(base))
    resources = tmp_path / "resources"
    stage = resources / "frozen"
    stage.mkdir(parents=True)
    monkeypatch.setenv("STARFALL_RESOURCE_ROOT", str(resources))
    runtime = tmp_path / "runtime.lua"
    runtime.write_bytes(b"return 42\n")
    source = tmp_path / "source.apk"
    source.touch()
    output = base / "generated"
    if placement == "redirected target":
        output = tmp_path / "output"
        output.mkdir()
        target = "login-stub.lua" if mode == "--emit-stub" else "inventory.json"
        link_directory(base, output / target)
    monkeypatch.setattr(sys, "argv", ["build_packed", mode, "--source", str(source), "--runtime-source-file",
                                     str(runtime), "--output-dir", str(output)])
    with pytest.raises(SystemExit, match="^1$"):
        packed.main()
    assert "packed build output" in capsys.readouterr().err
    assert fixed.read_bytes() == b"immutable program manifest"
    assert list(base.iterdir()) == [fixed]


def test_runtime_position_survives_android_zipalign_and_signing(tmp_path):
    from test_package_apk import binary_xml
    from tools.build_host import android_sdk, sdk_executable
    from tools.toolchain import java_command

    sdk = android_sdk()
    if sdk is None:
        pytest.skip("Android 35.0.0 build-tools and JDK are required")
    tools = sdk / "build-tools/35.0.0"
    aligner = sdk_executable(tools, "zipalign")
    signer = tools / "lib/apksigner.jar"
    try:
        java = java_command("java")
        keytool = java_command("keytool")
    except ValueError as error:
        pytest.skip(str(error))
    if not (aligner.is_file() and signer.is_file()):
        pytest.skip("Android 35.0.0 build-tools and JDK are required")

    original, unsigned, aligned, signed = [tmp_path / f"{stage}.apk" for stage in ("original", "unsigned", "aligned", "signed")]
    keys = tmp_path / "fixture.p12"
    runtime = b"return 42\n"
    with zipfile.ZipFile(original, "w") as archive:
        archive.writestr("AndroidManifest.xml", binary_xml(utf8=True))
        archive.writestr("classes.dex", b"test payload", compress_type=zipfile.ZIP_DEFLATED)
    packed.write_packed_zip(original, unsigned, runtime, {}, {}, set())

    def run(*arguments):
        result = subprocess.run(arguments, capture_output=True, text=True, check=False, errors="replace")
        assert result.returncode == 0, f"{result.stdout}\n{result.stderr}"

    run(str(aligner), "-f", "4", str(unsigned), str(aligned))
    assert packed.verify_runtime_entry(aligned, runtime) == 128
    run(keytool, "-genkeypair", "-alias", "fixture", "-keyalg", "RSA", "-keystore", str(keys),
        "-storetype", "PKCS12", "-storepass", "test-fixture", "-dname", "CN=Test Fixture", "-validity", "2")
    run(java, "-jar", str(signer), "sign", "--min-sdk-version", "23", "--ks", str(keys),
        "--ks-key-alias", "fixture", "--ks-pass", "pass:test-fixture", "--v1-signing-enabled", "true",
        "--v2-signing-enabled", "true", "--v3-signing-enabled", "true", "--out", str(signed), str(aligned))
    run(java, "-jar", str(signer), "verify", "--min-sdk-version", "23", str(signed))
    assert packed.verify_runtime_entry(signed, runtime) == 128


@pytest.fixture(scope="module")
def login_bundle_fixture(tmp_path_factory):
    from tools.patch_packed_login import patch_packed_login

    if not ORIGINAL.is_file():
        pytest.skip("the frozen source bundle is not present")
    pytest.importorskip("UnityPy")
    original = ORIGINAL.read_bytes()
    runtime_size = 28945
    path = tmp_path_factory.mktemp("canonical-login") / "canonical.bundle"
    patch_packed_login(original, packed.login_stub(runtime_size), output=path)
    return original, runtime_size, path.read_bytes()


@pytest.mark.parametrize("position", [0, 84, -1])
def test_external_login_override_must_match_the_entire_expected_bundle(position, login_bundle_fixture, tmp_path):
    original, runtime_size, canonical = login_bundle_fixture
    alternative = bytearray(canonical)
    alternative[position] ^= 1
    source = tmp_path / "override.bundle"
    source.write_bytes(alternative)

    with pytest.raises(ValueError, match="canonical patched Lua bundle"):
        packed.validated_login_bundle(original, runtime_size, source)


def test_verified_override_is_packed_even_if_source_is_swapped(login_bundle_fixture, tmp_path):
    original, runtime_size, canonical = login_bundle_fixture
    source = tmp_path / "override.bundle"
    source.write_bytes(canonical)

    class SwappedSource:
        def read_bytes(self):
            before = source.read_bytes()
            source.write_bytes(b"unverified replacement")
            return before

    pinned = packed.validated_login_bundle(original, runtime_size, SwappedSource())
    assert pinned == canonical
    apk_path = tmp_path / "input.apk"
    prefix = b"x" * 32 + b"UnityFS\x00stub"
    with zipfile.ZipFile(apk_path, "w") as archive:
        archive.writestr(packed.PACK_ASSET, prefix)
    key = ORIGINAL.stem
    output = tmp_path / "playerassets.assets"
    with zipfile.ZipFile(apk_path) as archive:
        pack, inventory = packed.pack_contents(archive, output, hashlib.md5(prefix).hexdigest(), tmp_path,
                                               {packed.build.STUB_RESOURCE: (len(original), key)},
                                               {key: len(pinned)}, pinned)

    assert source.read_bytes() == b"unverified replacement"
    assert output.read_bytes() == prefix + canonical
    assert pack["size"] == len(prefix) + len(canonical)
    assert inventory[0]["sha256"] == hashlib.sha256(canonical).hexdigest()


def test_direct_builder_import_can_encode_the_frozen_bundle(tmp_path, login_bundle_fixture):
    _, runtime_size, canonical = login_bundle_fixture
    code = """
import hashlib, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from build_packed import validated_login_bundle
print(hashlib.sha256(validated_login_bundle(Path(sys.argv[2]).read_bytes(), int(sys.argv[3]), None)).hexdigest())
"""
    result = subprocess.run([sys.executable, "-P", "-B", "-c", code,
                             str(packed.build.ROOT / "tools"), str(ORIGINAL), str(runtime_size)],
                            cwd=tmp_path, capture_output=True, text=True, check=False)
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == hashlib.sha256(canonical).hexdigest()
