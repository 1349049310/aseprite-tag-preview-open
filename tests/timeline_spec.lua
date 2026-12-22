-- From the workspace root: lua tests/timeline_spec.lua
-- Or run with Aseprite.exe -b --script tests/timeline_spec.lua
local path = "extension/timeline.lua"
if app and not app.fs.isFile(path) then path = "../extension/timeline.lua" end
local Timeline = dofile(path)
local checks = 0
local function eq(actual, expected, description)
  assert(actual == expected, ("%s: expected %s, got %s")
    :format(description, tostring(expected), tostring(actual)))
  checks = checks + 1
end

local function action(key, first, count, ms, direction)
  local def = { key = key, name = key, frames = {}, durations = {}, direction = direction }
  for i = 1, count do
    def.frames[i], def.durations[i] = first + i - 1, ms
  end
  return def
end

local t = Timeline.new()
t:sync({})
eq(t:frame(1), nil, "empty grid")
eq(t:advance(1234), false, "empty grid stays idle")

-- Use absolute time as an independent reference for three concurrent
-- actions. Simulate irregular ticks, including fractional milliseconds.
local idle = action("Idle", 1, 6, 200, "forward")
local walk = action("Walk", 7, 8, 100, "forward")
local attack = action("Attack", 15, 12, 50, "forward")
t:sync({ idle, walk, attack })
local now = 0
for i = 1, 4096 do
  local dt = (i * 37 % 491) / 4
  local old1, old2, old3 = t:frame(1), t:frame(2), t:frame(3)
  now = now + dt
  local a = 1 + math.floor(now / 200) % 6
  local b = 7 + math.floor(now / 100) % 8
  local c = 15 + math.floor(now / 50) % 12
  eq(t:advance(dt), a ~= old1 or b ~= old2 or c ~= old3, "redraw decision")
  eq(t:frame(1), a, "Idle")
  eq(t:frame(2), b, "Walk")
  eq(t:frame(3), c, "Attack")
end

-- Check exact boundaries and nonuniform holds, including repeated visits
-- to the same source frame on different legs of a ping-pong cycle.
local function cycle(direction, order)
  local clock = Timeline.new()
  local def = action("test", 20, 4, 1, direction)
  def.durations = { 23, 45, 60, 97 }
  clock:sync({ def })
  for i, source in ipairs(order) do
    eq(clock:frame(1), def.frames[source], direction .. " start")
    eq(clock:position(1), source, direction .. " relative position")
    eq(clock:advance(def.durations[source] - 0.5), false, direction .. " hold")
    eq(clock:advance(0.5), true, direction .. " boundary")
    eq(clock:frame(1), def.frames[order[i % #order + 1]], direction .. " next")
  end
end
cycle("forward", { 1, 2, 3, 4 })
cycle("reverse", { 4, 3, 2, 1 })
cycle("pingpong", { 1, 2, 3, 4, 3, 2 })
cycle("pingpong_reverse", { 4, 3, 2, 1, 2, 3 })

for _, direction in ipairs({ "forward", "reverse", "pingpong", "pingpong_reverse" }) do
  local single = Timeline.new()
  single:sync({ action("still", 99, 1, 12, direction) })
  eq(single:advance(1234567890), false, direction .. " still")
  eq(single:frame(1), 99, direction .. " still frame")
  eq(single:stepFrame(1, -1), true, direction .. " single-step")
  eq(single:position(1), 1, direction .. " single-step stays at position one")
end

local pair = Timeline.new()
pair:sync({ action("two", 6, 2, 42, "pingpong_reverse") })
eq(pair:frame(1), 7, "two-frame reverse ping-pong")
eq(pair:advance(84 * 10000000), false, "whole periods need no repaint")
eq(pair:advance(84 * 10000000 + 42), true, "large time step")
eq(pair:frame(1), 6, "two-frame ping-pong alternates")
eq(pair:advance(0), false, "zero time step")
eq(pair:advance(-10), false, "ignore negative step")
eq(pair:advance(42), true, "ignore negative step without shifting phase")

-- A new slot starts at zero. Existing slots keep fractional progress when
-- an unrelated tag changes speed, and when the grid is rebuilt or reordered.
local grid = Timeline.new()
grid:sync({ idle, walk })
grid:advance(399.5)
walk.name = "Walking"
idle.durations[1] = 40
grid:sync({ attack, walk, idle })
eq(grid:frame(1), 15, "inserted action")
eq(grid:frame(2), 10, "renamed action")
grid:sync({ walk, attack })
eq(grid:frame(3), nil, "removed action")
eq(grid:advance(0.5), true, "retained sub-frame progress")
eq(grid:frame(1), 11, "reordered action")
eq(grid:frame(2), 15, "independent new action")
grid:advance(49.5)
eq(grid:frame(2), 16, "new action advances on its own schedule")
grid:sync({})
grid:sync({ walk })
eq(grid:frame(1), 7, "removed then reintroduced action starts fresh")

-- A quarter of the way into the ping-pong return frame and three quarters
-- through the reversed tag's first frame of its second cycle.
local rates = Timeline.new()
local turn = action("turn", 30, 3, 1, "pingpong")
turn.durations = { 40, 80, 100 }
local back = action("back", 10, 3, 64, "reverse")
rates:sync({ turn, back })
rates:advance(240)
eq(rates:frame(1), 31, "return leg at native speed")
eq(rates:frame(2), 12, "reverse cycle at native speed")
rates:setFrameMs(1000 / 24)
eq(rates:frame(1), 31, "native to fixed preserves frame")
eq(rates:frame(2), 12, "native to fixed preserves reverse frame")
rates:setFrameMs(80)
eq(rates:advance(19.5), false, "fixed-to-fixed retains sub-frame phase")
eq(rates:advance(0.5), true, "reverse action reaches its own boundary")
eq(rates:frame(1), 31, "other action not affected")
eq(rates:frame(2), 11, "reverse action advances backwards")
rates:setFrameMs(nil)
eq(rates:frame(1), 31, "fixed to native preserves frame")
eq(rates:advance(39.5), false, "restored native hold")
eq(rates:advance(0.5), true, "restored native boundary")
eq(rates:frame(1), 30, "correct ping-pong leg preserved")
eq(rates:restart(), true, "native restart changes frame")
eq(rates:frame(1), 30, "native restart first frame")
eq(rates:frame(2), 12, "native restart respects reverse direction")
eq(rates:restart(), false, "already at start")

-- A newly bound sprite can receive its fixed rate before the first sync.
local fixed = Timeline.new()
fixed:setFrameMs(25.5)
fixed:sync({ turn, back })
fixed:advance(25.5 * 1.25)
back.name = "renamed"
turn.durations[2] = 120
fixed:sync({ back, attack, turn })
eq(fixed:frame(1), 11, "fixed-rate rename and reorder")
eq(fixed:frame(2), 15, "inserted fixed-rate slot starts at zero")
eq(fixed:frame(3), 31, "duration metadata does not change fixed-rate playback")
eq(fixed:advance(25.5 * 0.5), false, "fixed-rate hold after sync")
fixed:setFrameMs(nil)
fixed:advance(29.5)
eq(fixed:frame(3), 31, "edited native duration applies on mode change")
fixed:advance(0.5)
eq(fixed:frame(3), 32, "edited native duration boundary")
fixed:setFrameMs(25.5)
eq(fixed:restart(), true, "restart on a fixed rate")
eq(fixed:frame(1), 12, "reverse fixed-rate restart")
eq(fixed:advance(25.25), false, "restart clears all previous fractional progress")
eq(fixed:advance(0.25), true, "restart retains fixed rate")
eq(fixed:frame(2), 16, "new slot follows fixed rate")
fixed:sync({})
fixed:sync({ turn })
eq(fixed:advance(25.5), true, "fixed rate survives an empty grid")
eq(fixed:advance(51), false, "ping-pong returns to same source frame")
eq(fixed:advance(25.5), true, "ping-pong continues along return leg")
eq(fixed:frame(1), 30, "fixed-rate wrap")

-- FPS conversions and many small timer updates must agree with an
-- integer reference clock at exact boundaries such as 1 s at 30 FPS.
for _, fps in ipairs({ 24, 30, 60 }) do
  local clock = Timeline.new()
  clock:sync({ action("fraction", 1, 7, 100, "forward") })
  clock:setFrameMs(1000 / fps)
  for i = 1, 2000 do
    clock:advance(1)
    eq(clock:frame(1), 1 + math.floor(i * fps / 1000) % 7, "fractional fixed FPS")
  end
  clock:restart()
  clock:advance(1000)
  eq(clock:frame(1), 1 + fps % 7, "one-second fixed-FPS step")
  clock:advance((1000 / fps) * 7000000)
  eq(clock:frame(1), 1 + fps % 7, "many fixed-rate cycles")
end
for _, invalid in ipairs({ 0, -1, math.huge, 0/0, "24" }) do
  eq(pcall(function() fixed:setFrameMs(invalid) end), false, "reject invalid rate")
end
eq(fixed:advance(25.5), true, "bad input leaves playback mode intact")

local function controls(ms)
  local x = Timeline.new()
  local left = action("left", 10, 3, 100, "forward")
  local right = action("right", 20, 4, 100, "reverse")
  x:setFrameMs(ms)
  x:sync({ left, right })
  local hold = ms or 100
  x:advance(hold * 0.75)
  x.tracks[1].paused = true
  x.tracks[1].rate = 2
  x:advance(hold * 1.25)
  eq(x:position(1), 1, "paused slot stays put")
  eq(x:position(2), 2, "other slot continues in reverse")
  x:sync({ right, left })
  eq(x.tracks[2].paused, true, "pause follows key on reorder")
  eq(x.tracks[1].paused, false, "pause is independent")
  local restored = Timeline.new()
  restored:setFrameMs(ms)
  for i, track in ipairs(x.tracks) do
    restored.tracks[i] = { key = track.key, elapsed = track.elapsed, paused = track.paused }
  end
  restored:sync({ left, right })
  eq(restored.tracks[1].paused, true, "restore paused snapshot")
  eq(restored.tracks[2].paused, false, "restore playing snapshot")
  eq(restored:position(2), 2, "snapshot contains reverse progress")
  restored:advance(hold)
  eq(restored:position(1), 1, "restored paused slot stays put")
  eq(restored:position(2), 1, "restored playing slot advances")
  restored.tracks[1].paused = false
  restored:advance(hold * 0.25)
  eq(restored:position(1), 2, "resume with remaining quarter hold")
  x.tracks[1].paused = true
  eq(x:advance(hold * 90), false, "all paused needs no repaint")
  x:restart()
  eq(x.tracks[1].paused and x.tracks[2].paused, true, "restart retains pause flags")
  eq(x:position(1), 4, "restart at reverse start")
  eq(x:position(2), 1, "restart at forward start")
  eq(x:seek(10, 1), false, "ignore a removed slot")
  eq(x:position(10), nil, "missing position")
  eq(x:stepFrame(10, 1), false, "ignore keyboard input on removed slot")
  eq(x:seek(1, 3.7), true, "scrub valid slot")
  eq(x:position(1), 4, "scrub rounds to nearest position")
  x:seek(1, -99)
  eq(x:position(1), 1, "clamp before tag")
  x:seek(1, 99)
  eq(x:position(1), 4, "clamp after tag")
  x:stepFrame(1, 1)
  eq(x:frame(1), 20, "right arrow wraps in source order")
  x:stepFrame(1, -1)
  eq(x:position(1), 4, "left arrow wraps in source order")
  x:stepFrame(1, -5)
  eq(x:frame(1), 22, "multi-step backward")
  eq(x:position(2), 1, "other paused slot unaffected")
  x:advance(hold * 3)
  eq(x:position(1), 3, "keyboard seek does not unpause")
  x.tracks[1].paused = false
  x:advance(hold)
  eq(x:position(1), 2, "playback resumes in tag direction")
  x.tracks[2].paused = false
  x:advance(hold * 0.5)
  eq(x:position(2), 2, "rate retained across pause and reorder")
end
controls(nil)
controls(41.25)

for _, direction in ipairs({ "pingpong", "pingpong_reverse" }) do
  local x = Timeline.new()
  local tag = action("flip", 21, 4, 1, direction)
  tag.durations = { 50, 30, 45, 70 }
  x:sync({ tag })
  x:advance(50 + 30 + 45 + 70 + 1)
  local from, target, endpoint = 3, 2, 1
  if direction == "pingpong_reverse" then from, target, endpoint = 2, 3, 4 end
  eq(x:position(1), from, "return leg original position")
  x:seek(1, target)
  eq(x:frame(1), tag.frames[target], "return leg seek")
  eq(x:advance(tag.durations[target] - 0.25), false, "seek starts a full hold")
  x:advance(0.25)
  eq(x:position(1), endpoint, "return leg still heads back")
  x.tracks[1].paused = true
  x:setFrameMs(17)
  x:seek(1, target)
  x:advance(2000)
  eq(x:position(1), target, "paused fixed-rate seek")
  x:setFrameMs(nil)
  x.tracks[1].paused = false
  x:advance(tag.durations[target])
  eq(x:position(1), from, "outward leg maintained after mode switch")
end

local group = { key = "repeat", isGroup = true, direction = "forward",
                frames = { 98, 9, 9, 98 }, durations = { 25, 40, 65, 90 } }
local scrub = Timeline.new()
scrub:sync({ group })
scrub:seek(1, 2)
eq(scrub:frame(1), 9, "first occurrence of repeated source frame")
scrub:stepFrame(1, 1)
eq(scrub:frame(1), 9, "same source frame after stepping")
eq(scrub:position(1), 3, "second occurrence counts separately")
scrub:advance(64)
eq(scrub:position(1), 3, "repeated frame retains its own duration")
scrub:advance(1)
eq(scrub:position(1), 4, "last group position")
scrub:stepFrame(1, 1)
eq(scrub:position(1), 1, "wrap repeated group endpoint")
scrub:setFrameMs(40)
scrub:seek(1, 3)
scrub:advance(39)
eq(scrub:position(1), 3, "fixed-rate seek starts at frame start")
scrub:advance(1)
eq(scrub:position(1), 4, "fixed-rate repeated group boundary")

print(("timeline_spec PASS (%d checks)"):format(checks))
