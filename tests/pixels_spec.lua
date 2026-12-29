Glyphs=dofile("extension/glyphs.lua")
local P=dofile("extension/pixels.lua")
local seen={}
local gc={images=0,latins=0}
function gc:measureText(s)
  assert(not s:find("[\228-\239]"),"host text metrics used for cached glyph")
  return {width=#s*6}
end
function gc:fillText(s,x,y)
  assert(not s:find("[\228-\239]"),"host text rendering used for cached glyph")
  self.latins=self.latins+1
end
function gc:drawImage(im,x,y)
  assert((im.width==12 or im.width==7) and im.height==12 and not im:isEmpty())
  if seen[x] then assert(seen[x]==im.id,"glyph cache miss") end
  seen[x]=im.id
  self.images=self.images+1
end
local names="适应原速设置全部播放暂停从头动作与组合大小缩窗口速度返回网格绘画待机行走攻击跳跃转身奔跑漂浮滑行下落推动休息"
local color=Color{r=93,g=205,b=255}
for _,code in utf8.codes(names) do
  local glyph=assert(Glyphs(code),utf8.char(code))
  assert(#glyph==12)
  for _,v in ipairs(glyph) do assert(v>=0 and v<=4095) end
end
assert(P.width(gc,names)==utf8.len(names)*12)
assert(P.width(gc,"Idle待机01")==66)
assert(P.trim(gc,"向右奔跑",42)=="向右...")
assert(P.trim(gc,"向右奔跑",8)=="")
for i=1,2 do P.draw(gc,names.." A",1,1,color) end
assert(gc.images==(utf8.len(names)+1)*2 and gc.latins==0)
print("pixels_spec PASS")
