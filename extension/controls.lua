-- Native widgets live outside the paint loop. Only explicit user actions
-- update their texts, so no dialog layouts are triggered by animation ticks.
local C={}
local native="原帧时长"
local units={native,"FPS","ms/frame"}
local backgrounds={"深灰","浅灰","棋盘格","自选颜色","透明"}
local function fmt(x) return string.format("%.6f",x):gsub("0+$",""):gsub("%.$","") end
function C.defaults()
  return {reflect=false,reflectHeight=50,gap=1,near=48,far=0,paused=false,unit=native,ms=100,rate=1,rows=0,cols=0,labels=true,
          panX=0,panY=0,cellW=0,cellH=0,background=backgrounds[1],color=Color{r=68,g=84,b=106,a=255},
          canvasColor=Color{r=29,g=32,b=40,a=255}}
end

local function timing(opt)
  return opt.unit=="FPS" and 1000/opt.ms or opt.ms
end
function C.update(w,id)
  local o=w.opt
  if w.dlg and id~="fit" then w.dlg:repaint() end
end
function C.show(w)
  w:deselect()
  if w.settings then w.settings:close() return end
  local opt=w.opt
  local d
  d=Dialog{title="按标签预览 · 设置",resizeable=true,autofit=0,onclose=function()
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
      if valid then apply(value) end
      d:modify{id=id,tooltip=valid and "" or "数值无效，保留上次有效值"}
    end}
  end
  d:tab{id="timing",text="播放"}
  d:combobox{id="unit",label="计时方式",options=units,option=opt.unit,onchange=updateUnit}
  input("value","帧率 / 帧时长",timing(opt),0.001,1000000,false,function(v)
    w:setSpeed(opt.unit,opt.unit=="FPS" and 1000/v or v,opt.rate)
  end,opt.unit~=native)
  d:slider{id="rate",label="播放倍率 %",min=5,max=1600,value=math.floor(opt.rate*100+.5),
    onchange=function() w:setSpeed(opt.unit,opt.ms,d.data.rate/100) end}
  d:button{text="原速",onclick=function()
    d:modify{id="rate",value=100}
    w:setSpeed(opt.unit,opt.ms,1)
  end}
  d:newrow()
  d:button{text="动作与组合",onclick=function() d:close() w.actions.show(w) end}
  d:tab{id="layout",text="布局"}
  input("rows","行数",opt.rows,0,999,true,function(v) w:layout(v,opt.cols) end)
  input("cols","列数",opt.cols,0,999,true,function(v) w:layout(opt.rows,v) end)
  input("cellW","单格宽度 px",opt.cellW,0,65535,true,function(v) w:setCell("cellW",v) end)
  input("cellH","单格高度 px",opt.cellH,0,65535,true,function(v) w:setCell("cellH",v) end)
  d:newrow()
  d:label{id="cellInfo",text=w:cellInfo()}
  d:tab{id="appearance",text="外观"}
  d:color{id="canvasColor",label="窗口底色",color=opt.canvasColor,onchange=function()
    if w.writing then return end
    local c=d.data.canvasColor
    opt.canvasColor=Color{r=c.red,g=c.green,b=c.blue,a=255}
    w:deselect()
    w.dlg:repaint()
  end}
  d:combobox{id="background",label="单格底色",options=backgrounds,option=opt.background,onchange=function()
    if not w.writing then w:deselect() opt.background=d.data.background w:invalidate() end
  end}
  d:color{id="color",label="自选底色",color=opt.color,onchange=function()
    if w.writing then return end
    w:deselect()
    local c=d.data.color
    opt.color=Color{r=c.red,g=c.green,b=c.blue,a=255}
    opt.background=backgrounds[4]
    w.writing=true
    d:modify{id="background",option=opt.background}
    w.writing=false
    w:invalidate()
  end}
  d:newrow()
  d:check{id="labels",text="名称和进度条",selected=opt.labels,onclick=function()
    opt.labels=d.data.labels
    w:invalidate()
  end}
  d:tab{id="mirror",text="倒影"}
  local fields={{"reflectHeight","高度比例 %",1,100},{"gap","间距 px",0,32},
                {"near","起点不透明度 %",0,100},{"far","末端不透明度 %",0,100}}
  d:check{id="reflect",label="倒影效果",text="启用",selected=opt.reflect,onclick=function()
    opt.reflect=d.data.reflect
    for _,field in ipairs(fields) do d:modify{id=field[1],enabled=opt.reflect} end
    if not opt.reflect then w.reflections=nil end
    w:invalidate()
  end}
  d:newrow()
  for _,field in ipairs(fields) do
    local id=field[1]
    d:slider{id=id,label=field[2],min=field[3],max=field[4],value=opt[id],
      enabled=opt.reflect,onchange=function() opt[id]=d.data[id] w:invalidate() end}
  end
  d:endtabs{}
  d:newrow()
  d:button{text="恢复默认",onclick=function()
    d:close()
    w:defaults()
    C.show(w)
  end}
  d:button{text="完成",onclick=function() d:close() end}
  d:show{wait=false,autoscrollbars=true}
end
return C
