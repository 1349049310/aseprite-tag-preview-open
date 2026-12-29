-- Aseprite.exe --noinapp -b --script tests/grid_spec.lua
local path = "extension/grid.lua"
if app and not app.fs.isFile(path) then path = "../extension/grid.lua" end
local Grid = dofile(path)
local checks = 0
local function eq(actual, expected, label)
  assert(actual == expected, ("%s: expected %s, got %s")
    :format(label, tostring(expected), tostring(actual)))
  checks = checks + 1
end
local function settings(cols, rows, zoom, labels)
  return { cols = cols or 0, rows = rows or 0, zoom = zoom,
           labels = labels ~= false, panX = 0, panY = 0 }
end
local function cell(g, index)
  local slot = index - g.first
  return g.ox + slot % g.cols * g.cw, g.oy + math.floor(slot / g.cols) * g.ch
end

local auto = Grid.new(6, 400, 300, 32, 32, 10, settings())
eq(auto.cols, 3, "automatic columns")
eq(auto.rows, 2, "automatic rows")
eq(auto.pages, 1, "six visible tags")
eq(auto.footer, 0, "single page has no footer")
eq(auto.caption, 16, "label space")
eq(auto.zoom, 3, "auto-fit enlargement uses an integer factor")
eq(auto.dw, 96, "pixel-aligned width")
eq(auto.dh, 96, "pixel-aligned height")
eq(auto.clip, false, "fit stays inside each cell")
local wide = Grid.new(6, 400, 300, 128, 32, 10, settings())
local tall = Grid.new(6, 400, 300, 32, 128, 10, settings())
eq(wide.cols < tall.cols, true, "source aspect ratio affects automatic layout")

local function manual(cols, rows)
  return Grid.new(13, 365, 237, 64, 64, 10, settings(cols, rows))
end
eq(manual(4, 0).rows, 4, "derive rows from columns")
eq(manual(0, 3).cols, 5, "derive columns from rows")
local function pages(page, solo)
  return Grid.new(13, 365, 237, 64, 64, 10, settings(3, 2), page, solo)
end
local p = pages(2)
eq(p.cols, 3, "manual columns")
eq(p.rows, 2, "manual rows")
eq(p.pages, 3, "manual capacity")
eq(p.first, 7, "second page start")
eq(p.last, 12, "second page end")
eq(pages(-3).page, 1, "clamp low page")
local last = pages(99)
eq(last.page, 3, "clamp high page")
eq(last.first, 13, "partial page start")
eq(last.last, 13, "partial page end")
eq(last:hit(cell(last, 14)), nil, "unused slot")
local resized = Grid.new(13, 600, 480, 64, 64, 10, settings(), last.page)
eq(resized.page, 1, "resize clamps the old page when all tags fit")
eq(resized.last, 13, "resize keeps final tag reachable")
eq(resized.footer, 0, "resize reclaims footer")
eq(p:hit(p.ox - 1, p.oy), nil, "left margin")
eq(p:hit(p.ox + p.cw, p.oy), 8, "cell left edge")
eq(p:hit(p.ox + p.cw - 1, p.oy + p.ch - 1), 7, "inclusive bottom-right pixel")
eq(p:hit(p.ox, p.oy + p.ch), 10, "row boundary")
local selected, arrow = p:hit(0, p.h - p.footer)
eq(selected, nil, "footer does not select a tag")
eq(arrow, -1, "previous page")
eq(select(2, p:hit(p.w - 1, p.h - 1)), 1, "next page")
local solo = pages(3, 9)
eq(solo.cols * solo.rows, 1, "solo cell")
eq(solo:hit(10, 10), 9, "solo source index")
eq(solo.footer, 0, "solo hides footer")
eq(solo.page, 1, "solo ignores previous page")

-- Zoom is integer-stepped above 100%, doubled/halved below it.
eq(Grid.step(0.01, -1), 0.01, "zoom lower bound")
eq(Grid.step(0.375, 1), 0.75, "fractional zoom in")
eq(Grid.step(0.75, 1), 1, "land on native scale")
eq(Grid.step(1, -1), 0.5, "zoom out below native scale")
eq(Grid.step(1, 1), 2, "integer enlargement")
eq(Grid.step(3.25, -1), 3, "decrease fractional enlargement")
eq(Grid.step(3.25, 1), 4, "increase fractional enlargement")
eq(Grid.step(64, 1), 64, "zoom upper bound")
local tiny = Grid.new(1, 400, 300, 1, 1, 10, settings())
eq(tiny.fit, 64, "cap auto-fit enlargement on a one-pixel sprite")
eq(Grid.step(tiny.fit, 1), tiny.fit, "zoom in cannot shrink a tiny sprite")
local large = Grid.new(1, 60, 45, 4096, 4096, 10, settings())
eq(large.fit < 0.01 and not large.clip, true, "large sprite fits below one percent")
eq(Grid.step(large.fit, 1) >= 0.01, true, "raise a very small fit to next manual zoom")
eq(Grid.step(large.fit, -1), large.fit, "zoom out cannot enlarge an already tiny fit")

local function zoomed(zoom, x, y)
  local opt = settings(2, 1, zoom, false)
  opt.panX, opt.panY = x or 0, y or 0
  return Grid.new(2, 408, 232, 128, 128, 10, opt)
end
local g = zoomed(2, 13, -9)
eq(g.caption, 0, "hidden labels free vertical space")
eq(g.clip, true, "enlarged image clipped")
local sx, sy = cell(g, 2)
local ax, ay = 75, 117
local x, y = sx + 2 + ax, sy + 2 + ay
eq(g:hit(x, y), 2, "cursor over second cell")
local nx, ny = g:anchor(3.5, x, y)
local z = zoomed(3.5, nx, ny)
-- Reproject the old source point into the new view, allowing half a pixel
-- for integer rounding, independently of how the anchor offsets were found.
eq(math.abs(z.dx + (ax - g.dx) * z.dw / g.dw - ax) <= 0.5, true, "cursor anchor x")
eq(math.abs(z.dy + (ay - g.dy) * z.dh / g.dh - ay) <= 0.5, true, "cursor anchor y")
local center = zoomed(4, g:anchor(4))
eq(center.panX, g.panX * 2, "keyboard zoom anchored at horizontal center")
eq(center.panY, g.panY * 2, "keyboard zoom anchored at vertical center")
local outside = zoomed(4, g:anchor(4, 500, 10))
eq(outside.panX, center.panX, "outside cursor uses horizontal center")
eq(outside.panY, center.panY, "outside cursor uses vertical center")
g:pan(-10000, 10000)
eq(g.dx, g.vw - g.dw, "drag to right edge")
eq(g.dy, 0, "drag to top edge")
g:pan(10000, -10000)
eq(g.dx, 0, "drag to left edge")
eq(g.dy, g.vh - g.dh, "drag to bottom edge")
local fits = zoomed(1, 300, -200)
eq(fits.panX, 0, "no horizontal drift when image fits")
eq(fits.panY, 0, "no vertical drift when image fits")
local strip = Grid.new(1, 160, 180, 320, 20, 10, settings(0, 0, 1))
strip:pan(700, 500)
eq(strip.dx, 0, "wide strip can pan horizontally")
eq(strip.panY, 0, "wide strip stays vertically centered")

-- Every tag occurs exactly once and can be reached via its cell center,
-- even if the requested row/column counts exceed the visible capacity.
local cases = {
  { 1, 60, 45, 256, 1, 10, settings() },
  { 19, 60, 45, 1, 512, 18, settings(20, 20) },
  { 25, 61, 48, 300, 200, 10, settings(0, 10) },
  { 27, 67, 701, 127, 64, 10, settings(5, 0) },
  { 31, 991, 45, 64, 63, 10, settings(0, 0, nil, false) },
  { 45, 239, 133, 257, 333, 10, settings() },
  { 80, 327, 219, 512, 512, 10, settings(7, 4) }
}
for k, case in ipairs(cases) do
  local n, w, h, iw, ih, font, opt = table.unpack(case)
  local nextIndex, page = 1, 1
  repeat
    local v = Grid.new(n, w, h, iw, ih, font, opt, page)
    eq(v.first, nextIndex, "case " .. k .. " consecutive pages")
    eq(v.cols >= 1 and v.rows >= 1 and v.last >= v.first, true, "nonempty page")
    eq(v.footer > 0, v.pages > 1, "pagination only when needed")
    eq(v.vw > 0 and v.vh > 0 and v.dw > 0 and v.dh > 0, true, "positive dimensions")
    eq(v.clip, false, "auto-fit avoids clipping")
    for index = v.first, v.last do
      local left, top = cell(v, index)
      eq(left >= 0 and left + v.cw <= w, true, "within canvas width")
      eq(top >= 0 and top + v.ch <= h - v.footer, true, "within canvas height")
      eq(v:hit(left + math.floor(v.cw / 2), top + math.floor(v.ch / 2)), index, "hit cell")
    end
    nextIndex, page = v.last + 1, page + 1
  until page > v.pages
  eq(nextIndex, n + 1, "all tags reachable")
end

-- A page footer should never create its own need for another page.
local tight = Grid.new(2, 72, 45, 64, 32, 10, settings())
eq(tight.pages, 1, "two narrow cells still fit")
eq(tight.footer, 0, "no single-page navigation")
local compact = Grid.new(7, 108, 100, 64, 32, 10, settings())
eq(compact.pages, 1, "automatic grid can fit seven cells in three rows")
for _, point in ipairs({ { -1, p.h - 1 }, { p.w, p.h - 1 }, { 0, p.h }, { 0, -1 } }) do
  local tag, direction = p:hit(point[1], point[2])
  eq(tag, nil, "outside-canvas click has no tag")
  eq(direction, nil, "outside-canvas click has no navigation")
end
for _,head in ipairs({11,0}) do
  local o=settings(2,2)
  local bordered=Grid.new(9,400,313,64,64,10,o,1,nil,3,head)
  eq(bordered.navTop,head+3,"pagination inside frame")
  eq(select(2,bordered:hit(2,bordered.navTop)),nil,"frame ignores navigation")
  eq(select(2,bordered:hit(397,bordered.navTop)),nil,"right frame ignores navigation")
  eq(bordered.ox>=3 and bordered.oy>=3,true,"top left inset")
  eq(bordered.ox+2*bordered.cw<=397 and bordered.oy+2*bordered.ch<=310,true,"bottom right inset")
  eq(bordered:hit(cell(bordered,4)),4,"bordered cell hit")
end
print(("grid_spec PASS (%d checks)"):format(checks))
