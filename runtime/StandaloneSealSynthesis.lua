-- BaseSeal supplies all recipe data, including the probability in ten-thousandths.
-- The original UI consumes an aggregate count of successes and one refund per
-- failure. Independent trials within a batch are the replaceable offline choice.
local Synthesis = {}
local SCALE = 10000

Synthesis.localRules = {
  roll = function() return math.random(SCALE) end,
}

local function positive(n)
  return math.type(n) == "integer" and n > 0 and n <= 0x7fffffff
end

local function seal(id)
  if not positive(id) then return end
  local base = TableData.GetConfig(id, "BaseSeal", true)
  local item = base and TableData.GetConfig(id, "BaseItem", true)
  if item and item.type == ProtoEnum.ITEM_TYPE.SEAL then return base end
end

local function tuple(id, count)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=count}
end

local function appendCosts(costs, rows, attempts)
  if type(rows) ~= "table" or #rows == 0 then return false end
  for i = 1, #rows do
    local text = rows[i]
    if type(text) ~= "string" then return false end
    local id, count = text:match("^1:(%d+):(%d+)$")
    id, count = tonumber(id), tonumber(count)
    if not positive(id) or not positive(count) or not TableData.GetConfig(id, "BaseItem", true) then
      return false
    end
    costs[#costs+1] = tuple(id, count * attempts)
  end
  return true
end

function Synthesis.apply(draft, request, shared, allocate, now, json)
  if type(request) ~= "table" or not positive(request.count)
      or (request.useLucky ~= nil and type(request.useLucky) ~= "boolean") then
    return nil, "INVALID_SEAL"
  end
  local source = seal(request.sealId)
  if not source then return nil, "INVALID_SEAL" end
  if not source.next_seal_id then return nil, "SEAL_LEVEL_MAX" end
  local target = seal(source.next_seal_id)
  if not target or target.job ~= source.job or target.attr_type ~= source.attr_type
      or target.level ~= source.level + 1 or not positive(source.cost_seal)
      or request.count % source.cost_seal ~= 0 then return nil, "INVALID_SEAL" end

  -- count is the input quantity. Worn copies were removed from inventory at
  -- equip time, so the wallet can reserve the entire available bag balance.
  local attempts = request.count // source.cost_seal
  local costs = {tuple(source.id, request.count)}
  local probability = source.pro
  if not positive(probability) or not appendCosts(costs, source.cost, attempts) then
    return nil, "INVALID_SEAL"
  end
  if request.useLucky then
    if not positive(source.add_pro) or not appendCosts(costs, source.cost_lucky, attempts) then
      return nil, "INVALID_SEAL"
    end
    probability = probability + source.add_pro
  end
  if probability > SCALE then return nil, "INVALID_SEAL" end

  -- Preflight before drawing. A refund from this very batch cannot fund it.
  if not shared.wallet.check(draft, costs, shared, now) then return nil, "ITEM_NOT_ENOUGH" end
  local successes = attempts
  if probability < SCALE then
    local rules = shared.sealRules or Synthesis.localRules
    for _ = 1, attempts do
      local ticket = rules.roll()
      if not positive(ticket) or ticket > SCALE then return nil, "INVALID_SEAL" end
      if ticket > probability then successes = successes - 1 end
    end
  end
  local grants = {}
  if successes > 0 then grants[1] = tuple(target.id, successes) end
  if attempts > successes then grants[#grants+1] = tuple(source.id, attempts - successes) end
  local batch, reason = shared.wallet.apply(draft, costs, grants, shared, allocate, now)
  if not batch then return nil, reason end
  local rewards, code = shared.wallet.rewardTuples(batch)
  if not rewards then return nil, code end
  return {gainItems=rewards}
end

return Synthesis
