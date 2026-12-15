"""D415 seal service, full wallet transactions and two independent logins."""

import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


@pytest.mark.parametrize("level", [29, 30, 39, 40])
def test_seals_across_original_services(tmp_path, level):
    folder = tmp_path / "StarfallStandalone"
    (folder / "diagnostics").mkdir(parents=True)
    (folder / "slots" / "2").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    p = json.loads(seed.read_text(encoding="utf-8"))
    p["actor"]["level"] = level
    p["cards"][1]["cardId"] = 10000106
    p["items"][1]["count"] = 500000
    inventory = [(21172101, 7), (21172102, 1), (21172201, 2), (21172301, 1),
                 (21171101, 1), (21000502, 25000), (21000512, 10), (21000521, 50),
                 (21172106, 4), (21000023, 6)]
    for i, (item, count) in enumerate(inventory):
        p["items"].append(dict(itemUid=501+i, uin=10001, itemId=item, count=count, expireStamp=0))
    (folder / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=p)), encoding="utf-8"
    )
    phases = ["play", "restart"] if level in (30, 40) else ["play"]
    for phase in phases:
        case = f"packed-seals-{level}-{phase}"
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=100, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout


def test_seal_growth_curves_and_persisted_validation():
    run = subprocess.run(
        [lua_command(), "tests/lua/seal_curves_test.lua", str(REFERENCE_ROOT)],
        cwd=ROOT, capture_output=True, timeout=30, encoding="utf-8", errors="replace",
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "SEAL_CURVES_OK" in run.stdout
