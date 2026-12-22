-- Only decode requested 12 px ideographs. Keep normal theme text for Latin
-- segments and for unsupported codepoints. One glyph can serve every tile.
local P={}
local cache,count={},0
local function glyph(code)
  if code<0x2000 or code>0xffef then return nil end
  local g=cache[code]
  if g==nil then
    if count>=512 then cache,count={},0 end
    local rows=Glyphs(code)
    g=rows and {rows=rows} or false
    cache[code],count=g,count+1
  end
  return g
end
local function raster(g,color)
  local rgba=color.rgbaPixel
  if g[rgba] then return g[rgba] end
  local im=Image(12,12,ColorMode.RGB)
  for y,bits in ipairs(g.rows) do
    for x=0,11 do
      if (bits & (0x800 >> x))~=0 then im:drawPixel(x,y-1,rgba) end
    end
  end
  g[rgba]=im
  return im
end
-- Keep contiguous native text together so kerning and advances stay intact.
local function layout(gc,s,x,y,c)
  if not s:find("[\226-\239]") then
    if c then gc:fillText(s,x,y) return end
    return gc:measureText(s).width
  end
  local start,offset=1,0
  local function native(last)
    if last<start then return end
    local run=s:sub(start,last)
    if c then gc:fillText(run,x+offset,y) end
    offset=offset+gc:measureText(run).width
  end
  for pos,code in utf8.codes(s) do
    local g=glyph(code)
    if g then
      native(pos-1)
      if c then gc:drawImage(raster(g,c),x+offset,y) end
      offset,start=offset+12,pos+3
    end
  end
  native(#s)
  return offset
end
function P.width(gc,s) return layout(gc,s) end
function P.draw(gc,s,x,y,c)
  gc.color=c
  layout(gc,s,x,y,c)
end
function P.trim(gc,name,width)
  if P.width(gc,name)<=width then return name end
  local lo,hi=0,utf8.len(name) or 0
  while lo<hi do
    local mid=math.ceil((lo+hi)/2)
    local part=name:sub(1,utf8.offset(name,mid+1)-1).."..."
    if P.width(gc,part)<=width then lo=mid else hi=mid-1 end
  end
  return lo>0 and name:sub(1,utf8.offset(name,lo+1)-1).."..." or ""
end
return P
