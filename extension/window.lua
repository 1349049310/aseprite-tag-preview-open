local Window={}
-- The default editor_selected nine-slice has three logical pixels per side.
local border=3
Window.__index=Window
local floor,min,max=math.floor,math.min,math.max
local function rgb(r,g,b) return Color{r=r,g=g,b=b,a=255} end
local bg,tile,light,label,accent=rgb(29,32,40),rgb(45,49,60),rgb(223,226,232),rgb(222,226,233),rgb(120,211,188)
local rail,still=rgb(90,100,115),rgb(255,193,95)
local darkAccent,darkStill,paleRail=rgb(0,64,62),rgb(90,40,0),rgb(165,174,185)
local text,shorten=Pixels.draw,Pixels.trim

function Window.new(Monitor,Timeline,Grid,Controls,Library,Actions,Toolbar)
  return setmetatable({model=Monitor.new(Timeline),paints=0,ticks=0,
    Library=Library,books={},actions=Actions,toolbar=Toolbar,opt=Controls.defaults(),Grid=Grid,controls=Controls,page=1},Window)
end

function Window:invalidate()
  self.grid,self.drag=nil,nil
  if self.dlg then self.dlg:repaint() end
end
function Window:defaults()
  self.reflections=nil
  self.opt=self.controls.defaults()
  self.solo,self.page,self.back=nil,1,nil
  self.selected=nil
  for _,t in ipairs(self.model.timeline.tracks) do t.paused=false end
  self.model.timeline:setFrameMs(nil)
  self.last=os.clock()
  self.controls.update(self,"fit")
  self:invalidate()
end
function Window:anyPaused()
  if self.opt.paused then return true end
  for _,t in ipairs(self.model.timeline.tracks) do if t.paused then return true end end
  return false
end
function Window:pause()
  self.opt.paused=not self:anyPaused()
  for _,t in ipairs(self.model.timeline.tracks) do t.paused=false end
  self.last=os.clock()
  self.controls.update(self,"play")
end
function Window:cellInfo()
  local m=self.model
  if not m.sprite then return "未打开文件" end
  local g=self.grid
  if g and (g.iw~=m.width or g.ih~=m.height) then g=nil end
  return ("画布 %d × %d    单格 %d × %d"):format(m.width,m.height,
    g and g.logicalW or max(m.width,self.opt.cellW),g and g.logicalH or max(m.height,self.opt.cellH))
end
function Window:setCell(key,value)
  local size=key=="cellW" and self.model.width or self.model.height
  self.opt[key]=value==0 and 0 or max(size or 1,value)
  self:leaveSolo()
  self.page=1
  self:invalidate()
  if self.settings then self.settings:modify{id="cellInfo",text=self:cellInfo()} end
end
function Window:syncDimensions()
  local m,o=self.model,self.opt
  if not m.sprite then return end
  if self.sizeW==m.width and self.sizeH==m.height then return end
  self.sizeW,self.sizeH=m.width,m.height
  if o.cellW>0 then o.cellW=max(o.cellW,m.width) end
  if o.cellH>0 then o.cellH=max(o.cellH,m.height) end
  if self.settings then
    self.writing=true
    self.settings:modify{id="cellW",text=tostring(o.cellW)}
    self.settings:modify{id="cellH",text=tostring(o.cellH)}
    self.settings:modify{id="cellInfo",text=self:cellInfo()}
    self.writing=false
  end
end
function Window:restart()
  self.model.timeline:restart()
  self.last=os.clock()
  self.dlg:repaint()
end
function Window:setSpeed(unit,ms,rate)
  local o=self.opt
  if o.unit==unit and o.ms==ms and o.rate==rate then return end
  o.unit,o.ms,o.rate=unit,ms,rate
  self.model.timeline:setFrameMs(unit~="原帧时长" and ms or nil)
  self.last=os.clock()
  self.controls.update(self,"speed")
end
function Window:layout(rows,cols)
  self.opt.rows,self.opt.cols=rows,cols
  self.page=1
  self:leaveSolo()
  self:invalidate()
end
function Window:zoomTo(z,x,y)
  local o=self.opt
  if self.grid and z then o.panX,o.panY=self.grid:anchor(z,x,y)
  else o.panX,o.panY=0,0 end
  o.zoom=z
  self.controls.update(self,"fit")
  self:invalidate()
end
function Window:zoomBy(dir,x,y)
  local z=self.grid and self.grid.zoom or self.opt.zoom or 1
  self:zoomTo(self.Grid.step(z,dir),x,y)
end
function Window:flip(dir)
  if not self.grid or self.grid.pages<=1 then return end
  self:deselect()
  self.page=(self.page-1+dir)%self.grid.pages+1
  self:invalidate()
end
function Window:leaveSolo()
  if not self.solo then return end
  local b=self.back
  self.opt.zoom,self.opt.panX,self.opt.panY=b.zoom,b.x,b.y
  self.solo,self.back=nil,nil
  self.controls.update(self,"fit")
end
function Window:focus(i)
  if self.solo then self:leaveSolo()
  elseif i and self.model.defs[i] then
    local o=self.opt
    self.back={zoom=o.zoom,x=o.panX,y=o.panY}
    self.solo=i
    o.zoom,o.panX,o.panY=nil,0,0
    self.controls.update(self,"fit")
  end
  self:invalidate()
end

-- Selection owns the arrow keys. Paused tracks keep their own clocks.
function Window:deselect()
  self.recent=nil
  if not self.selected then return end
  self.selected=nil
  if self.dlg then self.dlg:repaint() end
end
function Window:selectTrack(i,toggle)
  local tracks=self.model.timeline.tracks
  local t=tracks[i]
  if not t then return end
  self.selected=t.key
  self.selectedGeneration=self.model.generation
  if self.opt.paused then
    for _,track in ipairs(tracks) do track.paused=true end
    self.opt.paused=false
  end
  if toggle then t.paused=not t.paused else t.paused=true end
end

function Window:scrub(i,x)
  local c=self.grid.cells[i]
  local t=self.model.timeline
  local pos=1+(x-c.sx)/c.len*(t.tracks[i].count-1)
  t:seek(i,pos)
  self.dlg:repaint()
end
function Window:mouseUp(e)
  if self.pressed then
    local name=self.pressed
    self.pressed=nil
    self.hover=self.toolbar.hit(self,e.x,e.y)
    if self.hover==name then self.toolbar.click(self,name) end
    if self.dlg then self.dlg:repaint() end
    return
  end
  local a,g=self.drag,self.grid
  self.drag=nil
  if a and a.seek and g and g.cells[a.seek] and g.cells[a.seek].sx and
     self.model.defs[a.seek].key==self.selected then self:scrub(a.seek,e.x) end
end
function Window:key(e)
  local code=e.code
  if code~="ArrowLeft" and code~="ArrowRight" then return end
  local g=self.grid
  if not g then return end
  for i=g.first,g.last do
    if self.model.defs[i].key==self.selected then
      e:stopPropagation()
      self:selectTrack(i,false)
      self.model.timeline:stepFrame(i,code=="ArrowLeft" and -1 or 1)
      self.dlg:repaint()
      break
    end
  end
end
function Window:mouseDown(e)
  self.drag=nil
  if e.button~=MouseButton.LEFT or e.y<self.toolbar.height then self:deselect() end
  if e.button==MouseButton.RIGHT then self.actions.show(self) return end
  if e.y<self.toolbar.height then
    if e.button~=MouseButton.LEFT then return end
    local tool=self.toolbar.hit(self,e.x,e.y)
    self.pressed,self.hover=tool,tool
    if not tool then self.drag={move=true,x=e.x,y=e.y} end
    self.dlg:repaint()
    return
  end
  local g=self.grid
  if not g then return end
  local i,dir=g:hit(e.x,e.y)
  if dir then self:flip(dir) return end
  if not i then self:deselect() return end
  local c=g.cells[i]
  if e.x<c.x or e.x>=c.x+g.vw or e.y<c.y or
     (e.y>=c.y+g.vh and (not c.cy or e.y<c.cy-2 or e.y>=c.y+g.ch-2)) then
    self:deselect()
    return
  end
  if e.button==MouseButton.LEFT then
    if c.sx and e.y>=c.cy-2 and e.x>=c.sx-5 then
      self:selectTrack(i,false)
      self.drag={seek=i}
      self:scrub(i,e.x)
      return
    end
    self.recent={index=i,paused=self.model.timeline.tracks[i].paused,global=self.opt.paused,at=os.clock()}
    self:selectTrack(i,true)
    self.dlg:repaint()
  elseif g.clip and e.button==MouseButton.MIDDLE then
    self.drag={x=e.x-g.panX,y=e.y-g.panY}
  end
end
function Window:doubleClick(e)
  if not self.grid or e.button~=MouseButton.LEFT then return end
  local i=self.grid:hit(e.x,e.y)
  local c=i and self.grid.cells[i]
  if not c or e.x<c.x or e.x>=c.x+self.grid.vw or e.y<c.y or e.y>=c.y+self.grid.vh then
    if not c or not c.cy or e.y<c.cy-2 then self:deselect() end
    return
  end
  local r=self.recent
  if r and r.index==i and os.clock()-r.at<.8 then
    self.opt.paused=r.global
    if r.global then
      for _,t in ipairs(self.model.timeline.tracks) do t.paused=false end
    end
    self.model.timeline.tracks[i].paused=r.paused
  end
  self.recent=nil
  self:focus(i)
end
function Window:mouseMove(e)
  local g,a=self.grid,self.drag
  if a and a.move then
    local r,u=self.dlg.bounds,app.uiScale
    self.dlg.bounds=Rectangle(r.x+(e.x-a.x)*u,r.y+(e.y-a.y)*u,r.width,r.height)
    return
  end
  if a and g then
    if a.seek then self:scrub(a.seek,e.x) return end
    g:pan(e.x-a.x,e.y-a.y)
    self.opt.panX,self.opt.panY=g.panX,g.panY
    self.dlg:repaint()
  else
    local tool=self.toolbar.hit(self,e.x,e.y)
    if tool~=self.hover then
      self.hover=tool
      self.helpAt=tool=="help" and os.clock()+.35 or nil
      self.helpVisible=false
      self.dlg:repaint()
    end
  end
end
function Window:wheel(e)
  if e.deltaY==0 or e.y and e.y<self.toolbar.height then return end
  local dir=e.deltaY<0 and 1 or -1
  if e.shiftKey then self:flip(-dir) else self:zoomBy(dir,e.x,e.y) end
end

-- Make a one-pixel-per-square texture only on layout changes. The canvas
-- scales this tiny image, avoiding hundreds of rectangle calls every tick.
local function checker(g)
  local a,b=app.pixelColor.rgba(170,174,184,255),app.pixelColor.rgba(211,214,221,255)
  local pattern=Image(max(1,floor(g.vw/8+.5)),max(1,floor(g.vh/8+.5)),ColorMode.RGB)
  for it in pattern:pixels() do it((it.x+it.y)%2==0 and a or b) end
  return pattern
end

function Window:geometry(gc,w,h)
  local m,o=self.model,self.opt
  local solo=self.solo and min(#m.defs,self.solo)
  local captionH=gc:measureText("A0").height
  local g=self.Grid.new(#m.defs,w,h,m.width,m.height,captionH,o,self.page,solo,2*border,self.toolbar.height)
  if not (self.drag and self.drag.move) then self.drag=nil end
  if not solo then self.page=g.page end
  if g.footer>0 then
    g.nav=g.page.." / "..g.pages
    g.navX=floor((w-gc:measureText(g.nav).width)/2)
  end
  g.defs,g.cells=m.defs,{}
  if o.background=="棋盘格" then g.pattern=checker(g)
  elseif o.background~="透明" then
    g.fill=o.background=="浅灰" and light or o.background=="自选颜色" and o.color or tile
  end
  for i=g.first,g.last do
    local x=g.ox+((i-g.first)%g.cols)*g.cw
    local y=g.oy+floor((i-g.first)/g.cols)*g.ch
    local c={x=x+2,y=y+2,rect=Rectangle(x+2,y+2,g.vw,g.vh)}
    if g.caption>0 then
      local def=m.defs[i]
      c.len=min(50,max(8,floor((g.cw-12)*.52)))
      c.sx=x+g.cw-8-c.len
      c.name=shorten(gc,def.name,c.sx-x-12)
      c.cy=y+g.ch-g.caption+2
      c.sy=c.cy+floor((g.caption-6)/2)
      c.rail=Rectangle(c.sx,c.sy-1,c.len+1,3)
    end
    g.cells[i]=c
  end
  self.grid=g
  return g
end

function Window:paint(gc)
  local start=os.clock()
  local m,w,h=self.model,gc.width,gc.height
  gc.antialias=false
  gc.color=app.theme.color.window_face
  gc:fillRect(Rectangle(0,0,w,h))
  self.toolbar.paint(self,gc)
  local top=self.toolbar.height+border
  if w<4*border+1 or h<top+3*border+1 then return end
  local canvas=self.opt.canvasColor
  local bright=299*canvas.red+587*canvas.green+114*canvas.blue>=135000
  local caption=bright and bg or label
  local pointer=bright and darkAccent or accent
  local pausedInk=bright and darkStill or still
  gc.color=canvas
  gc:fillRect(Rectangle(border,top,w-2*border,h-top-border))
  gc:drawThemeRect("editor_selected",border,top,w-2*border,h-top-border)
  local sprite=app.sprite
  if not sprite or sprite.id~=m.spriteId then
    text(gc,"请打开动画文件",10,32,caption)
    self.toolbar.help(self,gc)
    return
  end
  if m.dirty then m:refresh(start) end
  if #m.defs==0 then
    text(gc,"请在「动作与组合」中勾选要预览的标签",10,32,caption)
    self.grid=nil
    self.toolbar.help(self,gc)
    return
  end
  if w<8 or h<32 then return end
  local g=self.grid
  if not g or g.w~=w or g.h~=h or g.defs~=m.defs or g.iw~=m.width or g.ih~=m.height then
    g=self:geometry(gc,w,h)
  end
  for i=g.first,g.last do
    local c=g.cells[i]
    if g.pattern then
      gc:drawImage(g.pattern,0,0,g.pattern.width,g.pattern.height,c.x,c.y,g.vw,g.vh)
    elseif g.fill then
      gc.color=g.fill
      gc:fillRect(c.rect)
    end
    local n=m.timeline:frame(i)
    local im=m:display(n,g.dw,g.dh)
    if g.clip then
      gc:save()
      gc:beginPath()
      gc:rect(c.rect)
      gc:clip()
    end
    gc:drawImage(im,0,0,im.width,im.height,c.x+g.dx,c.y+g.dy,g.dw,g.dh)
    if g.refHeight>0 then Reflection.draw(self,gc,n,im,c.x+g.dx,c.y+g.dy,g) end
    if g.clip then gc:restore() end
    local t=m.timeline.tracks[i]
    local paused=self.opt.paused or t.paused
    if self.selected==t.key then
      gc.color=paused and pausedInk or pointer
      gc:strokeRect(c.rect)
    end
    if t.paused then
      gc.color=bg
      gc:fillRect(Rectangle(c.x+3,c.y+3,11,11))
      gc.color=still
      gc:fillRect(Rectangle(c.x+5,c.y+5,2,7))
      gc:fillRect(Rectangle(c.x+10,c.y+5,2,7))
    end
    if g.caption>0 then
      text(gc,c.name,c.x+3,c.cy,paused and pausedInk or caption)
      gc.color=bright and paleRail or rail
      gc:fillRect(c.rail)
      local p=m.timeline:position(i)
      local x=c.sx+floor(c.len*(t.count==1 and .5 or ((p-1)/(t.count-1)))+.5)
      gc.color=paused and pausedInk or pointer
      gc:fillRect(Rectangle(x-1,c.sy-4,2,9))
      gc:fillRect(Rectangle(x-3,c.sy-5,6,2))
      gc:fillRect(Rectangle(x-3,c.sy+4,6,2))
    end
    c.frame=n
    if m.defs[i].isGroup then c.step=m.timeline.tracks[i].step end
  end
  if g.footer>0 then
    text(gc,"<",10,g.navTop+4,pointer)
    text(gc,g.nav,g.navX,g.navTop+4,caption)
    text(gc,">",w-18,g.navTop+4,pointer)
  end
  self.toolbar.help(self,gc)
  self.paints=self.paints+1
  if self.onPainted then self.onPainted(self,start,os.clock()) end
end

function Window:bind(s)
  self.reflections=nil
  local m=self.model
  self.grid,self.drag,self.recent=nil,nil,nil
  self.actions.close(self)
  if m.book then m.book:compact() end
  local book
  if s then
    local id=s.filename~="" and s.filename or s.id
    book=self.books[s.id] or self.books[id] or self.Library.new()
    self.books[s.id]=book
    book.rates=book.rates or {}
    self.books[id]=book
  end
  m:bind(s,book)
  self:syncDimensions()
  if self.opt.unit~="原帧时长" then m.timeline:setFrameMs(self.opt.ms) end
  if self.previousId~=m.spriteId then
    self.selected=nil
    self.page=1
    self:leaveSolo()
  elseif self.saved then
    m.timeline.tracks=self.saved
    m.timeline:sync(m.defs)
    m:rates()
  end
  self.previousId,self.saved=m.spriteId,nil
end

function Window:tick()
  if not self.dlg then return end
  local now=os.clock()
  local m,s=self.model,app.sprite
  local changed=false
  if self.helpAt and now>=self.helpAt then
    self.helpAt,self.helpVisible=nil,true
    changed=true
  end
  if (s and s.id or nil)~=m.spriteId then
    self:bind(s)
    self.last=now
    changed=true
  end
  if s then
    local dirty=m:refresh(now)
    if self.selected and self.selectedGeneration~=m.generation then
      self.selected,self.recent=nil,nil
      changed=true
    end
    if m.width~=self.sizeW or m.height~=self.sizeH then self:syncDimensions() end
    if self.list and self.list.raw~=m.raw then self.actions.refresh(self) end
    local moved=not self.opt.paused and m.timeline:advance((now-self.last)*1000*self.opt.rate)
    local g=self.grid
    if #m.defs==0 then
      changed=changed or g~=nil
    elseif changed or not g or g.defs~=m.defs or g.iw~=m.width or g.ih~=m.height then
      changed=true
    elseif moved or dirty or m.hasGroup then
      -- Skip repaints for changes confined to another page or a hidden
      -- source frame. All clocks still advance, including offscreen slots.
      for i=g.first,g.last do
        local n=m.timeline:frame(i)
        if g.cells[i].frame~=n or (g.cells[i].step and g.cells[i].step~=m.timeline.tracks[i].step)
           or (dirty and m:needsRender(n)) then changed=true break end
      end
    end
    if not dirty and not changed and g and #m.defs>0 and app.frame and
        m:probe(now,app.frame.frameNumber,g.first,g.last) then changed=true end
  end
  self.last=now
  self.ticks=self.ticks+1
  if self.onTick then self.onTick(self,now) end
  if changed and self.dlg then self.dlg:repaint() end
end

function Window:release()
  self.reflections=nil
  if self.timer then self.timer:stop() end
  for _,listener in ipairs(self.selectionListeners or {}) do app.events:off(listener) end
  self.selectionListeners,self.selected,self.recent=nil,nil,nil
  self.actions.close(self)
  if self.settings then self.settings:close() end
  if self:anyPaused() then
    self.saved={}
    for i,t in ipairs(self.model.timeline.tracks) do self.saved[i]={key=t.key,elapsed=t.elapsed,paused=t.paused} end
  end
  self.timer,self.dlg,self.grid,self.drag=nil,nil,nil,nil
  if self.model.book then self.model.book:compact() end
  self.model:detach()
end
function Window:close()
  if self.dlg then
    self.bounds=self.dlg.bounds
    self.dlg:close()
    if self.dlg then self:release() end
  end
end

function Window:open()
  if self.dlg then return end
  self:bind(app.sprite)
  self.pressed,self.hover,self.helpAt,self.helpVisible=nil,nil,nil,false
  self.dlg=Dialog{title="按标签预览",notitlebar=true,resizeable=true,autofit=0,onclose=function()
    if self.dlg then self.bounds=self.dlg.bounds self:release() end
  end}
  self.dlg:canvas{id="grid",width=200,height=96,autoscaling=true,
    onpaint=function(e) self:paint(e.context) end,
    onwheel=function(e) self:wheel(e) end,
    onmousedown=function(e) self:mouseDown(e) end,
    onmousemove=function(e) self:mouseMove(e) end,
    onmouseup=function(e) self:mouseUp(e) end,
    onkeydown=function(e) self:key(e) end,
    ondblclick=function(e) self:doubleClick(e) end}
  self.controls.update(self,"fit")
  local u=app.uiScale
  self.last=os.clock()
  local bounds=self.bounds or Rectangle(8*u,58*u,412*u,336*u)
  self.dlg:show{wait=false,bounds=bounds}
  if not self.bounds then self.dlg.bounds=bounds end
  self.selectionListeners={}
  local function clearSelection()
    if self.selected then self:deselect() end
  end
  for _,name in ipairs({"sitechange","fgcolorchange","bgcolorchange","beforecommand"}) do
    self.selectionListeners[#self.selectionListeners+1]=app.events:on(name,clearSelection)
  end
  self.timer=Timer{interval=0.016,ontick=function() self:tick() end}
  self.timer:start()
end
return Window
