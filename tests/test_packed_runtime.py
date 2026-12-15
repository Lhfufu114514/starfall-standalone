import json
from pathlib import Path
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("name", ["clock", "items", "wallet", "energy", "mail"])
def test_economy_modules(name):
    run = subprocess.run([lua_command(), f"tests/lua/{name}_test.lua", "."], cwd=ROOT,
                         capture_output=True, encoding="utf-8", errors="replace", timeout=30)
    assert run.returncode == 0, run.stdout + run.stderr
    assert name.upper() + "_OK" in run.stdout


@pytest.mark.parametrize("unavailable", ("Graph", "InputText"))
def test_slot_menu_render_failure_does_not_block_the_login_screen(tmp_path, unavailable):
    program = """
package.path = "runtime/?.lua;" .. package.path
CS = {UnityEngine = {Application = {}}, System = {IO = {Directory = {}}}}
local ui = dofile("tests/lua/menu_fixture.lua")("")
local warnings = 0
FloatTipsUtil = {ShowWarnTips = function() warnings = warnings + 1 end}
local slots = {list = function() return {} end}
local menu = require("StandaloneSaveMenu").new(slots, require("StandaloneSaveView"), function() end)
menu:bind(function() error("unexpected entry") end)
local factory = CS.FairyGUI.UIObjectFactory
local real = factory.NewObject
factory.NewObject = function(kind)
  if kind == arg[1] then error("unavailable") end
  return real(kind)
end
menu:show()
if arg[1] == "InputText" then ui.click("create") end
assert(warnings == 1 and not ui.get("save-manager"), "opaque layer still blocks login")
factory.NewObject = real
menu:show()
ui.click("close")
assert(not ui.get("save-manager"))
"""
    path = tmp_path / "render.lua"
    path.write_text(program, encoding="utf-8")
    run = subprocess.run([lua_command(), str(path), unavailable], cwd=ROOT,
                         capture_output=True, text=True, encoding="utf-8")
    assert run.returncode == 0, run.stderr


def fixture(tmp_path, bootstrap):
    modules = tmp_path / "modules"
    modules.mkdir()
    for name in ("StandaloneJson", "StandaloneItems", "StandaloneClock", "StandaloneSlots", "StandaloneSaveMenu",
                 "StandaloneSaveView", "StandaloneWallet", "StandaloneEnergy", "StandaloneMembers",
                 "StandaloneTeams", "StandaloneGrowth", "StandaloneBadges", "StandaloneStory", "StandaloneGuild",
                 "StandaloneGuildBattle", "StandaloneSeals", "StandaloneSealSynthesis",
                 "StandaloneMail", "StandaloneNotices"):
        (modules / f"{name}.lua").write_bytes((ROOT / f"runtime/{name}.lua").read_bytes())
    (modules / "PackedStore.lua").write_text('''
return {new=function(root, json, seed, mkdir, validate)
  assert(root == TEST_ROOT)
  assert(seed.actor.uin == 10001 and seed.actor.name == "单机 ]=] 玩家")
  assert(seed.large == 9223372036854775806 and math.type(seed.large)=="integer")
  assert(mkdir(root.."/StarfallStandalone"))
  assert(type(validate)=="function" and validate(seed))
  return {profile=seed}
end}
''', encoding="utf-8")
    (modules / "StandaloneBootstrap.lua").write_text(bootstrap, encoding="utf-8")
    seed = tmp_path / "seed.json"
    seed.write_text(json.dumps({"actor": {"uin": 10001, "name": "单机 ]=] 玩家"},
                               "items": [], "cards": [], "badges": [], "storyList": [],
                               "large": 9223372036854775806}, ensure_ascii=False), encoding="utf-8")
    root = tmp_path / "profile"
    (root / "StarfallStandalone/diagnostics").mkdir(parents=True)
    prelude = '''
TEST_ROOT = arg[1]
CS={UnityEngine={Application={persistentDataPath=TEST_ROOT}},xasset={Assets={Updatable=true}},
  SDKManager={Instance={UseSDK=true}},System={IO={Directory={CreateDirectory=function(path)
    assert(path:sub(1,#TEST_ROOT)==TEST_ROOT); return {}
  end}}}}
local calls={}
package.preload.LoginMgr=function() calls.mgr=true; return {} end
package.preload.LoginData=function() assert(calls.mgr); calls.data=true; return {} end
package.preload.LoginService=function() assert(calls.data); calls.service=true; return {} end
CHECK_CALLS=calls
'''
    return modules, seed, root, prelude


def execute(tmp_path, root, prelude, payload):
    path = tmp_path / "start.lua"
    path.write_bytes(prelude.encode("utf-8") + payload)
    return subprocess.run([lua_command(), str(path), str(root)], capture_output=True, text=True, encoding="utf-8")


def test_entry_installs_local_account_with_exact_seed(tmp_path):
    modules, seed, root, prelude = fixture(tmp_path, '''
return {validProfile=function(profile) return profile.actor.uin==10001 end, install=function(store, trace)
  assert(CHECK_CALLS.service and not CS.xasset.Assets.Updatable and not CS.SDKManager.Instance.UseSDK)
  assert(store.profile.actor.uin==10001)
  trace("installed-fixture")
end}
''')
    payload = compose(modules, seed)
    assert payload == compose(modules, seed)
    result = execute(tmp_path, root, prelude, payload)
    assert result.returncode == 0, result.stderr
    assert (root / "StarfallStandalone/diagnostics/lua.log").read_text(encoding="utf-8").splitlines() == [
        "entry packed", "installed-fixture"]


def test_entry_records_original_failure_and_propagates_it(tmp_path):
    modules, seed, root, prelude = fixture(tmp_path, 'error("bootstrap-fixture-failure")')
    result = execute(tmp_path, root, prelude, compose(modules, seed))
    assert result.returncode != 0
    assert "bootstrap-fixture-failure" in result.stderr
    log = (root / "StarfallStandalone/diagnostics/lua.log").read_text(encoding="utf-8")
    assert "entry-error" in log and "bootstrap-fixture-failure" in log


@pytest.mark.parametrize("number", ["NaN", "Infinity", "-Infinity", "1e400", "9223372036854775808"])
def test_seed_rejects_numbers_unsupported_by_local_lua(tmp_path, number):
    seed = tmp_path / "bad.json"
    seed.write_text('{"number":' + number + '}', encoding="utf-8")
    with pytest.raises(ValueError):
        compose(ROOT / "runtime", seed)


@pytest.mark.parametrize("root_variable", ["STARFALL_BASE_ROOT", "STARFALL_RESOURCE_ROOT"])
def test_compose_cli_protects_fixed_input_roots(tmp_path, monkeypatch, capsys, root_variable):
    from tools import compose_packed_runtime

    input_root = tmp_path / "fixed"
    input_root.mkdir()
    output = input_root / "standalone.lua"
    output.write_bytes(b"fixed input")
    monkeypatch.setenv(root_variable, str(input_root))
    monkeypatch.setattr(sys, "argv", ["compose_packed_runtime", "--output", str(output)])
    with pytest.raises(SystemExit, match="^1$"):
        compose_packed_runtime.main()
    assert "runtime output" in capsys.readouterr().err
    assert output.read_bytes() == b"fixed input"
