-- Native window checks are only registered in the disposable test build.
local function controlsTest(plugin)
  local s=fixture(64,6,6)
  local w=preview
  local step,checks,timer=0,0
  local originalReflection
  local before,bounds,stamp,pixel,hiddenTime,firstTime,view,elapsed
  local function check(cond,msg)
    if not cond then error(msg) end
    checks=checks+1
  end
  local function size()
    local r=w.dlg.bounds
    check(r.width==bounds.width and r.height==bounds.height,"dialog resized unexpectedly")
    check(r.x==bounds.x and r.y==bounds.y,"dialog moved unexpectedly")
  end
  local function finish(ok)
    timer:stop()
    w:close()
    s:close()
    plugin.preferences.controls=table.concat({ok,checks,step,view or "n/a"},"|")
    if #app.sprites==0 then app.command.Exit() end
  end
  local function tick()
    step=step+1
    local m=w.model
    if step==1 then w:open()
    elseif step==4 then
      check(w.grid and w.grid.last==6,"initial grid")
      bounds=w.dlg.bounds
      view=("%d,%d %dx%d grid%d,%d"):format(bounds.x,bounds.y,bounds.width,bounds.height,w.grid.w,w.grid.h)
      w:pause()
      stamp=m.timeline.tracks[2].elapsed
      before=m.timeline:frame(2)
      w.opt.reflect=true
      w:invalidate()
      originalReflection=assert(w.reflections[1])
      pixel=app.pixelColor.rgba(15,249,11,255)
      app.useTool{tool="pencil",brush=Brush(1),color=Color(pixel),points={Point(2,2)}}
    elseif step==8 then
      size()
      check(m.timeline.tracks[2].elapsed==stamp and m.timeline:frame(2)==before,"pause drift")
      check(m.cache[1].image:getPixel(2,2)==pixel,"paused hot update")
      check(w.reflections[1]~=originalReflection and w.reflections[1].stamp==m.cache[1].renderId,"reflection hot update")
      w.opt.reflect=false
      w.reflections=nil
      w:invalidate()
      w:setSpeed("FPS",1000/24,0.5)
      check(m.timeline:frame(2)==before,"FPS jump")
      elapsed=m.timeline.tracks[2].elapsed
      w:setSpeed("ms/frame",1000/24,0.5)
      check(m.timeline.tracks[2].elapsed==elapsed,"ms jump")
      w:layout(1,2)
      check(w.grid.pages==3 and w.grid.last==2,"pagination")
      w:mouseDown{button=MouseButton.LEFT,x=w.grid.w-8,y=w.grid.navTop+4}
      check(w.grid.first==3 and w.grid.last==4,"next page")
      w:wheel{deltaY=-1,shiftKey=true}
      check(w.grid.first==1,"previous page")
      w:zoomTo(6)
      check(w.grid.clip,"zoom clip")
      local dx=w.grid.dx
      w:mouseDown{button=MouseButton.MIDDLE,x=30,y=60}
      w:mouseMove{x=60,y=65}
      check(w.grid.dx==dx+30,"pan")
      w:focus(2)
      check(w.grid.first==2 and w.grid.last==2 and not w.grid.clip,"solo")
      size()
      w:focus(2)
      check(w.grid.last==2 and w.grid.first==1 and w.grid.dx==dx+30,"restore grid")
      w.opt.labels=false
      w.opt.background="棋盘格"
      w:invalidate()
      check(w.grid.pattern and w.grid.caption==0,"checker and labels")
      w.controls.show(w)
      check(w.settings and w.settings.data.unit=="ms/frame","settings did not reflect unit")
      check(math.abs(tonumber(w.settings.data.value)-1000/24)<1e-5,"unit conversion")
      check(w.settings.data.reflect==false and w.settings.data.near==48,"reflection controls")
      check(w.settings.data.rate==50 and not w.settings.data.zoom,"percentage")
      check(w.opt.bar==nil and w.settings.data.bar==nil,"removed control bar")
      w:invalidate()
    elseif step==10 then
      size()
      w:close()
      check(not w.settings and not w.dlg and not w.timer and not next(m.cache),"release")
    elseif step==12 then
      w:open()
    elseif step==15 then
      size()
      check(w.opt.paused and w.opt.zoom==6 and w.opt.rate==.5 and w.opt.unit=="ms/frame","play state")
      check(not w.opt.labels and w.grid.pattern and w.grid.cols==2,"view state")
      check(m.timeline.tracks[2].elapsed==elapsed and m.timeline:frame(2)==before,"paused frame lost")
      w:mouseDown{button=MouseButton.RIGHT,x=10,y=10}
      check(w.list and not w.settings,"right click actions")
      w.list.d:close()
      w.opt.background="自选颜色"
      w:invalidate()
      check(w.grid.fill.rgbaPixel==w.opt.color.rgbaPixel,"custom background")
      w:restart()
      check(m.timeline.tracks[2].elapsed==0 and m.timeline:frame(2)==2,"restart")
      w:flip(1)
      hiddenTime=m.timeline.tracks[2].elapsed
      w:pause()
      firstTime=w.last
    elseif step==20 then
      check(m.timeline.tracks[2].elapsed~=hiddenTime,"offscreen clock stopped")
      check(math.abs(m.timeline.tracks[2].elapsed-((w.last-firstTime)*12)%6)<0.0001,"speed multiplier")
      w:defaults()
      check(w.grid.last==6 and w.grid.caption>0 and not w.grid.pattern,"reset grid")
      check(not m.timeline.frameMs and not w.opt.paused and w.opt.rate==1,"reset playback")
      size()
      w.dlg.bounds=Rectangle(bounds.x,bounds.y,bounds.width+40,bounds.height+60)
    elseif step==23 then
      check(w.grid.w>0 and w.grid.last==6,"resize")
      w:restart()
      local c=w.grid.cells[2]
      local click={button=MouseButton.LEFT,x=c.x+10,y=c.y+10}
      w:mouseDown(click)
      local t=m.timeline
      check(w.selected==t.tracks[2].key and t.tracks[2].paused and not t.tracks[1].paused,"select and pause one")
      check(t:position(2)==1 and not w.opt.paused and w:anyPaused(),"local pause")
      local stopped=0
      local function key(code)
        w:key{code=code,stopPropagation=function() stopped=stopped+1 end}
      end
      key("ArrowLeft")
      check(t:position(2)==6,"left wrap")
      key("ArrowRight")
      key("Space")
      check(t:position(2)==1 and stopped==2 and app.frame.frameNumber==1,"right wrap and focus")
      w:mouseDown{button=MouseButton.LEFT,x=c.x-1,y=c.y+10}
      check(w.selected==nil and t.tracks[2].paused,"gutter clears focus but keeps pause")
      key("ArrowRight")
      check(stopped==2 and t:position(2)==1,"arrow ignored without selection")
      w:selectTrack(2,false)
      w:mouseDown{button=MouseButton.LEFT,x=1,y=25}
      check(not w.selected and t.tracks[2].paused,"blank margin")
      w:selectTrack(2,false)
      w:mouseDown(click)
      check(not w:anyPaused(),"second click resumes")
      w:mouseDown{button=MouseButton.LEFT,x=c.sx,y=c.sy}
      check(w.drag and w.drag.seek==2 and t.tracks[2].paused,"select pointer")
      w:mouseMove{x=c.sx+c.len*.6,y=c.sy}
      check(t:position(2)==4,"drag center")
      w:mouseUp{x=c.sx+c.len+50,y=c.sy}
      check(t:position(2)==6 and not w.drag,"drag clamps at right")
      local function button(offset)
        local e={button=MouseButton.LEFT,x=w.width-offset,y=5}
        w:mouseDown(e)
        w:mouseUp(e)
      end
      button(25)
      check(not w:anyPaused(),"global play from local pause")
      button(25)
      check(w.opt.paused,"toolbar stop")
      w:mouseDown(click)
      check(not t.tracks[2].paused and t.tracks[1].paused and not w.opt.paused,"resume one after pause all")
      button(25)
      check(not w:anyPaused(),"resume remaining")
      w:mouseDown(click)
      stamp=t.tracks[2].elapsed
      w:zoomTo(3)
      button(35)
      check(not w.opt.zoom,"fit title button")
      check(not w.selected and t.tracks[2].paused,"toolbar clears selection")
      button(15)
      check(w.settings~=nil,"settings title button")
      button(5)
      check(not w.dlg and not w.settings,"close title button")
      w:open()
    elseif step==26 then
      local t=m.timeline.tracks[2]
      check(t.paused and t.elapsed==stamp and not m.timeline.tracks[3].paused,"restore local pause")
      w.controls.show(w)
      w:setCell("cellW",5)
      w:setCell("cellH",100)
      check(w.opt.cellW==64 and w.opt.cellH==100,"clamp to sprite")
      check(w.grid.vw==64 and w.grid.vh==100,"manual size")
      app.transaction(function() s:resize(90,112) end)
    elseif step==31 then
      check(m.width==90 and m.height==112 and w.opt.cellW==90 and w.opt.cellH==112,"expand cells after canvas resize")
      check(w.grid.logicalW==90 and w.grid.logicalH==112 and not w.grid.clip,"minimum logical size")
      check(w.settings.data.cellW=="90" and w.settings.data.cellH=="112","settings update")
      w:defaults()
      check(w.opt.cellW==0 and w.opt.cellH==0,"auto-size")
      w.settings:close()
      w.opt.canvasColor=Color{r=246,g=228,b=175,a=255}
      w.opt.background="透明"
      w:invalidate()
      check(not w.grid.fill and not w.grid.pattern,"transparent skips tile fill")
      w.controls.show(w)
      check(w.settings.data.canvasColor.rgbaPixel==w.opt.canvasColor.rgbaPixel,"window color input")
      check(w.settings.data.background=="透明","transparent input")
      w:close()
      check(not w.selectionListeners,"release selection events")
      w:open()
    elseif step==34 then
      check(w.opt.canvasColor.green==228 and not w.grid.fill and not w.grid.pattern,"restore transparent background")
      w.opt.background="深灰"
      w:invalidate()
      check(w.grid.fill and w.grid.fill.red==45 and w.opt.canvasColor.red==246,"separate colors")
      w:selectTrack(2,false)
      app.frame=s.frames[3]
    elseif step==37 then
      check(not w.selected and m.timeline.tracks[2].paused,"timeline change clears selection only")
      w:selectTrack(2,false)
      app.useTool{tool="pencil",brush=Brush(1),color=Color(pixel),points={Point(10,12)}}
    elseif step==41 then
      check(not w.selected and m.timeline.tracks[2].paused,"drawing clears selection only")
      w.opt.reflect=true
      w:invalidate()
      check(w.reflections and w.reflections.size>0 and w.grid.refHeight>0,"mirror")
      w:mouseMove{x=w.width-45,y=4}
      check(w.helpAt,"hover")
      w.helpAt=0
    elseif step==44 then
      check(w.helpVisible,"help")
      w:mouseMove{x=20,y=40}
      check(not w.helpVisible,"dismiss")
      w:defaults()
      check(not w.opt.reflect and not w.reflections,"reset mirror")
      check(w.opt.canvasColor.red==29 and w.grid.fill.red==45,"restore original backgrounds")
      finish("PASS")
    end
  end
  timer=Timer{interval=.075,ontick=function()
    local ok,err=pcall(tick)
    if not ok then finish("ERROR "..tostring(err)) end
  end}
  timer:start()
end

local previousInit=init
function init(plugin)
  previousInit(plugin)
  if not app.isUIAvailable or not app.fs.userConfigPath:find(".test-profile",1,true) then return end
  plugin:newCommand{id="MonitorControlsTest",title="Test controls",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then controlsTest(plugin) end end}
end

local function testActions(plugin)
  local s=fixture(64,6,6)
  local w=preview
  local tested,phase=0,0
  local timer,id,group,saved
  local function finish(result)
    timer:stop()
    w:close()
    s:close()
    plugin.preferences.actions=result.."|"..tested
    if #app.sprites==0 then app.command.Exit() end
  end
  local function check(ok,msg)
    assert(ok,msg)
    tested=tested+1
  end
  local function run()
    phase=phase+1
    local m=w.model
    if phase==1 then
      w:open()
      w:pause()
      w.actions.show(w)
      check(#w.list.items==6,"list count")
      w.actions.editor(w)
    elseif phase==3 then
      local e=w.edit
      e.d:modify{id="name",text="Run 2"}
      e.d:modify{id="source",option="1  Ink"}
      e.add()
      e.d:modify{id="source",option="2  Idle"}
      e.add()
      check(#e.items==2 and e.items[2].id==m.book.tags[2].id,"add two")
      e.items[2].repeatCount=2
      e.save()
    elseif phase==5 then
      group=m.book.groups[1]
      check(group and group.name=="Run 2","name")
      id=group.id
      check(#m.defs==7 and #m.defs[7].frames==13 and w.grid.last==7,"combination")
      for _,t in ipairs(m.book.tags) do t.visible=false end
      m.book.rates[id]=2
      w.actions.apply(w)
      check(#m.defs==1 and m.timeline.tracks[1].rate==2,"speed")
      m.timeline:advance(51)
      check(m.timeline:frame(1)==2,"advances")
      w:restart()
      app.useTool{tool="pencil",brush=Brush(1),color=Color{r=214,g=25,b=161},points={Point(3,3)}}
    elseif phase==8 then
      check(m.cache[1].image:getPixel(3,3)==app.pixelColor.rgba(214,25,161,255),"group edit")
      w:close()
      check(not w.list and not w.edit and not w.grid,"cleanup")
      w:open()
    elseif phase==10 then
      check(#m.defs==1 and m.defs[1].groupId==id,"restore")
      check(m.timeline.tracks[1].rate==2,"restore speed")
      w.actions.show(w)
      w.actions.editor(w,group)
      check(#w.edit.items==2 and w.edit.items[2].repeatCount==2,"reopen draft")
      w.edit.d:close()
      group.visible=false
      w.actions.apply(w)
      check(#m.defs==0 and not w.grid,"none")
      m.book.tags[2].visible=true
      w.actions.apply(w)
      check(#m.defs==1 and m.defs[1].name=="Idle","show one")
      app.transaction(function() s.tags[2].name="Edited" end)
    elseif phase==16 then
      check(m.defs[1].name=="Edited" and #w.list.items==7,"live refresh")
      finish("PASS")
    end
  end
  timer=Timer{interval=.08,ontick=function()
    local ok,msg=pcall(run)
    if not ok then finish("ERROR "..tostring(msg)) end
  end}
  timer:start()
end
local initControls=init
function init(plugin)
  initControls(plugin)
  if not app.isUIAvailable or not app.fs.userConfigPath:find(".test-profile",1,true) then return end
  plugin:newCommand{id="MonitorActionsTest",title="Test actions",group="view_animation_helpers",
    onclick=function() if #app.sprites==0 then testActions(plugin) end end}
end
