-- Aseprite's title buttons are 9x11, with a 1 px gap and a 5x6 icon.
-- The surrounding titleless dialog already supplies the 3 px outer margin.
local B={height=11}
local names={"close","settings","play","fit","help"}
local wrench={}
local function drawWrench(gc,x,y,ink)
  local key=ink.rgbaPixel
  local im=wrench[key]
  if not im then
    im=Image(5,6,ColorMode.RGB)
    for j,line in ipairs({"..#..","..#.#","..###",".##..","##...","#...."}) do
      for i=1,5 do if line:sub(i,i)=="#" then im:drawPixel(i-1,j-1,key) end end
    end
    wrench[key]=im
  end
  gc:drawImage(im,x,y)
end
function B.hit(w,x,y)
  if not w.width or y<0 or y>=B.height or x<0 or x>=w.width then return end
  local d=w.width-1-x
  if d%10<9 then return names[1+math.floor(d/10)] end
end
function B.paint(w,gc)
  local width=gc.width
  w.width=width
  local colors=app.theme.color
  gc.color=colors.window_face
  gc:fillRect(Rectangle(0,0,width,B.height+3))
  gc.color=colors.window_titlebar_face
  gc:fillRect(Rectangle(0,0,width,B.height))
  if width>=116 then Pixels.draw(gc,"按标签预览",2,0,colors.window_titlebar_text) end
  for i,name in ipairs(names) do
    local x=width+1-i*10
    if x<0 then break end
    local hot=w.hover==name
    local down=hot and w.pressed==name
    local state=down and "selected" or hot and "hot" or "normal"
    gc:drawThemeImage("window_button_"..state,x,0)
    local y=down and 3 or 2
    if name=="settings" then
      drawWrench(gc,x+2,y,colors["button_"..state.."_text"])
    else
      local icon=name=="fit" and "center" or name=="play" and not w:anyPaused() and "stop" or name
      gc:drawThemeImage("window_"..icon.."_icon",x+2,y)
    end
  end
end
local lines={"单击暂停或继续  双击单看","左右键逐帧  拖动进度条","滚轮缩放  中键平移","右键打开动作与组合","行列和单格尺寸填 0 自动"}
function B.help(w,gc)
  if not w.helpVisible then return end
  local width=0
  for _,s in ipairs(lines) do width=math.max(width,Pixels.width(gc,s)) end
  width=math.min(width+12,gc.width-4)
  if width<20 then return end
  local x=gc.width-width-2
  gc:drawThemeRect("tooltip",x,13,width,#lines*14+10)
  for i,s in ipairs(lines) do
    Pixels.draw(gc,Pixels.trim(gc,s,width-12),x+6,18+(i-1)*14,app.theme.color.tooltip_text)
  end
end
function B.click(w,name)
  if name=="close" then w:close()
  elseif name=="help" then w.helpVisible=true w.helpAt=nil
  elseif name=="settings" then w.controls.show(w)
  elseif name=="play" then w:pause()
  elseif name=="fit" then w:zoomTo(nil) end
end
return B
