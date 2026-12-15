import subprocess

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_seal_stats():
    if not (REFERENCE_ROOT / "BaseSealBigLevelUp.lua").is_file():
        pytest.skip("Prepare the frozen Lua tables before testing the D415 seal consumers")
    run = subprocess.run(
        [lua_command(), "tests/lua/seal_stats_test.lua", str(REFERENCE_ROOT)],
        cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=60,
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "SEAL_STATS_OK" in run.stdout
