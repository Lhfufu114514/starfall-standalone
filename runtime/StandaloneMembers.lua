local Members = {}

local function positive(id)
  return math.type(id) == "integer" and id > 0
end

local function array(values)
  if type(values) ~= "table" or #values == 0 then return false end
  local n = 0
  for i in pairs(values) do
    if not positive(i) then return false end
    n = n + 1
  end
  return n == #values
end

local function find(cards, id)
  for _, card in ipairs(cards) do
    if card.cardId == id then return card end
  end
end

-- Called inside a reward transaction. Duplicate conversion belongs to the
-- reward source. Never allocate another identity or reset a returning member.
function Members.acquire(draft, id, allocate)
  if not positive(id) then return nil, "INVALID_MEMBER" end
  local existing = find(draft.cards, id)
  if existing then return existing, false end
  local base = TableData.GetConfig(id, "BaseCard", true)
  local face = base and base.fashion_id and TableData.GetConfig(base.fashion_id, "BaseFashion", true)
  if not face or face.card_id ~= id then return nil, "INVALID_MEMBER" end
  local card = {cardId=id, cardUid=allocate(), level=1, grade=0, quality=0, exp=0, focus=false}
  draft.cards[#draft.cards + 1] = card
  return card, true
end

function Members.valid(profile, json)
  for _, card in ipairs(profile.cards or {}) do
    if card.focus ~= nil and type(card.focus) ~= "boolean" then return false end
  end
  local events = profile.cardEvents
  if events == nil then return true end
  if not json.isArray(events) then return false end
  local seen = {}
  for _, row in ipairs(events) do
    if not json.isObject(row) or not positive(row.cardId) or seen[row.cardId]
        or row.uin ~= profile.actor.uin or not json.isArray(row.eventIds) then return false end
    seen[row.cardId] = true
    for _, id in ipairs(row.eventIds) do
      if not positive(id) then return false end
    end
  end
  return true
end

local function focus(draft, request)
  local id, wanted = request.cardId, request.focus
  if type(wanted) ~= "boolean" then return nil, "INVALID_MEMBER" end
  if id == 0 and not wanted then
    for _, card in ipairs(draft.cards) do card.focus = false end
  else
    local card = positive(id) and find(draft.cards, id)
    if not card then return nil, "INVALID_MEMBER" end
    card.focus = wanted
  end
  return {cardId=id, focus=wanted}
end

local function contains(list, id)
  for _, value in ipairs(list or {}) do
    if value == id then return true end
  end
  return false
end

-- CardListWindow uses the default fashion as the NEW marker. CardStoryWindow
-- sends a title ID for a story tier, or the sound ID for an unlocked voice.
local function canRead(card, base, id)
  if not positive(id) or not base then return false end
  local function owned(fashion)
    return fashion == base.fashion_id or (card.ownFashionIds and card.ownFashionIds[tostring(fashion)] ~= nil)
  end
  if owned(id) then return true end
  if id >= 85010001 and id <= 85010004 then
    local tier = id - 85010001
    for _, story in ipairs(base.story_ids or {}) do
      if tier <= card.quality and tonumber(story:match(":(%d+)$")) == tier then return true end
    end
  elseif contains(base.sound_ids, id) then
    local sound = TableData.GetConfig(id, "BaseCardSound", true)
    return sound and (sound.quality_level or sound.grade_level or sound.grade_fashion)
      and card.quality >= (sound.quality_level or 0) and card.grade >= (sound.grade_level or 0)
      and (not sound.grade_fashion or owned(sound.grade_fashion))
  end
  return false
end

local function report(draft, request)
  if not array(request.infos) then return nil, "INVALID_MEMBER" end
  draft.cardEvents = draft.cardEvents or {}
  for _, info in ipairs(request.infos) do
    if type(info) ~= "table" or not array(info.eventIds) then return nil, "INVALID_MEMBER" end
    local card = positive(info.cardId) and find(draft.cards, info.cardId)
    if not card then return nil, "INVALID_MEMBER" end
    local base = TableData.GetConfig(info.cardId, "BaseCard", true)
    local row = find(draft.cardEvents, info.cardId)
    if not row then
      row = {uin=draft.actor.uin, cardId=info.cardId, eventIds={}}
      draft.cardEvents[#draft.cardEvents + 1] = row
    end
    for _, id in ipairs(info.eventIds) do
      if not canRead(card, base, id) then return nil, "INVALID_MEMBER" end
      if not contains(row.eventIds, id) then row.eventIds[#row.eventIds + 1] = id end
    end
  end
  return {}
end

local function refreshEvents(profile)
  -- ClearAllNew passes a list to a single-event cache update. After the
  -- original callback, refresh from the committed flat event IDs.
  CardMgr.SaveClickedId(profile.cardEvents)
  RedDotMgr.UpdateNode(RED_DOT_DATA_TYPE.CARD)
end

function Members.bind(replies, profile, write)
  replies.GetCardClickedStoryEventsReq = function() return {infos=profile.cardEvents or {}} end
  write("SetCardFocusReq", focus)
  write("ClickCardStoryEventReportReq", report, refreshEvents)
end

return Members
