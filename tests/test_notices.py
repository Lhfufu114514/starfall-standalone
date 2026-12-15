"""Exercise the offline adapter alone and through the original D415 UI callbacks."""

import subprocess

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


@pytest.mark.parametrize("mode", ["fixture", "client"])
def test_offline_notices(mode):
    if mode == "client" and not (REFERENCE_ROOT / "NoticeService.lua").is_file():
        pytest.skip("Prepare the fixed client with python -m tools.prepare_resources")
    run = subprocess.run(
        [lua_command(), "tests/lua/notices_test.lua", mode, str(REFERENCE_ROOT)],
        cwd=ROOT, capture_output=True, timeout=30, encoding="utf-8", errors="replace",
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert f"NOTICES_OK {mode}" in run.stdout
