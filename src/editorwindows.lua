-- Modeless editor utility windows: entity report and level/section settings.
local W={}
local floor,min,max=math.floor,math.min,math.max
local function clamp(v,a,b) return max(a,min(b,v)) end
W.report={x=24,y=54,w=390,h=420,open=false,scroll=0}
W.level={x=440,y=54,w=340,h=520,open=false,scroll=0}
local function inside(w,x,y) return x>=w.x and x<=w.x+w.w and y>=w.y and y<=w.y+w.h end
local function fit(w)
 local sw,sh=love.graphics.getDimensions()
 w.w=clamp(w.w,240,max(240,sw-12)); w.h=clamp(w.h,180,max(180,sh-12))
 w.x=clamp(w.x,0,max(0,sw-w.w)); w.y=clamp(w.y,32,max(32,sh-w.h))
end
local function frame(w,title)
 fit(w); local g=love.graphics
 g.setColor(.10,.11,.15,.97); g.rectangle("fill",w.x,w.y,w.w,w.h)
 g.setColor(.25,.34,.48); g.rectangle("fill",w.x,w.y,w.w,27)
 g.setColor(1,1,1); g.print(title,w.x+9,w.y+6)
 g.setColor(.55,.58,.66); g.rectangle("line",w.x,w.y,w.w,w.h)
 g.setColor(.22,.23,.29); g.rectangle("fill",w.x+w.w-25,w.y+3,20,20)
 g.setColor(1,1,1); g.print("x",w.x+w.w-19,w.y+5)
end
function W.contains(x,y)
 return (W.report.open and inside(W.report,x,y)) or (W.level.open and inside(W.level,x,y))
end
function W.toggleReport() W.report.open=not W.report.open end
function W.toggleLevel() W.level.open=not W.level.open end
function W.draw(ctx)
 local g=love.graphics
 if W.report.open then
  local w=W.report; frame(w,"Entity Report")
  g.setColor(.7,.75,.85); g.print("Entity                         Name                 Class",w.x+10,w.y+34)
  local rows={}
  for si,sec in ipairs(ctx.level.sections) do
   for _,e in ipairs(sec.ents or {}) do
    local d=ctx.registry[e.id] or {}
    rows[#rows+1]={e=e,section=si,d=d}
   end
  end
  w.rows=rows
  local y=w.y+57; local rowH=25
  g.setScissor(w.x+5,w.y+54,w.w-10,w.h-88)
  for i=max(1,w.scroll+1),min(#rows,w.scroll+floor((w.h-88)/rowH)) do
   local r=rows[i]; local yy=y+(i-w.scroll-1)*rowH
   if i%2==0 then g.setColor(.17,.18,.23); g.rectangle("fill",w.x+6,yy,w.w-12,rowH) end
   local nm=tostring((r.e.p and r.e.p.name) or "—")
   local cl=tostring(r.d.class or r.d.kind or r.d.category or "entity")
   g.setColor(1,1,1); g.print(tostring(r.e.id),w.x+11,yy+5)
   g.printf(nm,w.x+95,yy+5,105,"left")
   g.printf(cl,w.x+207,yy+5,w.w-260,"left")
   g.setColor(.72,.75,.82); g.print("×",w.x+w.w-23,yy+4)
  end
  g.setScissor()
  g.setColor(.75,.78,.85); g.print("Click: select · double-click: properties · ×: remove",w.x+10,w.y+w.h-25)
 end
 if W.level.open then
  local w=W.level; frame(w,ctx.world and "World & Map Settings" or "Level & Section Settings")
  local l,s=ctx.level,ctx.section
  local lines=ctx.world and {
   {"World name",tostring(l.name or "")},
   {"Start node",tostring(l.start_node or "start")},
   {"Player start X",tostring(l.player_x or 4)},
   {"Player start Y",tostring(l.player_y or 4)},
   {"Grid size",tostring(l.grid or 16)},
   {"Wrap X",tostring(l.wrap_x or 0)},
   {"Wrap Y",tostring(l.wrap_y or 0)},
   {"Zoom",tostring(l.zoom or 2)},
   {"Show grid",tostring(l.show_grid or 1)},
   {"Show minimap",tostring(l.show_minimap or 1)},
   {"Width",tostring(s.width or 0).." tiles"},
   {"Height",tostring(s.height or 0).." tiles"},
   {"Music",tostring(s.music or "")},
   {"Background",tostring(s.bg or "")},
   {"Foreground parallax",tostring(s.front_parallax or "")},
  } or {
   {"Level name",tostring(l.name or "")},
   {"Next level",tostring(l.next or "")},
   {"Time",tostring(l.time or "")},
   {"Gameplay rules",tostring(l.rules or "")},
   {"Section",tostring(ctx.sectionIndex).."/"..tostring(#l.sections)},
   {"Width",tostring(s.width or 0).." tiles"},
   {"Height",tostring(s.height or 0).." tiles"},
   {"Music",tostring(s.music or "")},
   {"Background",tostring(s.bg or "")},
   {"Foreground parallax",tostring(s.front_parallax or "")},
   {"Autoscroll X",tostring(s.autoscroll or 0)},
   {"Autoscroll Y",tostring(s.autoscroll_y or 0)},
   {"Free scrolling",tostring(s.free==1 and "On" or "Off")},
  }
  w.lines=lines
  local y=w.y+38
  local function button(label,x,yy,bw)
   g.setColor(.22,.25,.33); g.rectangle("fill",x,yy,bw,25)
   g.setColor(1,1,1); g.printf(label,x+3,yy+6,bw-6,"center")
  end
  button("◀ Section",w.x+10,y,90); button("Section ▶",w.x+106,y,90)
  button("+ Add",w.x+202,y,58); button("− Delete",w.x+264,y,65)
  y=y+37
  g.setColor(1,1,1)
  for i,r in ipairs(lines) do
   local yy=y+(i-1)*25
   if yy+22>w.y+w.h-8 then break end
   g.setColor(.18,.19,.24); g.rectangle("fill",w.x+8,yy,w.w-16,22)
   g.setColor(.82,.84,.9); g.print(r[1],w.x+14,yy+4)
   g.setColor(1,1,1); g.printf(r[2],w.x+125,yy+4,w.w-145,"right")
  end
  g.setColor(.72,.75,.82); g.print("Click a row to edit its value",w.x+10,w.y+w.h-20)
 end
end
function W.mouse(x,y,b,ctx)
 for _,name in ipairs({"report","level"}) do
  local w=W[name]
  if w.open and inside(w,x,y) then
   if b==1 and y<=w.y+27 and x<w.x+w.w-27 then w.drag={x-w.x,y-w.y}; return true end
   if b==1 and x>=w.x+w.w-25 and y<=w.y+27 then w.open=false; return true end
   if name=="report" then
    if y>=w.y+57 and y<w.y+57+floor((w.h-88)/25)*25 then
     local idx=w.scroll+floor((y-(w.y+57))/25)+1
     local r=w.rows and w.rows[idx]
     if r then
      if x>=w.x+w.w-30 then ctx.remove(r.e); w.last=nil
      else
       if w.last==r.e and love.timer.getTime()-(w.lastTime or 0)<.35 then ctx.inspect(r.e)
       else ctx.jump(r.e) end
       w.last,w.lastTime=r.e,love.timer.getTime()
      end
     end
    end
   else
    local yy=w.y+38
    if y>=yy and y<yy+27 then
     if x<w.x+104 then ctx.section(ctx.sectionIndex-1)
     elseif x<w.x+200 then ctx.section(ctx.sectionIndex+1)
     elseif x<w.x+263 then ctx.addSection()
     elseif x<w.x+330 then ctx.deleteSection() end
    else
     local idx=floor((y-(yy+37))/25)+1
     local levelKeys={"name","next","time","rules","_section","width","height","music","bg","front_parallax","autoscroll","autoscroll_y","free"}
     local worldKeys={"name","start_node","player_x","player_y","grid","wrap_x","wrap_y","zoom","show_grid","show_minimap","width","height","music","bg","front_parallax"}
     local key=(ctx.world and worldKeys or levelKeys)[idx]
     if key and yy+37+(idx-1)*25+22<=w.y+w.h-8 then ctx.edit(key) end
    end
   end
   return true
  end
 end
 return false
end
function W.release(x,y,b)
 for _,name in ipairs({"report","level"}) do local w=W[name]; if w.drag then w.drag=nil end end
end
function W.moved(x,y,dx,dy)
 for _,name in ipairs({"report","level"}) do local w=W[name]; if w.drag then w.x=x-w.drag[1]; w.y=y-w.drag[2]; fit(w); return true end end
 return false
end
function W.wheel(y,x,yy)
 for _,name in ipairs({"report","level"}) do local w=W[name]; if w.open and inside(w,x,yy) then
  if name=="report" then w.scroll=max(0,min(max(0,#(w.rows or {})-1),w.scroll-y)) end
  return true
 end end
 return false
end
return W
