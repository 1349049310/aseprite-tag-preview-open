-- Native widgets live outside the paint loop. Only explicit user actions
-- update their texts, so no dialog layouts are triggered by animation ticks.
local C={}
local native="原帧时长"
local units={native,"FPS","ms/frame"}
local backgrounds={"深灰","浅灰","棋盘格","自选颜色"}
local function fmt(x) return string.format("%.6f",x):gsub("0+$",""):gsub("%.$","") end
function C.defaults()
  return {paused=false,unit=native,ms=100,rate=1,rows=0,cols=0,labels=true,bar=true,
          panX=0,panY=0,cellW=0,cellH=0,background=backgrounds[1],color=Color{r=68,g=84,b=106,a=255}}
end

local function timing(opt)
  return opt.unit=="FPS" and 1000/opt.ms or opt.ms
end
local function speedLabel(opt)
  if opt.rate~=1 then return ("%.4g"):format(opt.rate).."x" end
  if opt.unit==native then return "原速" end
  local s=("%.4g"):format(timing(opt))..(opt.unit=="FPS" and " FPS" or " ms")
  return #s<=8 and s or "固定速率"
end
local function zoomLabel(opt)
  return opt.zoom and (("%.4g"):format(opt.zoom*100).."%") or "适应"
end
function C.update(w,id)
  local o=w.opt
  w.info=zoomLabel(o).."    "..speedLabel(o)
  if id=="fit" and w.settings and not w.fromEntry then
    w.writing=true
    w.settings:modify{id="zoom",text=fmt((o.zoom or 0)*100)}
    w.writing=false
  end
  if w.dlg and id~="fit" then w.dlg:repaint() end
end
function C.show(w)
  if w.settings then w.settings:close() return end
  local opt=w.opt
  local d
  d=Dialog{title="按标签预览 · 设置",onclose=function()
    if w.settings==d then w.settings=nil end
  end}
  w.settings=d
  local function updateUnit()
    if w.writing then return end
    w:setSpeed(d.data.unit,opt.ms,opt.rate)
    w.writing=true
    d:modify{id="value",enabled=opt.unit~=native,text=fmt(timing(opt))}
    w.writing=false
  end
  local function input(id,title,initial,minValue,maxValue,integer,apply,enabled)
    d:entry{id=id,label=title,text=fmt(initial),enabled=enabled~=false,onchange=function()
      if w.writing then return end
      local value=tonumber(d.data[id])
      local valid=value and value>=minValue and value<=maxValue and
                   (not integer or value==math.floor(value))
      if valid then
        w.fromEntry=true
        apply(value)
        w.fromEntry=false
      end
      if w.badInput~= (not valid) then
        w.badInput=not valid
        d:modify{id="hint",text=valid and "修改即时生效" or "数值超出范围，保留上次有效值"}
      end
    end}
  end
  w.badInput=false
  d:separator{text="播放"}
  d:combobox{id="unit",label="计时方式",options=units,option=opt.unit,onchange=updateUnit}
  input("value","帧率 / 帧时长",timing(opt),0.001,1000000,false,function(v)
    w:setSpeed(opt.unit,opt.unit=="FPS" and 1000/v or v,opt.rate)
  end,opt.unit~=native)
  input("rate","播放倍率  0.05–16",opt.rate,0.05,16,false,function(v)
    w:setSpeed(opt.unit,opt.ms,v)
  end)
  d:separator{text="布局    0 表示自动"}
  input("rows","行数",opt.rows,0,999,true,function(v) w:layout(v,opt.cols) end)
  input("cols","列数",opt.cols,0,999,true,function(v) w:layout(opt.rows,v) end)
  input("cellW","单格宽度 px",opt.cellW,0,65535,true,function(v) w:setCell("cellW",v) end)
  input("cellH","单格高度 px",opt.cellH,0,65535,true,function(v) w:setCell("cellH",v) end)
  d:newrow()
  d:label{id="cellInfo",text=w:cellInfo()}
  input("zoom","缩放 %    0–6400",(opt.zoom or 0)*100,0,6400,false,function(v)
    w:zoomTo(v>0 and math.max(.01,v/100) or nil)
  end)
  d:separator{text="显示"}
  d:combobox{id="background",label="底色",options=backgrounds,option=opt.background,onchange=function()
    if not w.writing then opt.background=d.data.background w:invalidate() end
  end}
  d:color{id="color",color=opt.color,onchange=function()
    local c=d.data.color
    opt.color=Color{r=c.red,g=c.green,b=c.blue,a=255}
    opt.background=backgrounds[4]
    w.writing=true
    d:modify{id="background",option=opt.background}
    w.writing=false
    w:invalidate()
  end}
  d:check{id="labels",text="名称和进度条",selected=opt.labels,onclick=function()
    opt.labels=d.data.labels
    w:invalidate()
  end}
  d:check{id="bar",text="控制栏",selected=opt.bar,onclick=function()
    opt.bar=d.data.bar
    C.update(w,"bar")
    w:invalidate()
  end}
  d:newrow()
  d:label{text="点按暂停 · 左右键逐帧 · 双击单看"}
  d:newrow()
  d:label{text="滚轮缩放 · 中键平移 · 右击设置"}
  d:newrow()
  d:label{id="hint",text="修改即时生效"}
  d:newrow()
  d:button{text="恢复默认",onclick=function()
    d:close()
    w:defaults()
    C.show(w)
  end}
  d:button{text="动作",onclick=function() d:close() w.actions.show(w) end}
  d:button{text="完成",onclick=function() d:close() end}
  d:show{wait=false}
end
return C
