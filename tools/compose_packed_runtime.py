"""Compose the local account runtime as one plain APK resource."""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import sys
import tempfile

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tools import apk_directory, project_inputs

ROOT = Path(__file__).resolve().parents[1]


def literal(text: str) -> str:
    equals = ""
    while "]" + equals + "]" in text:
        equals += "="
    return "[" + equals + "[" + text + "]" + equals + "]"


def compose(runtime: Path, seed: Path) -> bytes:
    seed_text = seed.read_text(encoding="utf-8")
    def integer(token: str) -> int:
        value = int(token)
        if not -(1 << 63) <= value < (1 << 63):
            raise ValueError("seed integer is outside signed 64-bit range")
        return value

    def real(token: str) -> float:
        value = float(token)
        if not math.isfinite(value):
            raise ValueError("seed real number must be finite")
        return value

    def constant(token: str):
        raise ValueError(f"invalid JSON constant: {token}")

    if not isinstance(json.loads(seed_text, parse_int=integer, parse_float=real, parse_constant=constant), dict):
        raise ValueError("local seed must be a JSON object")
    sources = {name: (runtime / (name + ".lua")).read_text(encoding="utf-8") for name in
               ("StandaloneJson", "StandaloneItems", "PackedStore", "StandaloneWallet", "StandaloneEnergy",
                "StandaloneClock", "StandaloneBootstrap",
                "StandaloneSlots", "StandaloneSaveMenu", "StandaloneSaveView", "StandaloneMembers", "StandaloneTeams",
                "StandaloneGrowth", "StandaloneBadges", "StandaloneStory", "StandaloneGuild",
                "StandaloneGuildBattle", "StandaloneSeals", "StandaloneSealSynthesis",
                "StandaloneMail", "StandaloneNotices")}
    def module(name: str) -> str:
        return "(function()\n" + sources[name] + "\nend)()"
    source = '''local root = CS.UnityEngine.Application.persistentDataPath
local standalone = root .. "/StarfallStandalone/"
local function mkdir(path)
  return CS.System.IO.Directory.CreateDirectory(path) ~= nil
end
mkdir(standalone .. "diagnostics")
local function trace(message)
  local file = io.open(standalone .. "diagnostics/lua.log", "a")
  if file then file:write(message .. "\\n"); file:close() end
end
trace("entry packed")
local ok, failure = xpcall(function()
  CS.xasset.Assets.Updatable = false
  CS.SDKManager.Instance.UseSDK = false
  require("LoginMgr")
  require("LoginData")
  require("LoginService")
'''
    source += "  local json = " + module("StandaloneJson") + "\n"
    source += "  local seed = json.decode(" + literal(seed_text) + ")\n"
    source += "  local Store = " + module("PackedStore") + "\n"
    source += "  local Items = " + module("StandaloneItems") + "\n"
    source += "  local Wallet = " + module("StandaloneWallet") + "\n"
    source += "  local Energy = " + module("StandaloneEnergy") + "\n"
    source += "  local Clock = " + module("StandaloneClock") + "\n"
    source += "  local Bootstrap = " + module("StandaloneBootstrap") + "\n"
    source += "  local Slots = " + module("StandaloneSlots") + "\n"
    source += "  local Menu = " + module("StandaloneSaveMenu") + "\n"
    source += "  local View = " + module("StandaloneSaveView") + "\n"
    source += "  local Members = " + module("StandaloneMembers") + "\n"
    source += "  local Teams = " + module("StandaloneTeams") + "\n"
    source += "  local Mail = " + module("StandaloneMail") + "\n"
    source += "  local Notices = " + module("StandaloneNotices") + "\n"
    source += "  local Growth = " + module("StandaloneGrowth") + "\n"
    source += "  local Badges = " + module("StandaloneBadges") + "\n"
    source += "  local Story = " + module("StandaloneStory") + "\n"
    source += "  local Guild = " + module("StandaloneGuild") + "\n"
    source += "  local GuildBattle = " + module("StandaloneGuildBattle") + "\n"
    source += "  local Seals = " + module("StandaloneSeals") + "\n"
    source += "  local Synthesis = " + module("StandaloneSealSynthesis") + "\n"
    source += '''  local function validate(profile)
    return Bootstrap.validProfile(profile, json) and Members.valid(profile, json) and Teams.valid(profile, json)
      and Items.valid(profile, json) and Energy.valid(profile, json)
      and Growth.valid(profile, json) and Badges.valid(profile, json)
      and Story.valid(profile, json) and Guild.valid(profile, json)
      and GuildBattle.valid(profile, json) and Seals.valid(profile, json)
      and Mail.valid(profile, json)
  end
  local function factory(id)
    return Store.new(root, json, seed, mkdir, validate, Bootstrap.migrateLegacy, id)
  end
  local slots = Slots.new(factory)
  local clock = Clock.new()
  -- T04: one calendar shared by every system: the instance answers "what time
  -- is it" and the module turns that single reading into the period keys.
  local shared = {items=Items, wallet=Wallet, energy=Energy, clock=clock, clockModule=Clock,
    mail=Mail, notices=Notices,
    growth=Growth, members=Members, teams=Teams, badges=Badges, badgeRules=Badges.localRules,
    story=Story, guild=Guild, seals=Seals, sealSynthesis=Synthesis, sealRules=Synthesis.localRules,
    limits={[Energy.ENERGY_ITEM]=Energy.overflow}}
  shared.card = function(profile, id) return Growth.card(profile, id, shared) end
  Bootstrap.install(factory(1), trace, Menu.new(slots, View, trace), json,
    {Members, Teams, Wallet, Energy, Growth, Badges, Story, Guild, GuildBattle, Seals, Mail}, shared)
end, debug.traceback)
if not ok then
  trace("entry-error " .. tostring(failure))
  error(failure, 0)
end
'''
    return source.encode("utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", type=Path, default=ROOT / "runtime")
    parser.add_argument("--seed", type=Path, default=ROOT / "config/local-seed.json")
    parser.add_argument("--output", type=Path, default=ROOT / ".local/packed-build/standalone.lua")
    args = parser.parse_args()
    roots = (project_inputs.base_root(), project_inputs.BASE_ROOT,
             project_inputs.resource_root(), ROOT / "resources/game")

    def runtime_output(path: Path) -> Path:
        for root in dict.fromkeys(roots):
            path = apk_directory.separate_output(apk_directory.checked_path(root), path, "runtime output")
        return path

    try:
        output = runtime_output(args.output)
        payload = compose(args.runtime, args.seed)
        output = runtime_output(output)
        output.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".runtime-", dir=output.parent) as directory:
            temporary = Path(directory) / output.name
            temporary.write_bytes(payload)
            os.replace(temporary, runtime_output(output))
    except (OSError, ValueError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    print(f"Composed {len(payload)} bytes: {args.output}")


if __name__ == "__main__":
    main()
