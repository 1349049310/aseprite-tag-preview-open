-- Only included by build.ps1 -TestProfile. The installable package contains
-- neither these synthetic documents nor the benchmark commands.
local function fixture(size,slots,depth)
  local s=Sprite(size,size,ColorMode.RGB)
  local specs={{"Ink",1,100},{"Idle",6,200},{"Walk",8,100},{"Attack",12,50},
               {"Jump",5,80},{"Turn",7,120},{"Run",4,63},{"Float",6,111},
               {"Slide",5,77},{"Fall",3,95},{"Push",4,86},{"Rest",5,150}}
  local defs={}
  app.transaction(function()
    local total=0
    for i=1,slots do
      local a=specs[i]
      defs[i]={name=a[1],first=total+1,count=a[2],duration=a[3]}
      total=total+a[2]
    end
    for n=2,total do s:newEmptyFrame() end
    local layers={s.layers[1]}
    for j=2,depth do layers[j]=s:newLayer() end
    local pc=app.pixelColor.rgba
    for i,a in ipairs(defs) do
      s:newTag(a.first,a.first+a.count-1).name=a.name
      for f=0,a.count-1 do
        local n=a.first+f
        s.frames[n].duration=a.duration/1000
        for j,l in ipairs(layers) do
          local im=Image(size,size,ColorMode.RGB)
          if j==1 then
            im:clear(pc(34+5*i,54,83+4*i,255))
          elseif j<depth then
            im:clear(pc(20+7*j,42+8*j,65+8*j,30))
            local y=math.floor(size*(0.07+j*0.08))
            im:clear(Rectangle(3,y,size-6,1),pc(100,159,174,90))
          else
            local b=math.max(1,math.floor(size/32))
            local cx=math.floor(size/2+math.sin(f/a.count*6.283)*size*0.18)
            local cy=math.floor(size/2-math.cos(f/a.count*6.283)*size*0.14)
            im:clear(Rectangle(cx-6*b,cy-5*b,12*b,10*b),pc(15,24,42,255))
            im:clear(Rectangle(cx-5*b,cy-4*b,10*b,8*b),pc(248-5*i,160+6*i,65+11*i,255))
            im:clear(Rectangle(cx-3*b,cy-2*b,2*b,3*b),pc(22,35,50,255))
            im:clear(Rectangle(cx+2*b,cy-2*b,2*b,3*b),pc(22,35,50,255))
            im:clear(Rectangle(cx+2*b,cy-2*b,b,b),pc(229,255,242,255))
            im:clear(Rectangle(cx-3*b,cy-2*b,b,b),pc(225,255,255,255))
            im:clear(Rectangle(cx-4*b,cy+5*b,3*b,2*b),pc(239,181,85,255))
            im:clear(Rectangle(cx+2*b,cy+5*b,3*b,2*b),pc(239,181,85,255))
          end
          if l:cel(n) then l:cel(n).image=im else s:newCel(l,n,im) end
        end
      end
    end
    app.layer=layers[depth]
    app.frame=s.frames[1]
  end)
  -- Verify that successive frames actually differ before timing the preview.
  local top=s.layers[#s.layers]
  for _,d in ipairs(defs) do
    if d.count>1 then
      assert(not top:cel(d.first).image:isEqual(top:cel(d.first+1).image),d.name.." is static")
    end
  end
  return s,defs
end
return fixture
