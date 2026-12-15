import os
import subprocess
import sys

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def run_badges(case, root):
    result = subprocess.run(
        [lua_command(), "tests/lua/badges_test.lua", str(REFERENCE_ROOT), str(root), case],
        cwd=ROOT, env={**os.environ, "PACKED_STORE_TEST_PYTHON": sys.executable},
        encoding="utf-8", errors="replace", capture_output=True, timeout=60,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "BADGES_OK " + case in result.stdout


@pytest.mark.parametrize("case", ["config", "equip", "recycle", "validation", "boxes", "stages"])
def test_badges(tmp_path, case):
    (tmp_path / "StarfallStandalone").mkdir()
    run_badges(case, tmp_path)


def test_badge_reset_interrupted_before_reply(tmp_path):
    (tmp_path / "StarfallStandalone").mkdir()
    for case in ("preview", "resume", "confirm"):
        run_badges(case, tmp_path)
