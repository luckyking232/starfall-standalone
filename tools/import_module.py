"""Android modules for local save files and player-authorized account import."""
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile

from . import build_host, package_apk as apk
from .project_inputs import ROOT

# Fixed source tree from zzzz259/XL 440f9e624281fc7a9cdfac6500ac16d972a095a2
# xl_gacha_android/src/cn/starfall/gacha/local. Never build an uncommitted login client.
TREE = "5560ce4533c842b4848858fca4e63b932f675185"
IMPORT_DEX = "assets/standalone/import.dex"
DOCUMENTS_DEX = "assets/standalone/documents.dex"
MODULE_FILES = {IMPORT_DEX, DOCUMENTS_DEX}
BILI_CONFIG = "assets/bilibili-client.json"
LIB = ("Wire", "LoginActivity", "LoginLinks", "LoginReturn", "TapAppLogin", "TapLoginController",
       "TapAppDiagnostics", "BiliAuthActivity", "BiliAuthClient", "BiliProtocol", "BiliDiagnostics", "GachaClient")


def source(name: str) -> bytes:
    if name not in LIB:
        raise ValueError("unexpected login dependency")
    checkout = Path(os.environ.get("STARFALL_XL_SOURCE", ROOT.parent / "XL"))
    try:
        raw = subprocess.check_output(["git", "-C", checkout, "show", f"{TREE}:{name}.java"],
                                      stderr=subprocess.DEVNULL)
    except (OSError, subprocess.CalledProcessError):
        raise ValueError("Missing pinned XL Android login module. Set STARFALL_XL_SOURCE to its Git checkout.") from None
    if name == "Wire":
        # The first four bytes are one big-endian length. An inventory response
        # can exceed 64 KiB even though the original history queries did not.
        old = b"int magic=h.getShort()&65535,n=h.getShort()&65535;if(magic!=0||n==0)"
        if raw.count(old) != 1:
            raise ValueError("Unexpected XL response reader")
        raw = raw.replace(old, b"int n=h.getInt();if(n<=0||n>3145728)")
    return raw


def available() -> bool:
    try:
        return bool(source("Wire"))
    except ValueError:
        return False


def bili_asset(path: Path) -> bytes:
    try:
        values = json.loads(path.read_bytes())
        fields = ("merchant_id", "app_id", "server_id")
        clean = {k: str(values[k]) for k in fields}
        if not all(re.fullmatch(r"[0-9]{1,20}", value) for value in clean.values()):
            raise ValueError
        clean["client_key"] = values["client_key"]
        if not re.fullmatch(r"[A-Za-z0-9_-]{8,128}", clean["client_key"]):
            raise ValueError
        return json.dumps(clean).encode()
    except (ValueError, KeyError, TypeError, OSError):
        raise ValueError("Invalid private Bilibili client configuration") from None


def _client(src: str) -> str:
    # Use the reference client's original account verification and enter-game flow.
    # End the operation there instead of fetching gacha history or caching credentials.
    first = src.index("  JSONObject catalog=MainActivity.updates.catalog();")
    second = src.index("  try(Socket socket=gateway(", first)
    last = src.index("   for(int i=0;i<selectors.length();i++){", second)
    return (src[:first] + "  JSONObject player;\n" + src[second:last] +
            "   return MainActivity.readSnapshot(socket,reply.body);\n  }\n }\n}\n")


def build_documents() -> bytes:
    """Local file picker with no login or network dependency."""
    sdk = build_host.require_android_sdk()
    android = sdk / "platforms/android-35/android.jar"
    with tempfile.TemporaryDirectory(prefix="starfall-files-") as stage:
        tmp = Path(stage)
        classes = build_host.javac(android, tmp / "classes", ROOT / "tools/android-documents")
        return build_host.dex(sdk / "build-tools/35.0.0", android, tmp / "dex", classes).read_bytes()


def build(config: Path | None = None) -> dict[str, bytes]:
    sdk = build_host.require_android_sdk()
    android = sdk / "platforms/android-35/android.jar"
    outputs = {}
    if config:
        outputs[BILI_CONFIG] = bili_asset(config)
    with tempfile.TemporaryDirectory(prefix="starfall-import-") as stage:
        tmp = Path(stage)
        src = tmp / "src"
        src.mkdir()
        for name in LIB:
            text = source(name).decode("utf-8")
            if name == "GachaClient":
                text = _client(text)
            if name in ("LoginActivity", "BiliAuthActivity"):
                # Present the reference login views in the current Unity activity.
                text = text.replace(" extends Activity {", " extends ImportPanel {")
            if name in ("LoginActivity", "BiliAuthActivity", "TapLoginController"):
                text = text.replace("抽卡手记", "存档导入").replace("返回手记", "返回游戏")
            if name == "LoginActivity":
                text = text.replace("无法清理旧登录状态，请重试。", "登录页初始化失败，请检查网络后重试。")
            (src / (name + ".java")).write_text(text, encoding="utf-8")
        for f in sorted((ROOT / "importer").glob("*.java")):
            shutil.copyfile(f, src / f.name)
        classes = build_host.javac(android, tmp / "classes", src)
        outputs[IMPORT_DEX] = build_host.dex(
            sdk / "build-tools/35.0.0", android, tmp / "dex", classes).read_bytes()
    outputs[DOCUMENTS_DEX] = build_documents()
    return outputs


def _end(doc, tag):
    return next(i for i, n in enumerate(doc.chunks) if apk.chunk_header(n)[0] == apk.END_ELEMENT
                and doc.pool.get(struct.unpack_from("<I", n, 20)[0]) == tag)


def manifest(data: bytes) -> bytes:
    doc = apk.BinaryManifest(data)
    query = _end(doc, "queries")
    doc.chunks[query:query] = doc.element("package", name="tv.danmaku.bili")
    result = doc.encode()
    if not audit_manifest(result):
        raise ValueError("Importer permissions or package visibility invalid")
    return result


def audit_manifest(data: bytes) -> bool:
    doc = apk.BinaryManifest(data)
    permissions = set()
    visible = set()
    for node in doc.chunks:
        if apk.chunk_header(node)[0] != apk.START_ELEMENT:
            continue
        tag, attrs = doc.fields(node)
        off = attrs.get((apk.ANDROID, "name"))
        if off is None:
            continue
        name = doc.string_at(node, off) or ""
        if tag in apk.USES_PERMISSIONS:
            permissions.add(name)
        if tag == "package":
            visible.add(name)
    return ({"com.taptap", "tv.danmaku.bili"} <= visible
            and {"android.permission.INTERNET", "android.permission.ACCESS_NETWORK_STATE"} <= permissions
            and "android.permission.READ_PHONE_STATE" not in permissions)
