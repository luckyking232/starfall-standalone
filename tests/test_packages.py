"""Bag integration through the original UseItemReq and a second packed session."""
import json
import subprocess
import sys

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_package_rules_without_resources():
    subprocess.run([lua_command(), "-E", "tests/lua/package_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


def test_package_catalog():
    subprocess.run([lua_command(), "-E", "tests/lua/package_catalog.lua", str(REFERENCE_ROOT)],
                   cwd=ROOT, timeout=60, check=True)


def test_bag_packages_on_packed_client(tmp_path):
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_bytes())
    for uid, (item, amount) in enumerate([
        (21090005, 2), (21090002, 8), (21090102, 3), (21090059, 1),
        (21090004, 2), (21090303, 1), (21090502, 5), (21090005, 2),
    ], 501):
        profile["items"].append(dict(itemUid=uid, itemId=item, count=amount, uin=10001,
                                     expireStamp=1797250000 if uid == 508 else 0))
    (directory / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for case in ("packed-packages", "packed-packages-restart"):
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout[-500:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
