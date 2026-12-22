-- Aseprite.exe --noinapp -b --script tests/monitor_spec.lua
-- In-memory sprites only. Each check uses real Aseprite cels and events.
local base = app.fs.isFile("extension/monitor.lua") and "extension/" or "../extension/"
local Timeline = dofile(base .. "timeline.lua")
local Monitor = dofile(base .. "monitor.lua")
local checks = 0
local function eq(actual, expected, what)
  assert(actual == expected, ("%s: expected %s, got %s"):format(what, tostring(expected), tostring(actual)))
  checks = checks + 1
end

local rgba = app.pixelColor.rgba
local red, green, blue = rgba(249, 19, 42, 255), rgba(16, 215, 54, 255), rgba(22, 74, 211, 255)
local s = Sprite(16, 16, ColorMode.RGB)
local bottom, group, top, middle
local function dot(pixel)
  local image = Image(1, 1, ColorMode.RGB)
  image:drawPixel(0, 0, pixel)
  return image
end

app.transaction(function()
  bottom = s.layers[1]
  group = s:newGroup()
  middle = s:newLayer()
  middle.parent = group
  top = s:newLayer()
  top.parent = group
  top.stackIndex = 2
  group.stackIndex = 2
  for n = 1, 26 do
    if n > 1 then s:newEmptyFrame() end
    s.frames[n].duration = n <= 6 and 0.2 or n <= 14 and 0.1 or 0.05
    if bottom:cel(n) then
      bottom:cel(n).image = dot(blue)
    else
      s:newCel(bottom, n, dot(blue))
    end
    s:newCel(middle, n, dot(green))
    s:newCel(top, n, dot(red))
  end
  s:newTag(1, 6).name = "Idle"
  s:newTag(7, 14).name = "Walk"
  s:newTag(15, 26).name = "Attack"
end)
app.layer = top
app.frame = s.frames[10]
local m = Monitor.new(Timeline)
m:bind(s)
eq(#m.defs, 3, "tag count")
for i, name in ipairs({ "Idle", "Walk", "Attack" }) do eq(m.defs[i].name, name, "tag order") end

local elapsed = 0
local function step(dt)
  local layer, frame = app.layer.id, app.frame.frameNumber
  elapsed = elapsed + dt
  m:refresh(elapsed / 1000)
  m.timeline:advance(dt)
  local expected = {
    1 + math.floor(elapsed / 200) % 6,
    7 + math.floor(elapsed / 100) % 8,
    15 + math.floor(elapsed / 50) % 12
  }
  for i, n in ipairs(expected) do
    eq(m.timeline:frame(i), n, m.defs[i].name .. " independent at " .. elapsed)
    m:get(n)
  end
  eq(app.layer.id, layer, "editor layer unchanged")
  eq(app.frame.frameNumber, frame, "editor frame unchanged")
end
local function pixel(frame, x, y, expected, what)
  local native = Image(s.width, s.height, ColorMode.RGB)
  native:drawSprite(s, frame)
  local preview = m:get(frame)
  if expected ~= nil then eq(native:getPixel(x, y), expected, what .. " fixture") end
  eq(preview:isEqual(native), true, what .. " matches native composition")
end

-- Warm all 26 frames. Playback should reuse every one of them afterwards.
for i = 1, 48 do step(50) end
eq(m.renders, 26, "one render per source frame")
for i = 1, 75 do step(32) end
eq(m.renders, 26, "warmed playback")
eq(m.hits > 0, true, "cache reused")
step(327)
eq(m.timeline:frame(2), 10, "editing the displayed Walk frame")
pixel(10, 0, 0, red, "initial red top")
pixel(10, 3, 3, 0, "initial transparent point")
local thumb=m:display(10,8,8)
eq(thumb.width,8,"thumbnail width")
eq(thumb.height,8,"thumbnail height")
eq(m:display(10,8,8).id,thumb.id,"thumbnail reused")
eq(m:display(10,32,32).id,m:get(10).id,"integer zoom uses master")
local before = m.renders
app.useTool{ tool = "pencil", color = Color(green), brush = Brush(1), points = { Point(3, 3) } }
step(12)
pixel(10, 3, 3, green, "pencil stroke")
pixel(11, 3, 3, 0, "unmodified neighbour")
eq(m.renders - before, 1, "only edited frame recomposited")
local ref=m:get(10):clone()
ref:resize(8,8)
eq(m:display(10,8,8):isEqual(ref),true,"updated thumbnail matches nearest-neighbour source")
eq(m:display(10,8,8).id~=thumb.id,true,"edit invalidates thumbnail")
eq(m:display(10,7,7).width,7,"viewport resize replaces thumbnail")
app.command.Undo()
step(14)
pixel(10, 3, 3, 0, "undo")
app.command.Redo()
step(17)
pixel(10, 3, 3, green, "redo")

local function edit(what, change, expected)
  app.transaction(change)
  step(83)
  pixel(10, 0, 0, expected, what)
  pixel(18, 0, 0, expected, what .. " offscreen frame")
end
edit("hide layer", function() top.isVisible = false end, green)
edit("show layer", function() top.isVisible = true end, red)
edit("hide group", function() group.isVisible = false end, blue)
edit("show group", function() group.isVisible = true end, red)
edit("reorder inside group", function() top.stackIndex = 1 end, green)
edit("restore order", function() top.stackIndex = 2 end, red)
edit("hide via opacity", function() top.opacity = 0 end, green)
edit("partial opacity", function() top.opacity = 128 end)
edit("full opacity", function() top.opacity = 255 end, red)
app.transaction(function() top:cel(10).position = Point(1, 1) end)
step(41)
pixel(10, 0, 0, green, "cel offset")
pixel(10, 1, 1, red, "shifted cel")

-- Probe the current frame only; a second call at the same time is throttled.
local active = m.timeline:frame(1)
local hidden = (active == 1) and 2 or 1
local probes = m.probes
eq(m:probe(elapsed / 1000, hidden), false, "skip offscreen frame")
eq(m.probes, probes, "no hidden-frame sampling")
eq(m:probe(elapsed / 1000, active), false, "unchanged probe")
eq(m:probe(elapsed / 1000, active), false, "probe throttled")
eq(m.probes, probes + 1, "probe count")
-- Direct pixel writes simulate a change without an undo event. This checks
-- the sampling path, not the availability of physical in-progress strokes.
local transient = top:cel(active).image
transient:drawPixel(0, 0, blue)
eq(m:probe(elapsed / 1000 + 1, active), true, "probe sees a changed pixel")
pixel(active, 0, 0, blue, "sampled pixel")
transient:drawPixel(0, 0, red)
eq(m:probe(elapsed / 1000 + 2, active), true, "probe sees restored pixel")
pixel(active, 0, 0, red, "restored pixel")

-- Tag edits must preserve existing clocks and react to actual frame metadata.
app.transaction(function() s.tags[2].name = "Walk renamed" end)
step(250)
eq(m.defs[2].name, "Walk renamed", "tag rename")
app.transaction(function()
  s.tags[3].aniDir = AniDir.REVERSE
  s.frames[15].duration = 0.071
end)
m:refresh(elapsed / 1000 + 1)
eq(m.defs[3].direction, "reverse", "tag direction")
eq(m.defs[3].durations[1], 71, "frame duration in ms")

-- Force a tiny cache so the eviction policy runs on a small test sprite.
m:bind(s)
m.limit = 2
m:get(1)
local reused = m:get(10).id
m:get(1)
eq(m:get(2).id, reused, "evicted buffer reused")
eq(m.cache[10], nil, "least recently used frame evicted")
eq(m.cache[1] ~= nil, true, "recent frame retained")
eq(m.count, 2, "cache stays bounded")
pixel(2, 4, 4, 0, "eviction clears previous frame pixels")
pixel(10, 4, 4, green, "evicted frame can be redrawn")

app.transaction(function() s:resize(24, 24) end)
m:refresh(12)
eq(m:get(10).width, 24, "canvas resize replaces cached image")
pixel(10, 0, 0, green, "resized sprite")

m:detach()
eq(#m.listeners, 0, "listener handles dropped")
eq(next(m.cache), nil, "frame cache released")
eq(m.spare, nil, "probe storage released")
app.transaction(function() group.isVisible = false end)
eq(m.dirty, false, "old document no longer sends notifications")
local other = Sprite(24, 24, ColorMode.RGB)
m:bind(other)
eq(#m.defs, 1, "single fallback without tags")
eq(m.timeline:frame(1), 1, "fallback starts at frame 1")
eq(m:get(1):isEmpty(), true, "same-size sprite does not reuse old pixels")
other:close()
m:detach()
eq(m.sprite, nil, "closed document safely released")
s:close()

-- In indexed mode a palette edit alone changes the displayed pixels.
local indexed = Sprite(8, 8, ColorMode.INDEXED)
local pal = Palette(2)
pal:setColor(1, Color{r = 249, g = 19, b = 42, a = 255})
indexed:setPalette(pal)
local indexedDot = Image(1, 1, ColorMode.INDEXED)
indexedDot:drawPixel(0, 0, 1)
indexed.layers[1]:cel(1).image = indexedDot
m:bind(indexed)
eq(m:get(1):getPixel(0, 0), red, "initial indexed color")
pal:setColor(1, Color{r = 16, g = 215, b = 54, a = 255})
indexed:setPalette(pal)
m:refresh(1)
eq(m:get(1):getPixel(0, 0), green, "palette-only change")
m:detach()
indexed:close()

-- Editing a linked cel invalidates every frame sharing the underlying image.
local linked = Sprite(8, 8, ColorMode.RGB)
local linkLayer = linked.layers[1]
linkLayer:cel(1).image = dot(red)
linkLayer.isContinuous = true
linked:newFrame(1)
eq(linkLayer:cel(1).image.id, linkLayer:cel(2).image.id, "linked fixture shares image")
m:bind(linked)
eq(m:get(1):getPixel(0, 0), red, "first linked cel")
eq(m:get(2):getPixel(0, 0), red, "second linked cel")
app.frame = linked.frames[1]
app.useTool{ tool = "pencil", color = Color(blue), brush = Brush(1), points = { Point(0, 0) } }
m:refresh(1)
eq(m:get(1):getPixel(0, 0), blue, "edited linked cel")
eq(m:get(2):getPixel(0, 0), blue, "other linked frame updates")
m:detach()
linked:close()
print(("monitor_spec PASS (%d checks)"):format(checks))
