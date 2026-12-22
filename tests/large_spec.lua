-- Isolated large canvases with 12 distinct visible tags and sparse cels.
-- A viewport smaller than the source must not thrash the full-image cache.
local Timeline=dofile("extension/timeline.lua")
local Monitor=dofile("extension/monitor.lua")
local pc=app.pixelColor.rgba
for _,size in ipairs({512,1024}) do
  local s=Sprite(size,size,ColorMode.RGB)
  local l=s.layers[1]
  local n=12
  app.transaction(function()
    for i=1,n do
      if i>1 then s:newEmptyFrame() end
      local im=Image(96,96,ColorMode.RGB)
      im:clear(pc(240,40+i*10,10,255))
      if i==1 then l:cel(i).image=im else s:newCel(l,i,im) end
      s:newTag(i,i).name="动作"..i
    end
  end)
  local m=Monitor.new(Timeline)
  m:bind(s)
  local function pass()
    local start=os.clock()
    for i=1,n do
      local im=m:display(i,64,64)
      assert(im:getPixel(1,1)==pc(240,40+i*10,10,255),"stale thumbnail "..i)
    end
    return 1000*(os.clock()-start)
  end
  local warm=pass()
  local before=m.renders
  local time=0
  for i=1,60 do time=time+pass() end
  assert(m.renders==before,"unchanged thumbnail re-rendered")
  assert(m.count<=m.limit and m.archiveBytes<=4*1024*1024)
  if size==1024 then assert(m.archiveCount>0 and m.archive[1] and not m.archive[1].image) end
  print(("%d px | masters %d / %d | extra thumbnails %d (%d bytes) | cold %.2f ms | 60 warm passes %.2f ms | re-renders %d"):format(size,m.count,m.limit,m.archiveCount,m.archiveBytes,warm,time,m.renders-before))
  app.transaction(function()
    local im=Image(96,96,ColorMode.RGB)
    im:clear(pc(40,30,249,255))
    l:cel(1).image=im
  end)
  m:refresh(1)
  local changed=m:display(1,64,64)
  assert(changed:getPixel(1,1)==pc(40,30,249,255),"stale edited thumbnail")
  for i=2,n do m:display(i,64,64) end
  assert(m.renders-before==1,"unnecessary renders on single edit")
  app.transaction(function() l.isVisible=false end)
  m:refresh(2)
  for i=1,n do assert(m:display(i,64,64):isEmpty(),"stale layer state") end
  assert(m:display(1,48,48).width==48)
  m:detach()
  assert(m.count==0 and m.archiveCount==0 and m.archiveBytes==0)
  s:close()
end
print("large_spec PASS")
