-- Pixel coordinates in the preview canvas. Geometry is rebuilt only when
-- the viewport, zoom, page or document metadata changes.
local Grid={}
Grid.__index=Grid
local floor,ceil,min,max=math.floor,math.ceil,math.min,math.max
local function clamp(x,a,b) return min(b,max(a,x)) end

function Grid.new(n,w,h,iw,ih,fontH,opt,page,solo,inset,titleHeight)
  local g=setmetatable({w=w,h=h,iw=iw,ih=ih,n=n,solo=solo},Grid)
  inset=inset or 0
  g.inset=inset
  w,h=max(1,w-2*inset),max(1,h-2*inset)
  local fixedW=not solo and (opt.cellW or 0)>0
  local fixedH=not solo and (opt.cellH or 0)>0
  local cellW=max(iw,opt.cellW or 0)
  local cellH=max(ih,opt.cellH or 0)
  local head=titleHeight or 0
  local available=max(1,h-head)
  local caption=opt.labels and fontH+6 or 0
  local function dims(height)
    if solo then return 1,1 end
    local cols,rows=opt.cols,opt.rows
    if rows==0 and cols==0 then
      cols=clamp(floor(math.sqrt(n*w*cellH/(height*cellW))+.5),1,n)
    end
    local mx,my=max(1,floor(w/36)),max(1,floor(height/(caption+12)))
    if fixedW then mx=max(1,min(mx,floor(w/(cellW+4)))) end
    if fixedH then my=max(1,min(my,floor(height/(cellH+caption+4)))) end
    if opt.rows==0 and opt.cols==0 then cols=max(cols,min(mx,ceil(n/my))) end
    if cols==0 then cols=ceil(n/min(rows,my)) end
    cols=min(cols,mx)
    if rows==0 then rows=ceil(n/cols) end
    return cols,min(rows,my)
  end
  local cols,rows=dims(available)
  g.footer=0
  if not solo and cols*rows<n then
    g.footer=min(fontH+10,floor(available/3))
    cols,rows=dims(available-g.footer)
  end
  g.cols,g.rows=cols,rows
  g.pages=solo and 1 or ceil(n/(cols*rows))
  g.page=clamp(page or 1,1,g.pages)
  g.first=solo or (g.page-1)*cols*rows+1
  g.last=solo or min(n,g.first+cols*rows-1)
  g.cw,g.ch=floor(w/cols),floor((available-g.footer)/rows)
  if fixedW then g.cw=min(g.cw,cellW+4) end
  if fixedH then g.ch=min(g.ch,cellH+caption+4) end
  g.ox,g.oy=inset+floor((w-g.cw*cols)/2),inset+head+floor((available-g.footer-g.ch*rows)/2)
  if titleHeight then
    g.navTop=inset+head
    g.oy=g.oy+g.footer
  end
  if g.ch<caption+10 then caption=0 end
  g.caption=caption
  g.vw,g.vh=max(1,g.cw-4),max(1,g.ch-caption-4)
  -- Logical cell sizes never crop the source. Fit scales the whole
  -- logical viewport when there isn't enough room on screen.
  g.logicalW=fixedW and cellW or max(iw,g.vw)
  g.logicalH=fixedH and cellH or max(ih,g.vh)
  g.ratio=opt.reflect and opt.reflectHeight/100 or 0
  g.gap=opt.reflect and min(opt.gap,max(0,g.vh-2)) or 0
  g.fit=min(max(1,g.vw-(fixedW and 0 or 4))/cellW,max(1,g.vh-g.gap-(fixedH and 0 or 4))/max(cellH,ih*(1+g.ratio)))
  if g.fit>=1 then g.fit=min(64,floor(g.fit)) end
  g.zoom=opt.zoom or g.fit
  g.dw,g.dh=max(1,floor(iw*g.zoom+.5)),max(1,floor(ih*g.zoom+.5))
  g.refHeight=opt.reflect and max(1,floor(g.dh*g.ratio+.5)) or 0
  if opt.reflect and not opt.zoom then g.refHeight=min(g.refHeight,max(0,g.vh-g.dh-g.gap)) end
  g.totalH=g.dh+g.gap+g.refHeight
  g.clip=g.dw>g.vw or g.totalH>g.vh
  g:pan(opt.panX,opt.panY)
  return g
end

function Grid:pan(x,y)
  local left,top=floor((self.vw-self.dw)/2),floor((self.vh-self.totalH)/2)
  self.dx=left<0 and clamp(left+x,self.vw-self.dw,0) or left
  self.dy=top<0 and clamp(top+y,self.vh-self.totalH,0) or top
  self.panX,self.panY=self.dx-left,self.dy-top
end

function Grid:hit(x,y)
  local b=self.inset
  if x<b or y<b or x>=self.w-b or y>=self.h-b then return end
  local nav=self.navTop or (self.h-b-self.footer)
  if self.footer>0 and y>=nav and y<nav+self.footer then
    return nil,x<self.w/2 and -1 or 1
  end
  local c,r=floor((x-self.ox)/self.cw),floor((y-self.oy)/self.ch)
  if c<0 or c>=self.cols or r<0 or r>=self.rows then return end
  local i=self.first+r*self.cols+c
  if i<=self.last then return i end
end

-- Position the same source point under the cursor after changing zoom.
function Grid:anchor(zoom,x,y)
  local ax,ay=self.vw/2,self.vh/2
  if x and y and self:hit(x,y) then
    ax=(x-self.ox)%self.cw-2
    ay=(y-self.oy)%self.ch-2
  end
  local function offset(a,d,v,old,new,extra)
    return floor(a-(a-d)*new/old-floor((v-new-(extra or 0))/2)+.5)
  end
  local newH=max(1,floor(self.ih*zoom+.5))
  return offset(ax,self.dx,self.vw,self.dw,max(1,floor(self.iw*zoom+.5))),
         offset(ay,self.dy,self.vh,self.dh,newH,self.gap+floor(newH*self.ratio+.5))
end
function Grid.step(z,d)
  if d>0 then
    if z<1 then return min(1,max(.01,z*2)) end
    return min(64,floor(z)+1)
  end
  if z<=.01 then return z end
  if z<=1 then return max(.01,z/2) end
  return min(64,ceil(z)-1)
end
return Grid
