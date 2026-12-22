-- In-memory selection and playlists for one sprite. Store references by ID,
-- never by display name, index in the grid, or an Aseprite object handle.
local Library = {}
Library.__index = Library
local MAX_FRAMES = 65536
local tooLong = "单个组合展开后不能超过 " .. MAX_FRAMES .. " 帧。"

function Library.new()
  return setmetatable({ tags = {}, groups = {}, byId = {}, nextId = 0, missing = {} }, Library)
end

local function allocate(self, kind)
  self.nextId = self.nextId + 1
  return kind .. self.nextId
end

local function range(def)
  return def.frames[1] .. "/" .. def.frames[#def.frames]
end

-- A synthetic full-timeline slot never replaces a deleted full-length tag,
-- even if the user had named the latter "Timeline".
local fallbackKey = {}

-- Match in passes, not greedily per tag. An inserted duplicate must not
-- claim the identity of an unchanged tag later in the list. For genuinely
-- indistinguishable tags, consume old occurrences in timeline order.
function Library:sync(raw)
  local tags, used, byId = {}, {}, {}
  local function match(source, key)
    local buckets = {}
    for i = #source, 1, -1 do
      local tag = source[i]
      if not used[tag.id] then
        local k = tag.def.fallback and fallbackKey or key(tag.def)
        if k then
          local list = buckets[k] or {}
          list[#list + 1] = tag
          buckets[k] = list
        end
      end
    end
    for i, def in ipairs(raw) do
      if not tags[i] then
        local list = buckets[def.fallback and fallbackKey or key(def)]
        if list and #list > 0 then
          local tag = table.remove(list)
          tags[i], used[tag.id] = tag, true
        end
      end
    end
  end
  local function exact(def) return range(def) .. "/" .. def.name end
  match(self.tags, exact)
  match(self.missing, exact)
  -- Extending one of several same-name tags usually keeps one endpoint.
  match(self.tags, function(def) return def.frames[1] .. "/" .. def.name end)
  match(self.tags, function(def) return def.frames[#def.frames] .. "/" .. def.name end)
  match(self.tags, function(def) return def.name end)
  match(self.tags, function(def) return def.key end)
  match(self.tags, range)
  for i, def in ipairs(raw) do
    local tag = tags[i] or { id = allocate(self, "tag"), visible = true }
    tag.name, tag.def = def.name, def
    tags[i], byId[tag.id] = tag, tag
  end

  -- Preserve only enough information to reconnect a deleted and then
  -- restored playlist member. Never retain a deleted tag's frame arrays.
  local referenced, missing = {}, {}
  for _, group in ipairs(self.groups) do
    for _, item in ipairs(group.items) do referenced[item.id] = true end
  end
  for _, source in ipairs({ self.tags, self.missing }) do
    for _, tag in ipairs(source) do
      if referenced[tag.id] and not used[tag.id] then
        local frames = tag.def.frames
        tag.def = { name = tag.name, frames = { frames[1], frames[#frames] },
                    fallback = tag.def.fallback }
        missing[#missing + 1] = tag
      end
    end
  end
  self.tags, self.byId, self.missing = tags, byId, missing
end

-- Inactive documents only need the range endpoints, names and keys for
-- matching. Release frame durations until the preview next binds this file.
function Library:compact()
  for _,tag in ipairs(self.tags) do
    local d=tag.def
    tag.def={name=d.name,key=d.key,fallback=d.fallback,frames={d.frames[1],d.frames[#d.frames]}}
  end
end

-- Match the standalone timeline's ping-pong loop: each end is held once.
local function cycle(def, forward)
  local dir = not forward and def.direction
  local n = #def.frames
  local bounce = dir == "pingpong" or dir == "pingpong_reverse"
  local reverse = dir == "reverse" or dir == "pingpong_reverse"
  return bounce and math.max(n, 2 * n - 2) or n, reverse
end

local function length(byId, items)
  local total = 0
  for _, item in ipairs(items) do
    local tag = byId[item.id]
    if tag then
      local size = cycle(tag.def, item.forward)
      if item.repeatCount > math.floor((MAX_FRAMES - total) / size) then return nil end
      total = total + size * item.repeatCount
    end
  end
  return total
end

function Library:save(id, name, items)
  local group
  if id ~= nil then
    for _, g in ipairs(self.groups) do if g.id == id then group = g break end end
    if not group then return nil, "找不到要修改的组合。" end
  end
  name = type(name) == "string" and name:match("^%s*(.-)%s*$")
  if not name or name == "" then return nil, "请输入组合名称。" end
  if type(items) ~= "table" or #items == 0 then return nil, "请至少添加一个动作。" end
  if #items > MAX_FRAMES then return nil, tooLong end
  local saved = {}
  for i, item in ipairs(items) do
    if type(item) ~= "table" or not self.byId[item.id] then
      return nil, "第 " .. i .. " 个动作已不存在，请移除或重新选择。"
    end
    local count = item.repeatCount
    if count == nil then count = 1 end
    if type(count) ~= "number" or count < 1 or count % 1 ~= 0 then
      return nil, "重复次数必须是正整数。"
    end
    saved[i] = { id = item.id, repeatCount = count, forward = item.forward == true }
  end
  if not length(self.byId, saved) then return nil, tooLong end
  if not group then
    group = { id = allocate(self, "group"), visible = true }
    self.groups[#self.groups + 1] = group
  end
  group.name, group.items, group.error = name, saved, nil
  return group
end

function Library:remove(id)
  for i, group in ipairs(self.groups) do
    if group.id == id then
      table.remove(self.groups, i)
      return true
    end
  end
  return false
end

local function expand(group, byId)
  -- Recheck the limit because a tag may have grown since the last save.
  local total = length(byId, group.items)
  if not total then group.error = tooLong return nil end
  group.error = nil
  if total == 0 then return nil end
  local frames, durations = {}, {}
  for _, item in ipairs(group.items) do
    local tag = byId[item.id]
    if tag then
      local def = tag.def
      local n = #def.frames
      local size, reverse = cycle(def, item.forward)
      for _ = 1, item.repeatCount do
        for step = 1, size do
          local i = step <= n and step or 2 * n - step
          if reverse then i = n + 1 - i end
          frames[#frames + 1] = def.frames[i]
          durations[#durations + 1] = def.durations[i]
        end
      end
    end
  end
  return { key = group.id, groupId = group.id, isGroup = true, name = group.name,
           direction = "forward", frames = frames, durations = durations }
end

function Library:compile()
  local defs = {}
  for _, tag in ipairs(self.tags) do
    if tag.visible then
      local def = tag.def
      defs[#defs + 1] = { key = tag.id, name = tag.name, direction = def.direction,
                          frames = def.frames, durations = def.durations }
    end
  end
  for _, group in ipairs(self.groups) do
    if group.visible then
      local def = expand(group, self.byId)
      if def then defs[#defs + 1] = def end
    end
  end
  return defs
end

return Library
