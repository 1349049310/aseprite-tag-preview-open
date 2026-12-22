-- Aseprite.exe --noinapp -b --script tests/library_spec.lua
local base = (not app or app.fs.isFile("extension/library.lua")) and "extension/" or "../extension/"
local Library = dofile(base .. "library.lua")
local Timeline = dofile(base .. "timeline.lua")
local checks = 0
local function eq(actual, expected, label)
  assert(actual == expected, ("%s: expected %s, got %s")
    :format(label, tostring(expected), tostring(actual)))
  checks = checks + 1
end
local function def(name, first, durations, direction, occurrence)
  local frames = {}
  for i = 1, #durations do frames[i] = first + i - 1 end
  return { name = name, key = first .. "/" .. frames[#frames] .. "/" .. (occurrence or 1),
           direction = direction or "forward", frames = frames, durations = durations }
end
local function item(tag, repeats, forward)
  return { id = tag.id, repeatCount = repeats, forward = forward }
end
local function sequence(d, frames, times, label)
  eq(table.concat(d.frames, ","), frames, label .. " frames")
  eq(table.concat(d.durations, ","), times, label .. " holds")
end

local lib = Library.new()
lib:sync({})
eq(#lib:compile(), 0, "empty selection")
local ping = def("Walk", 1, { 10, 20, 30, 40 }, "pingpong")
local reverse = def("Walk", 8, { 25, 50, 75 }, "reverse")
local back = def("Left", 12, { 90, 100, 110 }, "pingpong_reverse")
local still = def("Still", 16, { 55 }, "pingpong_reverse")
local pair = def("Right", 17, { 60, 70 }, "pingpong")
local raw = { ping, reverse, back, still, pair }
lib:sync(raw)
local a, b, c, d, e = table.unpack(lib.tags)
local singles = lib:compile()
eq(#singles, 5, "all tags visible by default")
eq(a.id ~= b.id, true, "same display name is allowed")
for i, tag in ipairs(lib.tags) do
  eq(tag.def, raw[i], "live raw definition")
  eq(lib.byId[tag.id], tag, "lookup")
  eq(singles[i].key, tag.id, "stable tag key")
  eq(singles[i].direction, raw[i].direction, "standalone direction")
  eq(singles[i].name, raw[i].name, "standalone name")
end

local draft = { item(b, 2), item(a), item(c), item(d, 2),
                item(b, 1, true), item(c, 1, true), item(e) }
local group = assert(lib:save(nil, "  四方向  ", draft))
eq(group.name, "四方向", "trim title")
eq(group.visible, true, "new playlist visible")
eq(group.items[2].repeatCount, 1, "one repetition by default")
draft[1].repeatCount, draft[2].id, draft[5].forward = 19, "bad", false
eq(group.items[1].repeatCount, 2, "copied repeat count")
eq(group.items[2].id, a.id, "copied source id")
eq(group.items[5].forward, true, "copied direction override")
local defs = lib:compile()
eq(#defs, 6, "playlist and singles coexist")
eq(defs[6].isGroup, true, "playlist marker")
eq(defs[6].key, group.id, "stable playlist key")
eq(defs[6].groupId, group.id, "group speed lookup")
eq(defs[6].direction, "forward", "expanded sequence is already ordered")
sequence(defs[6], "10,9,8,10,9,8,1,2,3,4,3,2,14,13,12,13,16,16,8,9,10,12,13,14,17,18",
         "75,50,25,75,50,25,10,20,30,40,30,20,110,100,90,100,55,55,25,50,75,90,100,110,60,70",
         "mixed directions and repetitions")
eq(reverse.direction, "reverse", "override does not mutate source")
eq(ping.key, "1/4/1", "stable id does not overwrite source key")

local clock = Timeline.new()
clock:sync(defs)
clock:advance(88)
eq(clock:frame(6), 9, "playlist is within the reverse action")
for _, tag in ipairs(lib.tags) do tag.visible = false end
local solo = lib:compile()
eq(#solo, 1, "all source tags can be hidden")
eq(solo[1].key, group.id, "hidden sources still play")
clock:sync(solo)
eq(clock:frame(1), 9, "playlist clock survives layout change")
eq(clock:advance(36), false, "retains fractional hold")
eq(clock:advance(1), true, "playlist frame boundary")
eq(clock:frame(1), 8, "playlist follows original durations")
clock:restart()
for i, frame in ipairs(solo[1].frames) do
  eq(clock:frame(1), frame, "timeline step " .. i)
  clock:advance(solo[1].durations[i])
end
eq(clock:frame(1), 10, "playlist loops back to start")
group.visible = false
eq(#lib:compile(), 0, "hide everything")
a.visible = true
eq(lib:compile()[1].key, a.id, "hidden group does not hide a tag")
group.speed = 1.5
local changed = assert(lib:save(group.id, "New", { item(c, 1, true), item(b, 1) }))
eq(changed, group, "update in place")
eq(changed.visible, false, "keep group visibility")
eq(changed.speed, 1.5, "keep user playback setting")
group.visible = true
sequence(lib:compile()[2], "12,13,14,10,9,8", "90,100,110,75,50,25", "updated order")

-- Keep exact matches before assigning moved duplicates or renamed entries.
local inserted = def("Walk", 6, { 22 })
local renamed = def("Turn", 12, { 100, 200, 300 }, "pingpong_reverse")
lib:sync({ ping, inserted, reverse, renamed, still })
eq(lib.tags[1].id, a.id, "unchanged first duplicate")
eq(lib.tags[2].visible, true, "new duplicate initially visible")
eq(lib.tags[2].id ~= b.id, true, "inserted duplicate gets a new identity")
eq(lib.tags[3].id, b.id, "later unchanged duplicate keeps identity")
eq(lib.tags[3].visible, false, "later duplicate keeps selection")
eq(lib.tags[4].id, c.id, "renamed tag")
eq(lib.byId[c.id].name, "Turn", "label refreshed")
local moved = def("Walk", 30, { 12, 34 }, "forward")
lib:sync({ renamed, ping, inserted, moved })
eq(lib.tags[4].id, b.id, "moved duplicate keeps selection")
sequence(lib:compile()[3], "12,13,14,30,31", "100,200,300,12,34", "source edits propagate")
lib:sync({ renamed, ping })
eq(lib.byId[b.id], nil, "missing source absent from lookup")
sequence(lib:compile()[2], "12,13,14", "100,200,300", "skip deleted source")
lib:sync({ ping })
eq(#lib:compile(), 1, "all-missing group not handed to timeline")
eq(#group.items, 2, "retain missing references for undo")
lib:sync({ ping, moved, renamed })
eq(lib.tags[2].id, b.id, "restored tag reattached")
eq(lib.tags[2].visible, false, "restored selection")
sequence(lib:compile()[2], "12,13,14,30,31", "100,200,300,12,34", "restored playlist")

local function rejected(id, name, items)
  local oldItems = group.items
  local result, message = lib:save(id, name, items)
  eq(result, nil, "reject malformed group")
  eq(type(message) == "string" and #message > 0, true, "explain failure")
  eq(group.items, oldItems, "failed edit is atomic")
  eq(#lib.groups, 1, "no partial insert")
end
rejected("unknown", "New", { item(a) })
rejected(group.id, "    ", { item(a) })
rejected(group.id, "New", {})
rejected(group.id, "New", { item(group) })
rejected(group.id, "New", { item(e) })
for _, bad in ipairs({ 0, -1, 2.5, math.huge, 0 / 0, math.maxinteger, "1", false }) do
  rejected(group.id, "New", { item(a, bad) })
end
rejected(nil, "Too long", { item(a, 6000), item(a, 6000) })
eq(lib:remove("absent"), false, "ignore unknown removal")
eq(lib:remove(group.id), true, "delete playlist")
eq(#lib.groups, 0, "playlist removed")
local other = assert(lib:save(nil, "Other", { item(b, 22000) }))
eq(other.id ~= group.id, true, "removed ids never reused")
lib:sync({ def("Walk", 30, { 12, 34, 56 }) })
eq(#lib:compile(), 0, "external edit cannot bypass expansion limit")
eq(type(other.error), "string", "oversize feedback")
lib:sync({ moved })
eq(#lib:compile()[1].frames, 44000, "bounded group playable again")
eq(other.error, nil, "recovery clears error")

-- Even indistinguishable duplicate tags are independent slots.
local same = Library.new()
local one = def("A", 1, { 5 })
local two = def("A", 1, { 5 }, "forward", 2)
same:sync({ one, two })
local first, second = same.tags[1].id, same.tags[2].id
same.tags[1].visible = false
same:sync({ one, two })
eq(same.tags[1].id, first, "first occurrence stable")
eq(same.tags[2].id, second, "second occurrence stable")
eq(same:compile()[1].key, second, "duplicate visibility independent")

-- Aseprite's no-tag fallback may cover the exact same frames and even have
-- the same name as the tag just deleted. It is a separate preview source.
local fallback = Library.new()
local actual = def("Timeline", 1, { 25, 50, 75 })
local entire = def("Timeline", 1, { 25, 50, 75 })
entire.fallback = true
fallback:sync({ actual })
local source = fallback.tags[1]
source.visible = false
local track = assert(fallback:save(nil, "Run", { item(source) }))
fallback:sync({ entire })
eq(fallback.tags[1].id ~= source.id, true, "new full-timeline identity")
eq(fallback.tags[1].visible, true, "fallback visible even if deleted tag was hidden")
eq(fallback:compile()[1].key, fallback.tags[1].id, "fallback has its own slot")
eq(#fallback:compile(), 1, "deleted member is not played as the entire timeline")
fallback:sync({ actual })
eq(fallback:compile()[1].key, track.id, "restored full-length group member")
source.visible = true
local speeds = Timeline.new()
speeds:sync(fallback:compile())
speeds.tracks[2].rate = 2
speeds:advance(13)
eq(speeds:frame(1), 1, "standalone native hold")
eq(speeds:frame(2), 2, "group speed independent of standalone speed")
speeds:setFrameMs(50)
speeds:restart()
speeds:advance(26)
eq(speeds:frame(1), 1, "standalone fixed hold")
eq(speeds:frame(2), 2, "group speed also applies in fixed mode")
print(("library_spec PASS (%d checks)"):format(checks))
