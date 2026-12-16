"""Regenerate or verify one set of fixed D415 configuration snapshots."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from . import apk_directory, prepare_resources, project_inputs
from .patch_packed_login import ORIGINAL_SHA256
from .toolchain import lua_command


TABLES = ["BaseChapter", "BaseStage", "BaseMonsterGroup", "BaseMap"]
BADGE_TABLES = ["BaseBadge", "BaseBadgeAttribute", "BaseBadgeLevelUp", "BaseBadgeSuit", "BaseBadgeSuitGroup"]
TOWER_TABLES = ["BaseTowerMap"]
RAIDBOSS_TABLES = ["BaseRaidBossReward"]
SELECTORS = {
    "badges": BADGE_TABLES,
    "tower": TOWER_TABLES,
    "raidboss": RAIDBOSS_TABLES,
    "story-modes": [
        "BaseArenaLevel", "BaseArenaMap", "BaseArenaRankReward",
        "BaseArenaRobot", "BaseArenaTargetRule", "BaseStory",
        "BaseStoryCg", "BaseStoryCgChapter", "BaseStoryChapter",
        "BaseStoryMonster", "BaseStoryMonsterCamp", "BaseStoryRelation",
        "BaseWorldBoss", "BaseWorldBossPhase", "BaseWorldBossReward",
        "BaseWorldBossSpawn",
    ],
    "manor": [
        "BaseActivityGameMap", "BaseActivityGameMonster", "BaseManorEvent",
        "BaseManorGoTo", "BaseManorGrid", "BaseManorLevelUp",
        "BaseManorMap", "BaseManorMapSub", "BaseManorNode",
        "BaseManorReward",
    ],
    "rogue": [
        "BaseRogueCardAttribEnhance", "BaseRogueChapter", "BaseRogueDifficulty",
        "BaseRogueEnding", "BaseRogueEvent", "BaseRogueLevel",
        "BaseRogueNode", "BaseRogueNodeReward", "BaseRoguePool",
        "BaseRogueScore", "BaseRogueTalent", "BaseRogueTheme",
        "BaseRogueTreasure",
    ],
    "seals": [
        "BaseSeal", "BaseSealBigAddUp", "BaseSealBigLevelUp",
        "BaseSealBigQualityUp", "BaseSealJob", "BaseSealOnHookLevel",
    ],
}
TOOLS = project_inputs.ROOT / "tools"

# Keep Lua's one-based indices as JSON keys. Only the recorded T arguments
# form a JSON array. Calling each accessor also preserves literal return values.
EXPORT = b"""
assert(_VERSION == "Lua 5.4")
package.path = arg[1] .. "/?.lua;runtime/?.lua"
local json = require("StandaloneJson")
TableData = require("TableData")
Proto = require("Proto")
function T(...) return {__fn__ = {"T", ...}} end

local function project(value)
  if type(value) == "function" then return value() end
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[tostring(key)] = project(member) end
  return result
end

local result = {}
for i = 2, #arg do
  local name, rows = arg[i], {}
  for id in pairs(TableData.GetTable(name)) do
    local row = TableData.GetConfig(id, name)
    assert(row.id == id)
    rows[tostring(id)] = project(row)
  end
  result[name] = rows
end
io.write(json.encode(result))
"""


def extract(tables=TABLES) -> dict[Path, bytes]:
    stage = project_inputs.resource_root() / project_inputs.FROZEN_STAGE
    read = prepare_resources._read_reference_bundle
    modules = read(apk_directory.checked_path(stage / project_inputs.LOGIN_BUNDLE),
                   ORIGINAL_SHA256, ["Proto", "TableData"])
    modules.update(read(apk_directory.checked_path(stage / prepare_resources.LUA_CONFIG_BUNDLE),
                        prepare_resources.LUA_CONFIG_SHA256, tables))
    root = project_inputs.ROOT
    local = apk_directory.checked_path(root / ".local")
    local.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="mainline-", dir=local) as directory:
        temporary = Path(directory)
        for name, data in modules.items():
            (temporary / name).write_bytes(data)
        result = subprocess.run([lua_command(), "-E", "-", temporary.relative_to(root).as_posix(), *tables],
                                cwd=root, input=EXPORT, stdout=subprocess.PIPE, check=True)
    snapshots = json.loads(result.stdout)
    return {TOOLS / f"{name}.json": serialize(snapshots[name]) for name in tables}


def serialize(rows: dict) -> bytes:
    # One row per line keeps later corrections reviewable in Git.
    lines = [f'  "{key}": ' + json.dumps(rows[key], ensure_ascii=False, separators=(",", ":"), sort_keys=True)
             for key in sorted(rows, key=int)]
    return ("{\n" + ",\n".join(lines) + "\n}\n").encode("utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    selector = parser.add_mutually_exclusive_group()
    for label in SELECTORS:
        selector.add_argument("--" + label, dest="selection", action="store_const", const=label,
                              help=f"select only the {label} tables")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--check", action="store_true", help="compare selected files without writing them")
    action.add_argument("--write", action="store_true", help="regenerate selected files in tools/")
    args = parser.parse_args()
    try:
        snapshots = extract(SELECTORS[args.selection]) if args.selection else extract()
        if args.write:
            for path, data in snapshots.items():
                apk_directory.checked_path(path).write_bytes(data)
        else:
            changed = [path.name for path, data in snapshots.items() if path.read_bytes() != data]
            if changed:
                parser.error("snapshot mismatch: " + ", ".join(changed))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    label = "badge" if args.selection == "badges" else args.selection or "mainline"
    print(f"D415 {label} snapshots " + ("written" if args.write else "verified"))


if __name__ == "__main__":
    main()
