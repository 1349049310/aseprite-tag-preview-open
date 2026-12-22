-- Each preview slot has a separate local clock. Elapsed time is stored
-- in milliseconds for native playback, or in frames for a fixed rate.
local Timeline = {}
Timeline.__index = Timeline

function Timeline.new()
  return setmetatable({ tracks = {} }, Timeline)
end

-- The end times are exclusive. Locate a new frame in logarithmic time
-- even when a slow UI tick spans many complete cycles.
local function locate(track)
  local low, high = 1, #track.ends
  while low < high do
    local mid = math.floor((low + high) / 2)
    if track.elapsed < track.ends[mid] then
      high = mid
    else
      low = mid + 1
    end
  end
  track.step = low
end

local function compile(def, previous, frameMs)
  local count = #def.frames
  assert(count > 0 and count == #def.durations, "expected one duration per frame")
  local elapsed = previous and previous.elapsed or 0
  local track = { key = def.key, frames = {}, ends = {}, period = 0, count = count,
                  paused = previous and previous.paused or false, rate = previous and previous.rate }
  local function append(i)
    local duration = def.durations[i]
    assert(duration > 0, "frame duration must be positive")
    track.period = track.period + duration
    track.frames[#track.frames + 1] = def.frames[i]
    track.ends[#track.ends + 1] = track.period
  end

  local direction = def.direction
  local reverse = direction == "reverse" or direction == "pingpong_reverse"
  track.reverse = reverse
  local first, last, stride = 1, count, 1
  if reverse then first, last, stride = count, 1, -1 end
  for i = first, last, stride do append(i) end
  -- The return leg omits both endpoints so neither gets an extra hold.
  if direction == "pingpong" or direction == "pingpong_reverse" then
    for i = last - stride, first + stride, -stride do append(i) end
  end

  if frameMs then
    track.elapsed = elapsed % #track.frames
    track.step = math.floor(track.elapsed) + 1
  else
    track.elapsed = elapsed % track.period
    locate(track)
  end
  return track
end

-- Call when tags or frame durations change. A stable key keeps a slot's
-- progress even if it was renamed or moved elsewhere in the grid.
function Timeline:sync(defs)
  local previous, tracks = {}, {}
  for _, track in ipairs(self.tracks) do
    previous[track.key] = track
  end
  for index, def in ipairs(defs) do
    tracks[index] = compile(def, previous[def.key], self.frameMs)
  end
  self.tracks = tracks
end

function Timeline:frame(index)
  local track = self.tracks[index]
  return track and track.frames[track.step]
end

-- The scrubber runs in the original tag order even when playback is
-- reversed. An expanded playlist has one position per occurrence, so two
-- adjacent steps may legitimately display the same sprite frame.
function Timeline:position(index)
  local track = self.tracks[index]
  if not track then return nil end
  local n, i = track.count, track.step
  if i > n then i = 2 * n - i end
  return track.reverse and n + 1 - i or i
end

function Timeline:seek(index, position)
  local track = self.tracks[index]
  if not track or type(position) ~= "number" or position ~= position then return false end
  local n = track.count
  local i = math.max(1, math.min(n, math.floor(position + 0.5)))
  if track.reverse then i = n + 1 - i end
  -- Preserve the active ping-pong leg when the target exists on both.
  if track.step > n and i > 1 and i < n then i = 2 * n - i end
  track.step = i
  track.elapsed = self.frameMs and (i - 1) or (track.ends[i - 1] or 0)
  return true
end

function Timeline:stepFrame(index, delta)
  local track = self.tracks[index]
  if not track or type(delta) ~= "number" or delta % 1 ~= 0 then return false end
  return self:seek(index, (self:position(index) - 1 + delta) % track.count + 1)
end

-- Convert the position within the current step, including the return leg
-- of a ping-pong tag. A fixed-to-fixed change needs no conversion at all.
function Timeline:setFrameMs(ms)
  assert(ms == nil or (type(ms) == "number" and ms > 0 and ms < math.huge),
         "fixed frame duration must be finite and positive")
  if (self.frameMs == nil) ~= (ms == nil) then
    for _, track in ipairs(self.tracks) do
      local i = track.step
      local start = track.ends[i - 1] or 0
      local duration = track.ends[i] - start
      if ms then
        track.elapsed = (i - 1) + (track.elapsed - start) / duration
      else
        track.elapsed = start + (track.elapsed - (i - 1)) * duration
      end
    end
  end
  self.frameMs = ms
end

function Timeline:restart()
  local changed = false
  for _, track in ipairs(self.tracks) do
    if track.frames[track.step] ~= track.frames[1] then changed = true end
    track.step, track.elapsed = 1, 0
  end
  return changed
end

local function advanceFixed(tracks, deltaFrames)
  local changed = false
  for _, track in ipairs(tracks) do
    if not track.paused then
      local elapsed = track.elapsed + deltaFrames*(track.rate or 1)
      -- 1000 / (1000 / 30) can be just below 30. Allow for both accumulated
      -- tick rounding and the larger spacing of floats after a long pause.
      local nearest = math.floor(elapsed + 0.5)
      if math.abs(elapsed - nearest) < 1e-10 + elapsed * 4e-16 then elapsed = nearest end
      if elapsed >= #track.frames then elapsed = elapsed % #track.frames end
      local step = math.floor(elapsed) + 1
      if track.frames[step] ~= track.frames[track.step] then changed = true end
      track.step, track.elapsed = step, elapsed
    end
  end
  return changed
end

-- No allocations on the timer path. Return true only when there is a
-- different source frame to show, not merely because time has passed.
function Timeline:advance(dtMs)
  if dtMs <= 0 then return false end
  if self.frameMs then return advanceFixed(self.tracks, dtMs / self.frameMs) end
  local changed = false
  for _, track in ipairs(self.tracks) do
    if not track.paused then
      local elapsed = track.elapsed + dtMs*(track.rate or 1)
      if elapsed < track.ends[track.step] then
        track.elapsed = elapsed
      else
        local old = track.frames[track.step]
        track.elapsed = elapsed % track.period
        locate(track)
        if old ~= track.frames[track.step] then changed = true end
      end
    end
  end
  return changed
end

return Timeline
