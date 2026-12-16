"""New profiles use the supplied guide engine. Existing profiles keep their progress."""
import subprocess

from tools.project_inputs import ROOT, REFERENCE_ROOT
from tools.toolchain import lua_command


def test_guide_progress_without_resources():
    subprocess.run([lua_command(), "-E", "tests/lua/onboarding.lua", "isolated"],
                   cwd=ROOT, timeout=40, check=True)


def test_guide_progress():
    subprocess.run([lua_command(), "-E", "tests/lua/onboarding.lua", str(REFERENCE_ROOT)],
                   cwd=ROOT, timeout=40, check=True)
