"""Check the QA roster against the D415 client, recruitment and art catalog."""
import json
import subprocess

import pytest

from tools import project_inputs as inputs
from tools.make_progress_slot import build
from tools.toolchain import lua_command


def test_progress_roster():
    if not (inputs.REFERENCE_ROOT / "BaseBattlePassport.lua").is_file():
        pytest.skip("Run python -m tools.prepare_resources to prepare the D415 references")
    seed = inputs.ROOT / "config/local-seed.json"
    full = build(seed, "all")
    default = build(seed, "default")
    assert full["stats"]["roster"]["cards"] == 107
    assert full["stats"]["roster"]["fashions"] == 308
    assert default["stats"]["roster"]["fashions"] == 107
    run = subprocess.run(
        [lua_command(), "tests/lua/progress_roster_test.lua"],
        input=json.dumps([full["envelope"]["profile"], default["envelope"]["profile"]]).encode(),
        cwd=inputs.ROOT, capture_output=True, timeout=90,
    )
    assert run.returncode == 0, (run.stdout + run.stderr).decode(errors="replace")
    result = json.loads(run.stdout)
    print({key: val for key, val in result.items() if key != "models"})
    assert len(result["models"]) == 308
    bundles = inputs.resource_root() / inputs.FROZEN_STAGE / "Bundles"
    if not (bundles / "versions.json").is_file():
        return
    from tools.resource_reader import read_catalog_bytes

    catalog = next(bundles.glob("arts_*.json"))
    names = {row.name for row in read_catalog_bytes(catalog.read_bytes(), "Arts").bundles}
    for show, battle in result["models"]:
        assert "cardspine_prefab_" + show.replace(".", "_") + ".bundle" in names
        assert "battlespine_prefab_" + battle.replace(".", "_") + ".bundle" in names
