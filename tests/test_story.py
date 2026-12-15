"""Original service and table coverage, using tools.prepare_resources references."""

import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


@pytest.mark.parametrize("scenario", ["handbook", "gallery", "plots"])
def test_story_original_services_and_restart(tmp_path, scenario):
    (tmp_path / "StarfallStandalone/slots/2").mkdir(parents=True)
    for phase in ("play", "restart"):
        run = subprocess.run(
            [lua_command(), "tests/lua/story_test.lua", str(REFERENCE_ROOT), str(tmp_path),
             scenario, phase, sys.executable],
            cwd=ROOT, capture_output=True, timeout=60, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"STORY_OK {scenario} {phase}" in run.stdout


def test_story_via_packed_login_and_original_dispatcher(tmp_path):
    folder = tmp_path / "StarfallStandalone"
    (folder / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    # A legacy slot with one star, an owned outfit and a sparse team preset.
    profile = json.loads(seed.read_text(encoding="utf-8"))
    profile["cards"][0].update(grade=1, level=71, quality=2, ownFashionIds={"12001012": 1797000000})
    profile["teams"] = [
        dict(teamId=8, name="Eight", uin=profile["actor"]["uin"], cardIds=[10000101, 10000104])
    ]
    profile["storyList"] = [70160001, 70160003]
    profile["storyMonsterIds"] = [70181001]
    (folder / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for case in ("packed-story", "packed-story-restart"):
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable],
            cwd=ROOT, capture_output=True, timeout=60, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
