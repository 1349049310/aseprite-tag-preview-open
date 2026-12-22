-- Aseprite.exe --noinapp -b --script tests/edits_spec.lua
-- Keep one monitor attached throughout. Only the in-memory source is edited.
local dir=app.fs.isFile("extension/monitor.lua") and "extension/" or "../extension/"
local Monitor=dofile(dir.."monitor.lua")
local Library=dofile(dir.."library.lua")
local Timeline=dofile(dir.."timeline.lua")
local checks,now=0,0
local function eq(actual,want,what)
  assert(actual==want,("%s: expected %s, got %s"):format(what,tostring(want),tostring(actual)))
  checks=checks+1
end
local s=Sprite(20,12,ColorMode.RGB)
local layer=s.layers[1]
local function patch(n)
  local im=Image(5,5,ColorMode.RGB)
  im:clear(app.pixelColor.rgba(20+n*18,183,212-n*13,255))
  return im
end
app.transaction(function()
  for n=1,8 do
    if n>1 then s:newEmptyFrame() end
    if n==1 then layer:cel(1).image=patch(1)
    else s:newCel(layer,n,patch(n),Point(n,1)) end
    s.frames[n].duration=(80+10*n)/1000
  end
  s:newTag(1,3).name="Idle"
  s:newTag(4,7).name="Walk"
end)
local m,book=Monitor.new(Timeline),Library.new()
book.rates={}
m:bind(s,book)
local idle,walk=book.tags[1].id,book.tags[2].id
local group=assert(book:save(nil,"Pair",{{id=walk},{id=idle}}))
book.rates[walk]=1.5
book.tags[1].visible=false
m:compile()
local function byKey(k)
  for i,d in ipairs(m.defs) do
    if d.key==k then return d,m.timeline.tracks[i] end
  end
end
local function sequence(k)
  local d,t=byKey(k)
  return t and table.concat(t.frames,",")
end
local directions={
  [AniDir.FORWARD]="forward", [AniDir.REVERSE]="reverse",
  [AniDir.PING_PONG]="pingpong", [AniDir.PING_PONG_REVERSE]="pingpong_reverse"
}
local function verify(label)
  eq(m.width,s.width,label.." width")
  eq(m.height,s.height,label.." height")
  eq(m.frameCount,#s.frames,label.." count")
  eq(#book.tags,math.max(1,#s.tags),label.." tag count")
  eq(#m.timeline.tracks,#m.defs,label.." track count")
  for i,t in ipairs(s.tags) do
    local def=book.tags[i].def
    local first,last=t.fromFrame.frameNumber,t.toFrame.frameNumber
    eq(def.name,t.name,label.." tag name")
    eq(def.direction,directions[t.aniDir],label.." direction")
    eq(#def.frames,last-first+1,label.." range")
    for n=first,last do
      eq(def.frames[n-first+1],n,label.." tag frame")
      eq(def.durations[n-first+1],math.floor(s.frames[n].duration*1000+.5),label.." ms")
    end
  end
  for i,d in ipairs(m.defs) do
    eq(m.timeline.tracks[i].key,d.key,label.." track id")
    local n=m.timeline:frame(i)
    eq(n>=1 and n<=#s.frames,true,label.." current frame range")
    for _,frame in ipairs(d.frames) do
      eq(frame>=1 and frame<=#s.frames,true,label.." frame range")
    end
  end
  -- Warm every frame, including those currently hidden. After a frame shift
  -- this catches stale cached pixels that still have the same frame number.
  for n=1,#s.frames do
    local native=Image(s.width,s.height,ColorMode.RGB)
    native:drawSprite(s,n)
    m:needsRender(n)
    eq(m:get(n):isEqual(native),true,label.." composite "..n)
    eq(m:needsRender(n),false,label.." clean "..n)
    native:resize(4,3)
    eq(m:display(n,4,3):isEqual(native),true,label.." thumbnail "..n)
  end
end
local function refresh(label,instant)
  local frame,activeLayer=app.frame.frameNumber,app.layer.id
  -- The metadata scan can coalesce changes for 200ms, but frame insertion
  -- and deletion must not leave stale indexes even on the next tick.
  now=now+.016
  m:refresh(now)
  m.timeline:advance(16)
  if not instant then
    now=now+.210
    m:refresh(now)
    m.timeline:advance(210)
  end
  verify(label)
  eq(app.frame.frameNumber,frame,label.." editor frame")
  eq(app.layer.id,activeLayer,label.." editor layer")
end
local function edit(label,fn,instant)
  app.transaction(fn)
  refresh(label,instant)
end
local function undo(label,instant)
  app.command.Undo()
  refresh(label.." undo",instant)
end
local function redo(label,instant)
  app.command.Redo()
  refresh(label.." redo",instant)
end

verify("initial")
eq(sequence(group.id),"4,5,6,7,1,2,3","initial playlist")
edit("rename",function() s.tags[2].name="转向" end)
eq(byKey(walk).name,"转向","rename retained id")
eq(book.byId[idle].visible,false,"unrelated action remains hidden")
edit("new tag",function() s:newTag(8,8).name="End" end)
eq(#m.defs,3,"new tag visible")
local last=book.tags[3].id
eq(sequence(last),"8","single-frame tag")
edit("change playback",function()
  s.tags[2].aniDir=AniDir.REVERSE
  s.frames[7].duration=.037
end)
eq(sequence(walk),"7,6,5,4","reverse")
eq(sequence(group.id),"7,6,5,4,1,2,3","group reverse")
eq(byKey(group.id).durations[1],37,"group changed duration")
undo("playback")
eq(sequence(walk),"4,5,6,7","undo reverse")
redo("playback")
eq(sequence(walk),"7,6,5,4","redo reverse")
edit("ping pong",function() s.tags[2].aniDir=AniDir.PING_PONG end)
eq(sequence(group.id),"4,5,6,7,6,5,1,2,3","group ping pong")
edit("reverse ping pong",function() s.tags[2].aniDir=AniDir.PING_PONG_REVERSE end)
eq(sequence(group.id),"7,6,5,4,5,6,1,2,3","group reverse ping pong")
edit("retime tag range",function()
  s.tags[2].fromFrame=s.frames[5]
  s.tags[2].toFrame=s.frames[6]
end)
eq(sequence(group.id),"6,5,1,2,3","playlist reflects trimmed range")
undo("retime tag range")

edit("insert",function() s:newEmptyFrame(5) end,true)
eq(#s.frames,9,"insert count")
eq(#byKey(walk).frames,5,"walk extended")
eq(sequence(last),"9","subsequent tag shifted")
undo("insert",true)
eq(sequence(last),"8","undo insert")
redo("insert",true)
eq(sequence(last),"9","redo insert")
edit("delete frame",function() s:deleteFrame(6) end,true)
eq(#byKey(walk).frames,4,"walk shrank")
eq(sequence(last),"8","following tag shifted back")
local _,track=byKey(walk)
eq(track.rate,1.5,"rate survived frame edits")
undo("delete frame",true)
redo("delete frame",true)
edit("delete source tag",function() s:deleteTag(s.tags[2]) end)
eq(byKey(walk),nil,"tag disappears")
eq(sequence(group.id),"1,2,3","missing item skipped")
undo("delete source tag")
eq(sequence(group.id),"7,6,5,4,5,6,1,2,3","reconnect after undo")
redo("delete source tag")
eq(sequence(group.id),"1,2,3","redo removal")
undo("delete source tag again")

-- Canvas crop/extension changes image bounds without resizing its pixels.
edit("extend canvas",function() s:crop(Rectangle(-2,-3,40,30)) end,true)
eq(m.width,40,"expanded width")
eq(m.height,30,"expanded height")
undo("extend canvas",true)
redo("extend canvas",true)
edit("crop inward",function() s:crop(Rectangle(1,1,14,8)) end,true)
eq(m.height,8,"cropped height")
undo("crop inward",true)
edit("remove all tags",function()
  while #s.tags>0 do s:deleteTag(s.tags[1]) end
end)
eq(#m.defs,1,"empty tag fallback")
eq(m.defs[1].name,"Timeline","fallback name")
eq(#m.defs[1].frames,#s.frames,"fallback range")
eq(sequence(group.id),nil,"empty group suppressed")
undo("remove all tags")
eq(sequence(group.id),"7,6,5,4,5,6,1,2,3","restore all group members")
eq(book.byId[idle].visible,false,"restore hidden state")

-- Adjacent edits inside the coalescing interval must not leave the last
-- name or duration waiting for a separate future edit.
for i=1,6 do
  app.transaction(function()
    s.tags[2].name="Walk "..i
    s.frames[4].duration=(40+i)/1000
  end)
  now=now+.016
  m:refresh(now)
end
refresh("burst edits")
eq(byKey(walk).name,"Walk 6","last rename")
eq(byKey(walk).durations[1],46,"last duration")
edit("delete single-frame tag's frame",function() s:deleteFrame(8) end,true)
eq(#s.frames,7,"last frame gone")
undo("delete single-frame tag's frame",true)
eq(#s.frames,8,"last frame restored")
m:detach()
s:close()
print(("edits_spec PASS (%d checks)"):format(checks))
