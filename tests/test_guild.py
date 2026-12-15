from pathlib import Path
import subprocess

import pytest

from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("reference", [False, True], ids=["isolated", "original"])
def test_guild(tmp_path, reference):
    if reference and not (ROOT / ".local/reference/BattleScene.lua").exists():
        pytest.skip("Run python -m tools.prepare_resources to exercise the original consumers")
    (tmp_path / "StarfallStandalone").mkdir()
    for step in ("exercise", "reopen"):
        run = subprocess.run(
            [lua_command(), "tests/lua/guild_test.lua", str(tmp_path), step,
             ".local/reference" if reference else ""],
            cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=120,
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert "GUILD_OK " + step in run.stdout
