"""D415 mailbox and code windows on the packed dispatcher and save slots."""

import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_mail_and_exchange_code_original_client(tmp_path):
    modules = ("MailData", "MailService", "MailMgr", "RedDot_Mail", "MailWindow", "CodeWindow",
               "PlayerWindow", "GlobalConst", "Util")
    if any(not (REFERENCE_ROOT / f"{name}.lua").is_file() for name in modules):
        pytest.skip("Run python -m tools.prepare_resources to prepare the locked D415 consumers")
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    (directory / "slots/2").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_text(encoding="utf-8"))
    profile.pop("mail", None)
    profile["actor"]["createStamp"] = 1796990000
    (directory / "profile.json").write_text(
        json.dumps(dict(schema=1, session=3, revision=4, profile=profile)), encoding="utf-8"
    )
    for case in ("packed-mail", "packed-mail-restart"):
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable],
            cwd=ROOT, capture_output=True, timeout=90, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
