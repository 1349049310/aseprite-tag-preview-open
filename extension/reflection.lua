-- A separate, bounded cache. Source images may be reused by the frame LRU.
local R={}
local floor,max,min=math.floor,math.max,math.min
local function round(v) return floor(v+.5) end
function R.make(im,near,far)
  local h,w=im.height,im.width
  local box=im:shrinkBounds()
  if box.width==0 or box.height==0 then return {} end
  local bottom=box.y+box.height
  local source=im
  if box.width*box.height>16384 then
    local scale=128/math.sqrt(box.width*box.height)
    source=Image(im,box)
    source:resize(max(1,round(box.width*scale)),max(1,round(box.height*scale)))
  end
  local rect=source==im and box or Rectangle(0,0,source.width,source.height)
  local copy=Image(rect.width,rect.height,ColorMode.RGB)
  local pc=app.pixelColor
  for it in source:pixels(rect) do
    local value=it()
    local a=pc.rgbaA(value)
    if a>0 then
      local y=rect.y+rect.height-1-it.y
      local opacity=near+(far-near)*y/max(1,rect.height-1)
      copy:drawPixel(it.x-rect.x,y,(value & 0xffffff) | (round(a*opacity/100)<<24))
    end
  end
  return {image=copy,left=box.x/w,width=box.width/w,bottom=bottom/h,height=box.height/h}
end
function R.get(w,n,im)
  local o=w.opt
  local cache=w.reflections
  local r=cache and cache[n]
  local item=w.model and (w.model.cache[n] or w.model.archive[n])
  local stamp=item and item.renderId
  if r and r.stamp==stamp and r.id==im.id and r.version==im.version and r.near==o.near and r.far==o.far then return r end
  if not cache or cache.size>=64 then cache={size=0} w.reflections=cache end
  r=R.make(im,o.near,o.far)
  r.stamp=stamp
  r.id,r.version,r.near,r.far=im.id,im.version,o.near,o.far
  if not cache[n] then cache.size=cache.size+1 end
  cache[n]=r
  return r
end
function R.draw(w,gc,n,im,x,y,g)
  local r=R.get(w,n,im)
  local img=r.image
  if not img then return end
  local left=x+round(r.left*g.dw)
  local top=y+round(r.bottom*g.dh)+g.gap
  local width=max(1,round((r.left+r.width)*g.dw)-round(r.left*g.dw))
  local height=max(1,round(r.height*g.refHeight))
  gc:drawImage(img,0,0,img.width,img.height,left,top,width,height)
end
return R
