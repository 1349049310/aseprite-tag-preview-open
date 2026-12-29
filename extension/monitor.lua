-- The editor owns its frame selection. All compositing here targets detached images.
local Monitor = {}
Monitor.__index = Monitor
local directions = {
  [AniDir.FORWARD]="forward", [AniDir.REVERSE]="reverse",
  [AniDir.PING_PONG]="pingpong", [AniDir.PING_PONG_REVERSE]="pingpong_reverse"
}
local function definitions(sprite)
  local defs, occurrences, frames = {}, {}, sprite.frames
  local function add(name, first, last, direction)
    local id = tostring(first).."/"..last
    occurrences[id] = (occurrences[id] or 0) + 1
    local def = { key=id.."/"..occurrences[id], name=name,
                  direction=direction, frames={}, durations={} }
    for n=first,last do
      local i = n-first+1
      def.frames[i] = n
      def.durations[i] = math.max(1, math.floor(frames[n].duration*1000+0.5))
    end
    defs[#defs+1] = def
  end
  for _,tag in ipairs(sprite.tags) do
    add(tag.name,tag.fromFrame.frameNumber,tag.toFrame.frameNumber,directions[tag.aniDir])
  end
  if #defs==0 then
    add("Timeline",1,#frames,"forward")
    defs[1].fallback=true
  end
  return defs
end

local function same(a,b)
  if #a~=#b then return false end
  for i,x in ipairs(a) do
    local y=b[i]
    if x.key~=y.key or x.name~=y.name or x.direction~=y.direction or x.fallback~=y.fallback then return false end
    for j,v in ipairs(x.durations) do if v~=y.durations[j] then return false end end
  end
  return true
end

-- Capture layer order including nested groups. A visibility notification does
-- not always carry a history change, and a reorder need not select a new layer.
local function readLayers(layers, state, visible, parentVisible)
  for _,l in ipairs(layers) do
    local shown=parentVisible and l.isVisible
    state[#state+1]=table.concat({l.id,shown and 1 or 0,l.opacity or 255,l.blendMode or 0},":")
    if l.isGroup then
      readLayers(l.layers,state,visible,shown)
      state[#state+1]="]"
    elseif shown then
      visible[#visible+1]=l
    end
  end
end

-- Only inspect cels of cached frames when they are requested after an edit.
-- Linked cels share image identity/version. Offset, opacity and z-index are
-- separate properties, so version alone would miss changes to them.
local function fingerprint(layers,n)
  local items={}
  for _,layer in ipairs(layers) do
    local cel=layer:cel(n)
    if cel then
      local im,p=cel.image,cel.position
      items[#items+1]=string.pack("jjjjjjj",layer.id,im.id,im.version,p.x,p.y,cel.opacity,cel.zIndex or 0)
    end
  end
  return table.concat(items)
end

function Monitor.new(Timeline)
  return setmetatable({Timeline=Timeline, listeners={}, renders=0, hits=0, probes=0},Monitor)
end

function Monitor:detach()
  -- A document can disappear between timer ticks. Only use event sources
  -- freshly obtained from live sprites, never a handle to a closed document.
  if self.spriteId and #self.listeners>0 then
    for _,live in ipairs(app.sprites) do
      if live.id==self.spriteId then
        local events=live.events
        for _,listener in ipairs(self.listeners) do events:off(listener) end
        break
      end
    end
  end
  self.listeners={}
  self.sprite,self.spriteId,self.layers,self.layerState=nil,nil,{},nil
  self.defs,self.cache,self.spare,self.count={}, {}, nil, 0
  self.archive,self.archiveBytes,self.archiveCount={},0,0
  self.raw,self.book={},nil
  self.timeline=self.Timeline.new()
  self.generation,self.epoch,self.stamp=0,0,0
  self.dirty,self.checkTags,self.nextScan,self.nextProbe=false,false,0,0
end

function Monitor:bind(sprite,book)
  self:detach()
  if not sprite then return end
  self.book=book
  self.sprite,self.spriteId=sprite,sprite.id
  local function mark()
    self.dirty=true
    self.checkTags=true
  end
  local events=sprite.events
  for _,name in ipairs({"change","layervisibility","layeropacity","layerblendmode"}) do
    local handle=events:on(name,mark)
    self.listeners[#self.listeners+1]=handle
  end
  mark()
  self:refresh(0)
end

function Monitor:compile()
  self.defs=self.book and self.book:compile() or self.raw
  self.hasGroup=self.defs[#self.defs] and self.defs[#self.defs].isGroup
  self.timeline:sync(self.defs)
  self:rates()
end

function Monitor:rates()
  if not self.book then return end
  for _,t in ipairs(self.timeline.tracks) do
    t.rate=self.book.rates and self.book.rates[t.key]
  end
end

function Monitor:refresh(now)
  local s=self.sprite
  if not s then return false end
  local changed=self.dirty
  if self.dirty then
    self.dirty=false
    self.generation=self.generation+1
    local state,visible={},{}
    readLayers(s.layers,state,visible,true)
    local signature=table.concat(state,";")
    if self.width~=s.width or self.height~=s.height or self.mode~=s.colorMode then
      self.cache,self.count,self.spare={},0,nil
      self.archive,self.archiveBytes,self.archiveCount={},0,0
      self.width,self.height,self.mode=s.width,s.height,s.colorMode
      -- Allow up to 25% extra space for reduced previews.
      self.limit=math.max(1,math.min(256,math.floor(32*1024*1024/(s.width*s.height*5))))
    end
    self.layers=visible
    local invalidate=signature~=self.layerState or s.colorMode~=ColorMode.RGB
    for _,layer in ipairs(visible) do if layer.isTilemap then invalidate=true end end
    if invalidate then self.epoch=self.epoch+1 end
    self.layerState=signature
    local count=#s.frames
    if self.frameCount~=count then self.nextScan=0 end
    self.frameCount=count
  end
  if self.checkTags and now>=self.nextScan then
    self.checkTags=false
    self.nextScan=now+0.20
    local defs=definitions(s)
    if not same(defs,self.raw) then
      self.raw=defs
      if self.book then self.book:sync(defs) end
      self:compile()
      changed=true
    end
  end
  return changed
end

function Monitor:render(n,im)
  if im then im:clear() else im=Image(self.width,self.height,ColorMode.RGB) end
  im:drawSprite(self.sprite,n)
  self.renders=self.renders+1
  return im
end

-- Full-size images are expensive for large canvases. Keep a small, bounded
-- LRU of just the evicted thumbnails, with their source validity metadata.
local function dropThumb(self,n)
  local item=self.archive[n]
  if not item then return end
  self.archiveBytes=self.archiveBytes-item.bytes
  self.archiveCount=self.archiveCount-1
  self.archive[n]=nil
end
local function keepThumb(self,n,item)
  if not item.small or item.transient or item.epoch~=self.epoch then return end
  local bytes=item.small.width*item.small.height*4
  local budget=4*1024*1024
  if bytes>budget then return end
  while self.archiveCount>=256 or self.archiveBytes+bytes>budget do
    local oldest
    for k,v in pairs(self.archive) do
      if not oldest or v.used<self.archive[oldest].used then oldest=k end
    end
    dropThumb(self,oldest)
  end
  item.bytes,item.image=bytes,nil
  self.archive[n]=item
  self.archiveCount=self.archiveCount+1
  self.archiveBytes=self.archiveBytes+bytes
end

function Monitor:needsRender(n)
  local item=self.cache[n] or self.archive[n]
  if not item or item.epoch~=self.epoch or item.transient then return true end
  if item.generation==self.generation then return false end
  local key=fingerprint(self.layers,n)
  if item.key==key then
    item.generation=self.generation
    return false
  end
  item.pending,item.checked=key,self.generation
  return true
end

function Monitor:get(n)
  self.stamp=self.stamp+1
  local item=self.cache[n]
  if not item then
    dropThumb(self,n)
    if self.count>=self.limit then
      local oldest
      for k,v in pairs(self.cache) do
        if not oldest or v.used<self.cache[oldest].used then oldest=k end
      end
      item={image=self.cache[oldest].image}
      keepThumb(self,oldest,self.cache[oldest])
      self.cache[oldest]=nil
    else
      item={}
      self.count=self.count+1
    end
    self.cache[n]=item
  end
  item.used=self.stamp
  if item.generation~=self.generation then
    local key=item.checked==self.generation and item.pending or fingerprint(self.layers,n)
    item.pending,item.checked=nil,nil
    if item.epoch~=self.epoch or key~=item.key or item.transient then
      item.image=self:render(n,item.image)
      item.renderId=self.renders
      item.small=nil
      item.transient=nil
    else
      self.hits=self.hits+1
    end
    item.key,item.generation,item.epoch=key,self.generation,self.epoch
  else
    self.hits=self.hits+1
  end
  return item.image
end

-- drawImage converts its entire source image to a UI surface. At a small
-- display scale, keep one nearest-neighbour thumbnail per cached source.
function Monitor:display(n,w,h)
  local old=self.archive[n]
  if old and old.small.width==w and old.small.height==h and not self:needsRender(n) then
    self.stamp=self.stamp+1
    old.used=self.stamp
    self.hits=self.hits+1
    return old.small
  end
  local im=self:get(n)
  if w*h*4>self.width*self.height then return im end
  local entry=self.cache[n]
  local scaled=entry.small
  if not scaled or scaled.width~=w or scaled.height~=h then
    scaled=im:clone()
    scaled:resize(w,h)
    entry.small=scaled
  end
  return scaled
end

-- A pending pencil stroke may be visible to the native compositor before
-- the undo event. Only sample a displayed active frame, never the whole grid.
function Monitor:probe(now,n,first,last)
  if not n or now<self.nextProbe or self.width*self.height>512*512 then return false end
  local item=self.cache[n]
  if not item or item.generation~=self.generation then return false end
  for i=first or 1,last or #self.defs do
    if self.timeline:frame(i)==n then
      self.nextProbe=now+0.033
      local start=os.clock()
      local copy=self:render(n,self.spare)
      self.probes=self.probes+1
      local changed=not copy:isEqual(item.image)
      if changed then
        item.renderId=self.renders
        self.spare,item.image,item.transient,item.small=item.image,copy,true,nil
      else
        self.spare=copy
      end
      self.nextProbe=math.max(self.nextProbe,now+math.min(0.25,(os.clock()-start)*24))
      return changed
    end
  end
  return false
end

return Monitor
