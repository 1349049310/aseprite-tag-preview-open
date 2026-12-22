-- Tiny, hand-drawn 11x11 glyphs. Build once per theme/session and reuse.
local B={}
local colors=app.pixelColor.rgba
local ink=colors(227,232,237,255)
local sea=colors(118,222,194,255)
local function icon(pattern,color)
  local im=Image(11,11,ColorMode.RGB)
  local y=0
  for line in pattern:gmatch("[^/]+") do
    for x=1,#line do
      if line:sub(x,x)=="#" then im:drawPixel(x-1,y,color or ink) end
    end
    y=y+1
  end
  return im
end
local glyph={
  gear=icon("....###/.##.###.##/.######### /..#######/####...####/###.....###/####...####/..#######/.#########/.##.###.##/....###"),
  play=icon("..#/..###/..####/..######/..#######/..########/..#######/..######/..####/..###/..#",sea),
  stop=icon("./.#########/.#########/.#########/.#########/.#########/.#########/.#########/.#########/.#########",sea),
  restart=icon("...#####/..#######/.##.....##/##.......##/##.......##/##.......##/##.......##/.##.....##/.###..###/.#####/.####"),
  list=icon("./.##..######/.##..######/././.##..######/.##..######/././.##..######/.##..######"),
  plus=icon("./....##/....##/....##/##########/##########/....##/....##/....##/....##"),
  minus=icon("././././##########/##########"),
  fit=icon("####...####/####...####/##.......##/##.......##/./....###/./##.......##/##.......##/####...####/####...####"),
  speed=icon("...#####/..#######/.##.....##/##.....####/##....##.##/##...##..##/##..###..##/##..##...##/.##.....##/.##.....##"),
  back=icon("##.......##/##.......##/##.......##/##.......##/##.......##/..#######/....###/.....#"),
}
local titles={gear="设置",play="全部播放",stop="全部暂停",restart="从头播放",list="动作与组合",
              plus="放大",minus="缩小",fit="适应窗口",speed="播放速度",back="返回网格"}
local items={"gear","stop","restart","list","speed","plus","fit","minus","back"}
local normal=Color{r=49,g=55,b=67}
local over=Color{r=76,g=97,b=112}
local pale=Color{r=178,g=194,b=205}
local function symbol(w,i)
  if i==2 and w:anyPaused() then return "play" end
  return items[i]
end
function B.hit(w,x,y)
  if not w.opt.bar or not w.width or y<0 or y>=21 then return end
  local i=math.floor((w.width-1-x)/20)+1
  if i>0 and i<=(w.solo and 9 or 8) and i*20<=w.width then return i end
end
function B.paint(w,gc)
  local width=gc.width
  w.width=width
  if not w.opt.bar then return end
  local count=math.min(w.solo and 9 or 8,math.floor(width/20))
  local hovered=w.hover and w.hover<=count and symbol(w,w.hover)
  local caption=hovered and titles[hovered] or w.info
  if caption and width-count*20>Pixels.width(gc,caption)+8 then Pixels.draw(gc,caption,5,4,pale) end
  for i=1,count do
    local x=width-20*i
    gc.color=w.hover==i and over or normal
    gc:fillRect(Rectangle(x+1,1,18,18))
    gc:drawImage(glyph[symbol(w,i)],x+5,5)
  end
end
function B.click(w,i)
  if i==1 or i==5 then w.controls.show(w)
  elseif i==2 then w:pause()
  elseif i==3 then w:restart()
  elseif i==4 then w.actions.show(w)
  elseif i==6 then w:zoomBy(1)
  elseif i==7 then w:zoomTo(nil)
  elseif i==8 then w:zoomBy(-1)
  elseif i==9 then w:focus(nil) end
end
return B
