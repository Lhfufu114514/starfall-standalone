from pathlib import Path
import subprocess

import pytest

from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("mode", ["isolated", "original"])
def test_battle_replies(mode):
    if mode == "original" and not (ROOT / ".local/reference/Proto.lua").exists():
        pytest.skip("Run python -m tools.prepare_resources for the D415 schema and tables")
    run = subprocess.run(
        [lua_command(), "tests/lua/battle_replies_test.lua", mode],
        cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=120,
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "BATTLE_REPLIES_OK " + mode in run.stdout
