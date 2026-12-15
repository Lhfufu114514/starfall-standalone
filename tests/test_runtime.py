import subprocess
import sys

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.compose_packed_runtime import compose
from tools.toolchain import lua_command


def stage_runtime(tmp_path):
    for directory in ("lua", "diagnostics"):
        (tmp_path / "StarfallStandalone" / directory).mkdir(parents=True)
    for module in (ROOT / "runtime").glob("Standalone*.lua"):
        (tmp_path / "StarfallStandalone/lua" / module.name).write_bytes(module.read_bytes())
    (tmp_path / "o").write_bytes((ROOT / "runtime/entry.lua").read_bytes())


def run_case(case, tmp_path):
    result = subprocess.run(
        [lua_command(), str(ROOT / "tests/lua/runtime_test.lua"), str(ROOT), str(REFERENCE_ROOT), str(tmp_path), case,
         sys.executable],
        encoding="utf-8", errors="replace", capture_output=True, cwd=ROOT, check=False,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert f"RUNTIME_OK {case}" in result.stdout


@pytest.mark.parametrize("case", (
    "packed-legacy", "packed-backup", "packed-newer", "packed-broken",
    "packed-backup-cancel", "packed-backup-retry", "packed-backup-cancel-retry",
    "packed-backup-session-failure",
))
def test_production_login_and_profile_protection(tmp_path, case):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case(case, tmp_path)
    if case in ("packed-legacy", "packed-backup"):
        run_case("packed-restart", tmp_path)


def test_committed_profile_reaches_original_reader_and_survives_restart(tmp_path):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case("packed-change", tmp_path)
    run_case("packed-replay", tmp_path)


@pytest.mark.parametrize("case", ("packed-slots", "packed-slot-retry"))
def test_packed_save_selection_management_and_switch(tmp_path, case):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    for slot in range(2, 7):
        (tmp_path / f"StarfallStandalone/slots/{slot}").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case(case, tmp_path)


def test_original_members_and_teams_across_two_processes(tmp_path):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case("packed-roster", tmp_path)
    run_case("packed-roster-restart", tmp_path)


def test_energy_and_wallet_through_original_services(tmp_path):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "StarfallStandalone/slots/2").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case("packed-wallet", tmp_path)
    run_case("packed-wallet-restart", tmp_path)


def test_calendar_is_armed_by_login_and_advanced_by_the_shared_timer(tmp_path):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case("packed-calendar", tmp_path)
    run_case("packed-calendar-restart", tmp_path)


@pytest.mark.parametrize("case", ["packed-calendar-cutover", "packed-calendar-legacy"])
def test_purchase_calendar_at_reset(tmp_path, case):
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    run_case(case, tmp_path)


def test_packed_session_commit_reaches_next_original_reader(tmp_path):
    # Add one test operation to the local request table. The production entry,
    # storage, waiter, scene handler and original scene consumer run unmodified.
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    payload = compose(ROOT / "runtime", ROOT / "config/local-seed.json")
    marker = b"  return replies\n"
    assert payload.count(marker) == 1
    fixture = b"""
  replies.ChangeNameReq = function(request, context)
    local saved, reason = context.session:transact("scene:" .. context.sequence, {}, function(draft)
      draft.scenes[1].currentStage = 50110102
      if request.reject then return nil, "REVISION_CONFLICT" end
      return {stage = draft.scenes[1].currentStage}
    end)
    if not saved then return nil, reason end
    return {}
  end
"""
    (tmp_path / "o").write_bytes(payload.replace(marker, fixture + marker))
    run_case("packed-session-read", tmp_path)


@pytest.mark.parametrize("case", ("json", "store", "home", "refusal", "broken-storage", "broken-seed"))
def test_runtime(case, tmp_path):
    stage_runtime(tmp_path)
    run_case(case, tmp_path)


@pytest.mark.parametrize("case", ("store-commit", "store-ack-error", "store-ack-timeout", "store-ack-mismatch",
                                  "store-late-ack", "store-ack-read-crossed", "store-ack-io",
                                  "store-response-mismatch", "store-request-io", "store-in-flight"))
def test_file_bridge(case, tmp_path):
    stage_runtime(tmp_path)
    if case == "store-request-io":
        (tmp_path / "StarfallStandalone/bridge-request.pending").mkdir()
    elif case == "store-ack-io":
        (tmp_path / "StarfallStandalone/bridge-ack.json").mkdir()
    run_case(case, tmp_path)


@pytest.mark.parametrize("case", ("encode-enter", "dispatch-before", "dispatch-after", "dispatch-after-deferred",
                                  "last-initial-reply", "last-dispatch-after"))
def test_failed_login_can_be_retried(case, tmp_path):
    stage_runtime(tmp_path)
    run_case(case, tmp_path)


def test_home_after_lua_process_restart(tmp_path):
    stage_runtime(tmp_path)
    run_case("home", tmp_path)
    run_case("restart", tmp_path)


@pytest.mark.parametrize("case", ("navigation-first", "navigation-legacy", "navigation-conflict",
                                  "navigation-invalid-schema", "navigation-higher"))
def test_original_navigation_from_local_login(case, tmp_path):
    stage_runtime(tmp_path)
    run_case(case, tmp_path)
    if case == "navigation-legacy":
        run_case("navigation-restart", tmp_path)


def test_cancelled_store_wait_cannot_finish_old_login(tmp_path):
    stage_runtime(tmp_path)
    run_case("cancel-bridge", tmp_path)


@pytest.mark.parametrize("case", ("recovery-missing", "recovery-old-pid", "recovery-old-start", "recovery-float-pid",
                                  "recovery-timeout", "recovery-cancel"))
def test_bridge_recovery_before_first_request(case, tmp_path):
    stage_runtime(tmp_path)
    run_case(case, tmp_path)
