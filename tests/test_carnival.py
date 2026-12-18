"""D415 starter commissions, including the original home task projection."""
import subprocess

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_carnival():
    subprocess.run([lua_command(), "-E", "tests/lua/carnival.lua", str(REFERENCE_ROOT)],
                   cwd=ROOT, check=True, timeout=90)
