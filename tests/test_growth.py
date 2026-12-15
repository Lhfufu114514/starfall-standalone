"""The packed entry, pinned clients, real slot and a second host process."""
import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


@pytest.mark.parametrize("mode", ["tap", "breach", "fashion", "reject"])
def test_growth_across_original_services(tmp_path, mode):
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_text(encoding="utf-8"))
    if mode in ("breach", "fashion"):
        profile["actor"]["level"] = 15
        profile["cards"][0].update(level=29 if mode == "breach" else 70,
                                   quality=0 if mode == "breach" else 1)
        profile["items"][1]["count"] = 100000
        additions = [(21030201, 2), (21020002, 2), (21040001, 2), (21070101, 5),
                     (21030202, 2), (21020007, 2), (21020027, 2)]
        for i, (item, count) in enumerate(additions):
            profile["items"].append(dict(itemUid=501+i, uin=10001, itemId=item, count=count, expireStamp=0))
    (directory / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for phase in (mode, mode + "-restart"):
        case = "packed-growth-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=60, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
