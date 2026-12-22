local function quantile(arr,q)
  if #arr==0 then return -1 end
  table.sort(arr)
  return arr[math.ceil(#arr*q)]
end
local function stats(arr)
  return ("%.3f,%.3f,%.3f,%.3f"):format(quantile(arr,0.5),quantile(arr,0.95),quantile(arr,0.99),quantile(arr,1))
end

local function run(plugin,cycling,legacy,chinese)
  local current=preview
  local preview=current
  local target=cycling and 2 or 1
  local s,defs,timer,baseline,pending,sw,curTime
  local round,step=0,0
  local renders,hits,probes
  local gap,pen,paint,lag,onscreen,frameErrors,checks,missed
  local rows={}
  local brush=Brush(2)
  local count=120
  local colors={Color{r=254,g=48,b=76},Color{r=28,g=249,b=203}}
  local function finish(status)
    timer:stop()
    preview:close()
    preview.onTick,preview.onPainted=nil,nil
    if s then s:close() end
    plugin.preferences.report=status.."|"..table.concat(rows,"|")
    if #app.sprites==0 then app.command.Exit() end
  end
  local function setup()
    round=round+1
    if round>8 then finish("PASS") return end
    sw=round%4==2 or round%4==3
    if round==1 or round==5 then
      if s then s:close() end
      if round==1 then s,defs=fixture(64,6,6)
      else s,defs=fixture(256,12,8) end
      if chinese then
        local names={"绘画","待机","行走","攻击","跳跃","转身","奔跑","漂浮","滑行","下落","推动","休息"}
        app.transaction(function() for i,t in ipairs(s.tags) do t.name=names[i] end end)
      end
      app.frame=s.frames[target]
    end
    step=-24
    gap,pen,paint,lag,onscreen,frameErrors,checks,missed={},{},{},{},0,0,0,0
    baseline,pending,curTime=nil,nil,nil
    if legacy then
      -- Reuse one editor, document, brush and event loop. Counterbalance
      -- which version is first between the two target frame scenarios.
      local useNew=sw~=cycling
      preview=useNew and current or legacy
      sw=true
    end
    renders,hits,probes=preview.model.renders,preview.model.hits,preview.model.probes
    if sw then
      preview.onTick=function(w,now)
        if not baseline then return end
        for i,a in ipairs(defs) do
          local expected=a.first+(math.floor((now-baseline)*1000/a.duration)%a.count)
          if w.model.timeline:frame(i)~=expected then frameErrors=frameErrors+1 end
          checks=checks+1
        end
      end
      preview.onPainted=function(w,begin,done)
        if step>0 and step<=count+4 then paint[#paint+1]=(done-begin)*1000 end
        if pending and w.model.timeline:frame(target)==target then
          local item=w.model.cache[target]
          if item and item.image:getPixel(4,pending.y)==pending.pixel then
            lag[#lag+1]=(done-pending.time)*1000
            pending=nil
          end
        end
      end
      preview:open()
      baseline=preview.last
    end
  end
  local function tick()
    if round==0 then setup() return end
    local now=os.clock()
    step=step+1
    if step>0 and step<=count then
      gap[#gap+1]=(now-curTime)*1000
      if now-curTime>0.033333 then onscreen=onscreen+1 end
    end
    curTime=now
    if step<=count then
      if pending then missed=missed+1 end
      local y=4+((step+24)%12)*3
      local color=colors[(math.floor((step+24)/12)%2)+1]
      local points={Point(4,y),Point(12,y+1),Point(21,y-2),Point(34,y+2),Point(s.width-5,y)}
      local start=os.clock()
      app.useTool{tool="pencil",brush=brush,color=color,points=points}
      local stop=os.clock()
      if step>0 then
        pen[#pen+1]=(stop-start)*1000
        if sw then
          pending=nil
          if preview.model.timeline:frame(target)==target then
            pending={time=stop,y=y,pixel=color.rgbaPixel}
          end
        end
      end
      app.refresh()
    elseif step==count+5 then
      if pending then missed=missed+1 end
      local variant=legacy and (preview==current and "1.0.0" or "0.1.0") or (sw and "on" or "off")
      rows[#rows+1]=table.concat({round,s.width,#defs,#s.layers,variant,#pen,
          stats(pen),stats(gap),onscreen,#paint,stats(paint),#lag,stats(lag),missed,checks,frameErrors,
          preview.model.renders-renders,preview.model.hits-hits,preview.model.probes-probes},",")
      if sw then preview:close() end
      if frameErrors>0 then finish("FAIL: incorrect frame") return end
      if sw and #lag==0 then finish("FAIL: pixel never matched") return end
      setup()
    end
  end
  timer=Timer{interval=0.016,ontick=function()
    local ok,err=pcall(tick)
    if not ok then finish("ERROR "..tostring(err)) end
  end}
  timer:start()
end

-- Interactive smoke test. A pinned single-frame tag exposes active pen changes.
local function dragTest(plugin)
  local s,defs=fixture(64,6,6)
  app.tool="pencil"
  app.fgColor=Color{r=245,g=86,b=113}
  app.editor.zoom=6
  preview.bounds=Rectangle(10,60,406,312)
  preview:open()
  local timer,commit,ready,last
  local reports,strokes,changed,errors,busy={},0,0,0,{}
  local base=preview.last
  local function done()
    timer:stop()
    preview:close()
    preview.onTick,preview.onPainted=nil,nil
    plugin.preferences.drag=table.concat({strokes,changed,errors,stats(busy),table.concat(reports,";")},"|")
    s:close()
    if #app.sprites==0 then app.command.Exit() end
  end
  s.events:on("change",function()
    commit=os.clock()
    strokes=strokes+1
  end)
  preview.onTick=function(w,t)
    if last then busy[#busy+1]=(t-last)*1000 end
    last=t
    for i,a in ipairs(defs) do
      if w.model.timeline:frame(i)~=a.first+math.floor((t-base)*1000/a.duration)%a.count then errors=errors+1 end
    end
  end
  local previous
  preview.onPainted=function(w,start,stop)
    local cached=w.model.cache[1]
    if not cached then return end
    local im=cached.image
    if previous and not im:isEqual(previous) then
      if not commit and cached.transient then
        changed=changed+1
        reports[#reports+1]=("sample %.2f"):format(stop-base)
      end
    end
    previous=im:clone()
    if commit then
      local native=Image(64,64)
      native:drawSprite(s,1)
      if im:isEqual(native) then
        local pixels=0
        for it in im:pixels() do if it()==app.fgColor.rgbaPixel then pixels=pixels+1 end end
        reports[#reports+1]=("commit%d %.2f %.2fms %dpx"):format(strokes,commit-base,(stop-commit)*1000,pixels)
        commit=nil
        if strokes>=3 then ready=os.clock() end
      end
    end
  end
  timer=Timer{interval=0.1,ontick=function()
    if (ready and os.clock()-ready>1.5) or os.clock()-base>150 then done() end
  end}
  timer:start()
end

-- Draw many contiguous segments into a real moving tag. Compare every
-- presented frame to a fresh native composite, including offscreen edits.
local function motionTest(plugin)
  local s,defs=fixture(64,6,6)
  local layer=app.layer
  app.frame=s.frames[2]
  local timer,t0,last,other
  local step,presented,checks,returns,painted,wrong=0,0,0,0,0,0
  local offscreenEdits,displayedEdits,pixels,cycles=0,0,0,0
  local ink=Color{r=254,g=48,b=76}
  local function finish(result)
    timer:stop()
    preview:close()
    preview.onPainted,preview.onTick=nil,nil
    if other then other:close() end
    s:close()
    plugin.preferences.motion=table.concat({result,presented,checks,returns,painted,wrong,
      offscreenEdits,displayedEdits,pixels,cycles},"|")
    if #app.sprites==0 then app.command.Exit() end
  end
  local function start()
    preview:open()
    t0=preview.last
    preview.onTick=function(w,t)
      for i,a in ipairs(defs) do
        local expected=a.first+math.floor((t-t0)*1000/a.duration)%a.count
        if w.model.timeline:frame(i)~=expected then wrong=wrong+1 end
        checks=checks+1
      end
      if app.frame.frameNumber~=2 or app.layer.id~=layer.id then wrong=wrong+1 end
    end
    preview.onPainted=function(w)
      local m=w.model
      for i=1,#defs do
        local n=m.timeline:frame(i)
        local native=Image(64,64)
        native:drawSprite(s,n)
        if not m.cache[n] or not native:isEqual(m.cache[n].image) then wrong=wrong+1 end
        presented=presented+1
      end
      local n=m.timeline:frame(2)
      if n==2 then
        if last and last~=2 then returns=returns+1 end
        if step>1 then painted=painted+1 end
      end
      last=n
    end
  end
  local function tick()
    step=step+1
    if step==1 then start() return end
    if step<=201 then
      local function point(i)
        local x=i%50
        if math.floor(i/50)%2==1 then x=50-x end
        return Point(6+x,5+math.floor(i/4))
      end
      if preview.model.timeline:frame(2)==2 then displayedEdits=displayedEdits+1
      else offscreenEdits=offscreenEdits+1 end
      app.useTool{tool="pencil",brush=Brush(1),color=ink,points={point(step-2),point(step-1)}}
      app.refresh()
    elseif step==282 then
      local native=Image(64,64)
      native:drawSprite(s,2)
      for it in native:pixels() do if it()==ink.rgbaPixel then pixels=pixels+1 end end
      assert(wrong==0 and pixels>=190 and painted>0 and returns>=3 and displayedEdits>0 and offscreenEdits>0,
             "moving animation regression")
      assert(native:isEqual(preview.model.cache[2].image),"final stroke missing")
      preview.onPainted,preview.onTick=nil,nil
      other=Sprite(12,12)
    elseif step==290 then
      assert(preview.model.spriteId==other.id and #preview.model.defs==1,"follow other document")
      other:close()
      other=nil
    elseif step==298 then
      assert(preview.model.spriteId==s.id and #preview.model.defs==6,"return to document")
      app.command.AnimationMonitorToggle()
    elseif step==302 then
      assert(not preview.dlg and not preview.timer and not next(preview.model.cache),"toggle cleanup")
      app.command.AnimationMonitorToggle()
    elseif step==310 then
      assert(preview.dlg and preview.timer.isRunning,"toggle reopen")
    elseif step>310 and step%5==0 then
      if other then
        assert(preview.model.spriteId==other.id,"new document not attached")
        other:close()
        other=nil
        cycles=cycles+1
      else
        assert(preview.model.spriteId==s.id and #preview.model.defs==6,"source not restored")
        if cycles==20 then finish("PASS") return end
        other=Sprite(16,16)
      end
    end
  end
  timer=Timer{interval=0.020,ontick=function()
    local ok,err=pcall(tick)
    if not ok then finish("FAIL "..tostring(err)) end
  end}
  timer:start()
end

local originalInit=init
function init(plugin)
  originalInit(plugin)
  if not app.isUIAvailable or not app.fs.userConfigPath:find(".test-profile",1,true) then return end
  plugin:newCommand{id="MonitorTest",title="Test playback",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then run(plugin) end end}
  plugin:newCommand{id="MonitorDragTest",title="Test input",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then dragTest(plugin) end end}
  plugin:newCommand{id="MonitorMotionTest",title="Test moving tag",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then motionTest(plugin) end end}
  plugin:newCommand{id="MonitorCyclingTest",title="Benchmark moving tag",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then run(plugin,true) end end}
  plugin:newCommand{id="MonitorChineseTest",title="Chinese tags",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then run(plugin,true,nil,true) end end}
  if legacyWindow then
    plugin:newCommand{id="MonitorPairedTest",title="Compare versions",group="view_animation_helpers",
      onclick=function() if #app.sprites==0 then run(plugin,false,legacyWindow()) end end}
    plugin:newCommand{id="MonitorPairedCycle",title="Compare versions on moving tag",group="view_animation_helpers",
      onclick=function() if #app.sprites==0 then run(plugin,true,legacyWindow()) end end}
  end
end
