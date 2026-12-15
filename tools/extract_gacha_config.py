"""Regenerate or verify the D415 recruitment snapshots from the pinned bundles."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from . import apk_directory, prepare_resources, project_inputs
from .patch_packed_login import ORIGINAL_SHA256
from .toolchain import lua_command


TABLES = ["BaseGacha", "BaseGachaMode", "BaseGachaBottomPool", "BaseGachaBottomUp"]
TOOLS = project_inputs.ROOT / "tools"
POOLS = TOOLS / "gacha_pools_extracted.json"
BOTTOM = TOOLS / "bottom_pool_extracted.json"

# Use the client's table constructor and lookups. Repeated constants are shared
# between rows in the bytecode and cannot be assigned by scanning them in order.
EXPORT = b"""
assert(_VERSION == "Lua 5.4")
package.path = arg[1] .. "/?.lua;runtime/?.lua"
local json = require("StandaloneJson")
TableData = require("TableData")
Proto = require("Proto")
function T(id) return id end  -- retain the word key from the name accessor

local result = {BaseCardStar = {}}
for i = 2, #arg do
  local name, rows = arg[i], {}
  for id in pairs(TableData.GetTable(name)) do
    local row = TableData.GetConfig(id, name)
    assert(row.id == id)
    if name == "BaseGacha" then
      local copy = {}
      for k, v in pairs(row) do copy[k] = v end
      row = copy
      row.name = row.name()
      assert(TableData.GetConfig(row.name, "BaseWord_cn", true))
      assert(#row.content == 11)
      for _, index in ipairs({3, 6, 9, 11}) do
        for card in row.content[index]:gmatch("[^:]+") do
          local config = assert(TableData.GetConfig(tonumber(card), "BaseCard", true))
          result.BaseCardStar[card] = assert(config.star)
        end
      end
    end
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b) return a.id < b.id end)
  result[name] = rows
end
io.write(json.encode(result))
"""


def extract() -> dict[Path, bytes]:
    stage = project_inputs.resource_root() / project_inputs.FROZEN_STAGE
    read = prepare_resources._read_reference_bundle
    modules = read(apk_directory.checked_path(stage / project_inputs.LOGIN_BUNDLE),
                   ORIGINAL_SHA256, ["Proto", "TableData"])
    modules.update(read(apk_directory.checked_path(stage / prepare_resources.LUA_CONFIG_BUNDLE),
                        prepare_resources.LUA_CONFIG_SHA256, TABLES + ["BaseCard", "BaseWord_cn"]))
    root = project_inputs.ROOT
    local = apk_directory.checked_path(root / ".local")
    local.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="gacha-", dir=local) as directory:
        temporary = Path(directory)
        for name, data in modules.items():
            (temporary / name).write_bytes(data)
        result = subprocess.run([lua_command(), "-E", "-", temporary.relative_to(root).as_posix(), *TABLES],
                                cwd=root, input=EXPORT, stdout=subprocess.PIPE, check=True)
    pools = json.loads(result.stdout)
    bottom = pools.pop("BaseGachaBottomPool")
    return {path: (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
            for path, value in ((POOLS, pools), (BOTTOM, bottom))}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--check", action="store_true", help="compare both files without writing them")
    action.add_argument("--write", action="store_true", help="regenerate both files in tools/")
    args = parser.parse_args()
    try:
        snapshots = extract()
        if args.write:
            for path, data in snapshots.items():
                apk_directory.checked_path(path).write_bytes(data)
        else:
            changed = [path.name for path, data in snapshots.items() if path.read_bytes() != data]
            if changed:
                parser.error("snapshot mismatch: " + ", ".join(changed))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    print("D415 recruitment snapshots " + ("written" if args.write else "verified"))


if __name__ == "__main__":
    main()
