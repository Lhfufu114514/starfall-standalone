local root = CS.UnityEngine.Application.persistentDataPath
local standalone = root .. "/StarfallStandalone/"

local function trace(message)
  local file = io.open(standalone .. "diagnostics/lua.log", "a")
  if file then
    file:write(message .. "\n")
    file:close()
  end
end

local function localModule(name)
  local file = assert(io.open(standalone .. "lua/" .. name .. ".lua", "rb"))
  local source = file:read("a")
  file:close()
  return assert(load(source, "=" .. name, "t"))()
end

trace("entry")
local ok, failure = xpcall(function()
  CS.xasset.Assets.Updatable = false
  CS.SDKManager.Instance.UseSDK = false
  require("LoginMgr")
  require("LoginData")
  require("LoginService")
  local json = localModule("StandaloneJson")
  local store = localModule("StandaloneStore").new(root, json)
  localModule("StandaloneBootstrap").install(store, trace, nil, localModule("StandaloneWallet"))
end, debug.traceback)
if not ok then
  trace("entry-error " .. tostring(failure))
  error(failure, 0)
end
