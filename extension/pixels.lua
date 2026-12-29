-- Five-bit rows, thickened by one pixel when decoded. Keep descenders.
local latin={}
local function alphabet(chars,data)
  local i=1
  for hex in data:gmatch("%x+") do
    local rows={0,0}
    for j=1,#hex,2 do
      local v=tonumber(hex:sub(j,j+1),16)
      rows[#rows+1]=(v<<7)|(v<<6)
    end
    latin[chars:byte(i)]={rows=rows,width=7}
    i=i+1
  end
  assert(i==#chars+1)
end
alphabet("ABCDEFGHIJKLMNOPQRSTUVWXYZ",[[
0e11111f111111 1e11111e11111e 0f10101010100f 1e11111111111e 1f10101e10101f
1f10101e101010 0f10101711110f 1111111f111111 1f04040404041f 0702020212120c
11121418141211 1010101010101f 111b1515111111 11191513111111 0e11111111110e
1e11111e101010 0e11111115120d 1e11111e141211 0f10100e01011e 1f040404040404
1111111111110e 11111111110a04 1111111515150a 11110a040a1111 11110a04040404 1f01020408101f
]])
alphabet("abcdefghijklmnopqrstuvwxyz",[[
00000e010f110f 10101e1111111e 00000f1010100f 01010f1111110f 00000e111f100e
0609081c080808 00000f1111110f010e 10101e11111111 04000c0404040e 02000602020202120c
10101214181412 0c04040404040e 00001a15151515 00001e11111111 00000e1111110e
00001e1111111e1010 00000f1111110f0101 00001619101010 00000f100e011e 08081e08080906
0000111111110f 00001111110a04 0000111115150a 0000110a040a11 0000111111110f010e 00001f0204081f
]])
alphabet("0123456789_-+/[]?",[[
0e11131519110e 040c040404040e 0e11010204081f 1e01010e01011e 02060a121f0202
1f10101e01011e 0e10101e11110e 1f010204080808 0e11110e11110e 0e11110f01010e
0000000000001f 0000001f000000 0004041f040400 01010204081010 0e08080808080e 0e02020202020e 0e110102040004
]])
latin[46]={width=3,rows={0,0,0,0,0,0,0,3072,3072}}
latin[32]={width=4}
local P={}
local cache,count={},0
local function glyph(code)
  if code<128 then return latin[code] end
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
  local im=Image(g.width or 12,12,ColorMode.RGB)
  for y,bits in ipairs(g.rows) do
    for x=0,im.width-1 do
      if (bits & (0x800 >> x))~=0 then im:drawPixel(x,y-1,rgba) end
    end
  end
  g[rgba]=im
  return im
end
-- Keep contiguous native text together so kerning and advances stay intact.
local function layout(gc,s,x,y,c)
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
      if c and g.rows then gc:drawImage(raster(g,c),x+offset,y) end
      offset,start=offset+(g.width or 12),pos+(code<128 and 1 or 3)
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
