import os
from pathlib import Path
import subprocess
import sys

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def run_lua(case: str, path: Path):
    result = subprocess.run(
        [lua_command(), "tests/lua/seal_synthesis_test.lua", str(REFERENCE_ROOT), str(path), case],
        cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=45,
        env={**os.environ, "PACKED_STORE_TEST_PYTHON": sys.executable},
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "SEAL_SYNTHESIS_OK " + case in result.stdout


@pytest.mark.parametrize("case", ["tables", "invalid", "wallet", "mixed", "lucky", "failures"])
def test_seal_synthesis(tmp_path, case):
    run_lua(case, tmp_path)


def test_seal_roll_survives_restart_and_replay(tmp_path):
    (tmp_path / "StarfallStandalone").mkdir()
    run_lua("commit", tmp_path)
    run_lua("resume", tmp_path)
