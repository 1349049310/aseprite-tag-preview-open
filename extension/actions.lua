-- Each editor has a private draft. Nothing is written to the user's sprite.
local A={}
local function rgb(r,g,b) return Color{r=r,g=g,b=b,a=255} end
local bg,band,selected,fg,dim,mint=rgb(255,255,255),rgb(232,232,232),rgb(255,85,85),
                                  rgb(30,30,30),rgb(90,90,90),rgb(51,61,70)
local row=20
local function clamp(i,n) return math.max(1,math.min(i,n)) end
local function draw(gc,state,items,describe)
  gc.color=bg
  gc:fillRect(Rectangle(0,0,gc.width,gc.height))
  state.capacity=math.max(1,math.floor(gc.height/row))
  state.top=clamp(state.top,#items-state.capacity+1)
  for j=1,state.capacity do
    local i=state.top+j-1
    local item=items[i]
    if not item then break end
    local y=(j-1)*row
    local prefix,name,info=describe(item,i)
    gc.color=i==state.index and selected or (i%2==0 and band or bg)
    gc:fillRect(Rectangle(0,y,gc.width,row))
    local ink=i==state.index and bg
    Pixels.draw(gc,prefix,6,y+4,ink or (item.visible==false and dim or mint))
    local right=gc.width-8-Pixels.width(gc,info)
    Pixels.draw(gc,info,right,y+4,ink or dim)
    Pixels.draw(gc,Pixels.trim(gc,name,right-42),34,y+4,ink or fg)
  end
  if #items==0 then Pixels.draw(gc,state.empty,10,10,dim) end
  if state.capacity<#items then
    gc.color=mint
    gc:fillRect(Rectangle(gc.width-3,math.floor((state.top-1)*gc.height/#items),
                             3,math.max(2,math.floor(state.capacity*gc.height/#items))))
  end
end
local function bringIntoView(state)
  state.top=math.max(1,math.min(state.top,state.index))
  state.top=math.max(state.top,state.index-state.capacity+1)
end
function A.close(w)
  if w.edit then w.edit.d:close() end
  if w.list then w.list.d:close() end
end
function A.apply(w)
  w:deselect()
  w:leaveSolo()
  w.model:compile()
  w:invalidate()
  if w.list then w.list.d:repaint() end
end
local function selectedItem(w,index)
  local l=w.list
  l.index=clamp(index,#l.items)
  local item=l.items[l.index]
  l.busy=true
  l.d:modify{id="rate",text=tostring(item and w.model.book.rates[item.id] or 1),enabled=item~=nil}
  l.d:modify{id="edit",enabled=item~=nil and item.items~=nil}
  l.busy=false
  bringIntoView(l)
  l.d:repaint()
end
function A.refresh(w,focus)
  local l,m=w.list,w.model
  if not l then return end
  local q=(l.d.data.find or ""):lower()
  l.items,l.raw={},m.raw
  local index=1
  for _,entries in ipairs({m.book.tags,m.book.groups}) do
    for _,item in ipairs(entries) do
      if item.name:lower():find(q,1,true) then
        l.items[#l.items+1]=item
        if item.id==focus then index=#l.items end
      end
    end
  end
  selectedItem(w,index)
  if w.edit and w.edit.raw~=m.raw then w.edit.updateTags() end
end

function A.editor(w,group)
  if w.edit then w.edit.d:close() end
  local book=w.model.book
  local e={items={},index=1,top=1,capacity=6,empty="选择标签后点击「添加」"}
  for i,item in ipairs(group and group.items or {}) do
    e.items[i]={id=item.id,repeatCount=item.repeatCount,forward=item.forward}
  end
  local d=Dialog{title=group and "编辑组合" or "新建组合",autofit=0,
    onclose=function() if w.edit==e then w.edit=nil end end}
  w.edit,e.d=e,d
  local function select(i)
    e.index=clamp(i,#e.items)
    bringIntoView(e)
    local item=e.items[e.index]
    e.busy=true
    d:modify{id="repeatCount",text=tostring(item and item.repeatCount or 1),enabled=item~=nil}
    d:modify{id="forward",selected=item~=nil and item.forward,enabled=item~=nil}
    e.busy=false
    d:repaint()
  end
  local function move(delta)
    local j=e.index+delta
    if not e.items[j] then return end
    e.items[j],e.items[e.index]=e.items[e.index],e.items[j]
    select(j)
  end
  local function done(id)
    d:close()
    w.list.d:modify{id="find",text=""}
    A.refresh(w,id)
    A.apply(w)
    if id and w.grid then
      for i,def in ipairs(w.model.defs) do
        if def.key==id then
          w.page=math.ceil(i/(w.grid.rows*w.grid.cols))
          w:invalidate()
          break
        end
      end
    end
  end
  local function tagNames()
    local names={}
    e.raw=w.model.raw
    e.lookup={}
    for i,t in ipairs(book.tags) do
      local name=i.."  "..t.name
      names[i]=name
      e.lookup[name]=t.id
    end
    return names
  end
  function e.updateTags()
    local options=tagNames()
    d:modify{id="source",options=options,option=options[1]}
    d:repaint()
  end
  d:entry{id="name",label="名称",text=group and group.name or ("组合 "..(#book.groups+1))}
  d:combobox{id="source",label="动作",options=tagNames()}
  function e.add()
    local id=e.lookup[d.data.source]
    if not id then return end
    e.items[#e.items+1]={id=id,repeatCount=1,forward=false}
    select(#e.items)
  end
  d:button{text="添加",onclick=e.add}
  d:newrow()
  d:canvas{width=304,height=120,autoscaling=true,onpaint=function(ev)
    draw(ev.context,e,e.items,function(item,i)
      local t=book.byId[item.id]
      return tostring(i),t and t.name or "标签已移除",(item.forward and "正向" or "原方向").." x"..tostring(item.repeatCount or "?")
    end)
  end,onmousedown=function(ev)
    w:deselect()
    select(e.top+math.floor(ev.y/row))
  end,onwheel=function(ev)
    e.top=e.top+(ev.deltaY>0 and 1 or -1)
    d:repaint()
  end}
  d:newrow()
  d:button{text="上移",onclick=function() move(-1) end}
  d:button{text="下移",onclick=function() move(1) end}
  d:button{text="移除",onclick=function()
    if #e.items>0 then table.remove(e.items,e.index) select(e.index) end
  end}
  d:entry{id="repeatCount",label="选中项重复次数",text="1",onchange=function()
    if not e.busy and e.items[e.index] then
      local v=tonumber(d.data.repeatCount)
      e.items[e.index].repeatCount=(v and v>=1 and v%1==0 and v<=65536) and v or false
      d:repaint()
    end
  end}
  d:check{id="forward",text="强制正向",onclick=function()
    if not e.busy and e.items[e.index] then
      e.items[e.index].forward=d.data.forward
      d:repaint()
    end
  end}
  d:newrow()
  if group then
    d:button{text="删除组合",onclick=function()
      if app.alert{title="删除组合",text="只移除预览组合「"..group.name.."」？",buttons={"删除","取消"}}==1 then
        book:remove(group.id)
        book.rates[group.id]=nil
        done()
      end
    end}
  end
  d:button{text="取消",onclick=function() d:close() end}
  function e.save()
    local saved,err=book:save(group and group.id,d.data.name,e.items)
    if not saved then app.alert(err) return end
    done(saved.id)
  end
  d:button{text="保存组合",onclick=e.save}
  d:show{wait=false}
  select(1)
end

function A.show(w)
  w:deselect()
  if w.list then A.close(w) return end
  local book=w.model.book
  if not book then app.alert("请先打开动画文件。") return end
  local l={items={},top=1,index=1,capacity=8,empty="没有匹配的动作"}
  local d=Dialog{title="动作与组合",autofit=0,onclose=function()
    if w.edit then w.edit.d:close() end
    if w.list==l then w.list=nil end
  end}
  w.list,l.d=l,d
  local function setVisible(v)
    for _,t in ipairs(l.items) do
      if v==nil then t.visible=not t.visible else t.visible=v end
    end
    A.apply(w)
  end
  local function showRow(t)
    local info=t.items and ("组合 "..#t.items.." 段") or (#t.def.frames.." 帧")
    local rate=book.rates[t.id]
    if rate then info=rate.."x  "..info end
    if t.error then info="超出上限" end
    return t.visible and "[x]" or "[ ]",t.name,info
  end
  d:entry{id="find",label="搜索",text="",onchange=function() A.refresh(w) end}
  d:button{text="全选",onclick=function() setVisible(true) end}
  d:button{text="全不选",onclick=function() setVisible(false) end}
  d:button{text="反选",onclick=function() setVisible(nil) end}
  d:newrow()
  d:canvas{width=306,height=160,autoscaling=true,
    onpaint=function(ev) draw(ev.context,l,l.items,showRow) end,
    onwheel=function(ev)
      l.top=l.top+(ev.deltaY>0 and 1 or -1)
      d:repaint()
    end,
    onmousedown=function(ev)
      w:deselect()
      local i=l.top+math.floor(ev.y/row)
      local item=l.items[i]
      if not item then return end
      selectedItem(w,i)
      if ev.x<34 then item.visible=not item.visible A.apply(w)
      elseif ev.button==MouseButton.RIGHT and item.items then A.editor(w,item) end
    end,
    ondblclick=function(ev)
      local t=l.items[l.top+math.floor(ev.y/row)]
      if ev.x>=34 and t then
        if t.items then A.editor(w,t) else t.visible=not t.visible A.apply(w) end
      end
    end}
  d:entry{id="rate",label="单项倍率",text="1",onchange=function()
    local item=l.items[l.index]
    if not item or l.busy then return end
    local value=tonumber(d.data.rate)
    if value and value>=.05 and value<=16 then
      book.rates[item.id]=value~=1 and value or nil
      w.model:rates()
      d:repaint()
    end
  end}
  d:newrow()
  d:label{text="点方框切换显示，点名称选中动作"}
  d:newrow()
  d:button{text="新建组合",onclick=function() A.editor(w) end}
  d:button{id="edit",text="编辑组合",onclick=function()
    local item=l.items[l.index]
    if item and item.items then A.editor(w,item) end
  end}
  d:button{text="完成",onclick=function() A.close(w) end}
  d:show{wait=false}
  A.refresh(w)
end
return A
