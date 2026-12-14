import os
from pathlib import Path
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]


def run_lua(case, directory):
    from tools.toolchain import lua_command

    result = subprocess.run(
        [lua_command(), str(ROOT / "tests/lua/packed_store_test.lua"), str(directory), case],
        cwd=ROOT, env={**os.environ, "PACKED_STORE_TEST_PYTHON": sys.executable},
        encoding="utf-8", errors="replace", capture_output=True, timeout=45,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert f"PACKED_STORE_OK {case}" in result.stdout


@pytest.fixture
def store_root(tmp_path):
    (tmp_path / "StarfallStandalone").mkdir()
    return tmp_path


def test_first_login_and_restart(store_root):
    run_lua("first-login", store_root)
    run_lua("restart", store_root)


def test_recovery_survives_interruption_and_a_fresh_process(store_root):
    run_lua("interrupt-after-recovery", store_root)
    run_lua("recover-after-restart", store_root)
    run_lua("reopen-after-repair", store_root)


@pytest.mark.parametrize("case", (
    "compare-and-swap", "invalid-profile", "invalid-storage", "counter-exhausted",
    "main-missing", "backup-rename-failure", "write-failure", "flush-failure",
    "close-failure", "main-open-failure", "read-failure", "business-invalid-storage",
    "business-invalid-save", "business-invalid-seed",
))
def test_store_contract(case, store_root):
    run_lua(case, store_root)


@pytest.mark.parametrize("case", (
    "future-envelope", "future-profile", "future-ledger", "future-backup",
    "future-only", "recovery-flag", "stale-session", "legacy-migration",
    "atomic-change", "reject-change", "reentrant", "invalid-operation",
    "id-allocation", "interrupted-change", "invalid-receipts", "production-shape",
    "array-shape", "profile-schema", "request-isolation",
    "future-payload", "alias-lock", "no-false-version", "legacy-empty-lists", "migration-error", "wallet-legacy",
))
def test_shared_profile(case, store_root):
    run_lua(case, store_root)


def test_committed_result_survives_lost_reply_and_process_restart(store_root):
    run_lua("commit-before-reply", store_root)
    run_lua("resume-result", store_root)


def test_wallet_batch_rolls_back_competes_and_replays_across_processes(store_root):
    run_lua("wallet-commit", store_root)
    run_lua("wallet-resume", store_root)


@pytest.mark.parametrize("case", (
    "slot-empty", "slot-distinct", "slot-recycle", "slot-recover", "slot-fault",
    "slot-menu", "slot-read-error", "slot-session", "slot-session-close", "slot-session-fault",
    "slot-session-recovery", "members", "teams", "formation",
))
def test_multiple_slots(case, store_root):
    for index in range(2, 9):
        (store_root / "StarfallStandalone" / "slots" / str(index)).mkdir(parents=True)
    run_lua(case, store_root)


def test_directory_can_be_supplied_by_the_caller(tmp_path):
    (tmp_path / "directory-for-store").mkdir()
    run_lua("create-directory", tmp_path)


if __name__ == "__main__" and sys.argv[1] == "--replace":
    # The Windows Lua CRT lacks POSIX replacement semantics. Use the OS's
    # atomic replacement on the same real test files as the Android call.
    os.replace(sys.argv[2], sys.argv[3])
