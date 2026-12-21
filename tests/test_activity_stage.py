"""Jp1 activity stage protocol, state and client wiring."""
import subprocess

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_activity_stage():
    subprocess.run([lua_command(), "-E", "tests/lua/activity_stage.lua", str(REFERENCE_ROOT)],
                   cwd=ROOT, check=True, timeout=90)