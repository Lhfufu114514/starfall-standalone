-- Base tables use kind:target:amount. BadgeInfo uses a different format,
-- target:flat:percent, parsed separately by the original CardData module.
return function(source)
  local result = {}
  for _, attr in ipairs(source or {}) do
    local fields = Split(attr, ":")
    local kind, id, n = tonumber(fields[1]), tonumber(fields[2]), tonumber(fields[3])
    if #fields == 2 then kind, id, n = 1, kind, id end
    assert(kind == 1 or kind == 2)
    result[id] = {type=kind, id=id, value=kind == 1 and n or 0,
      valuePer=kind == 2 and n or 0, tipsType=tonumber(fields[4])}
  end
  return result
end
