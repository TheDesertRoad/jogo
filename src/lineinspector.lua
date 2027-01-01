-- Floating, modeless collision-line properties window.
-- Uses the shared editor window skin configured in assets/editor/window_style.txt.
local I={}
local O=require("src.options")
local floor,min,max,abs=math.floor,math.min,math.max,math.abs
local STYLE="assets/editor/window_style.txt"
local skin={ready=false,colors={},images={}}
local DEFAULT={window={0.16,0.16,0.20},title={0.20,0.35,0.60},panel={0.22,0.22,0.27},field={0.08,0.08,0.11},header={0.30,0.32,0.42},button={0.25,0.25,0.32},button_active={0.75,0.52,0.10},text={1,1,1},border={0.48,0.50,0.58}}
local function loadSkin()
 local data=""
 local source=love.filesystem.getSource and love.filesystem.getSource() or nil
 if source then local f=io.open(source.."/"..STYLE,"r"); if f then data=f:read("*a") or ""; f:close() end end
 if data=="" then local ok,v=pcall(love.filesystem.read,STYLE); if ok and type(v)=="string" then data=v end end
 local section,values="",{}
 for line in (data.."\n"):gmatch("(.-)\n") do
  local heading=line:match("^%s*%[([^%]]+)%]")
  if heading then section=heading else local k,v=line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$"); if k then values[section.."."..k]=v end end
 end
 skin.colors={}
 for key,default in pairs(DEFAULT) do
  local a={}; for n in tostring(values["colors."..key] or ""):gmatch("[%d%.]+") do a[#a+1]=tonumber(n) end
  if #a>=3 then for n=1,3 do a[n]=max(0,min(1,a[n])) end; skin.colors[key]=a else skin.colors[key]=default end
 end
 skin.images={}
 for _,key in ipairs({"window","title","panel","field","header","button","button_active"}) do
  local path=values["sprites."..key] or ""
  if path~="" then local ok,img=pcall(love.graphics.newImage,path); if ok then skin.images[key]=img end end
 end
 skin.ready=true
end
local function rect(g,key,x,y,w,h)
 if not skin.ready then loadSkin() end
 local img=skin.images[key]
 if img then g.setColor(1,1,1); g.draw(img,x,y,0,w/img:getWidth(),h/img:getHeight())
 else g.setColor(skin.colors[key] or skin.colors.panel); g.rectangle("fill",x,y,w,h) end
end
function I.refresh() skin.ready=false; loadSkin() end
local function box()
 local sw,sh=love.graphics.getDimensions()
 local w,h=min(I.w or 360,max(1,sw-8)),min(I.h or 440,max(1,sh-8))
 return max(4,min(sw-w-4,floor((sw-w)/2)+(I.dx or 0))),max(4,min(sh-h-4,floor((sh-h)/2)+(I.dy or 0))),w,h
end
local function fields(line)
 local p=line.props or {}; line.props=p
 return {
  {"Collision mode","collision","cycle",{"auto","floor","roof","wall","both","all"},"auto"},
  {"Axis lock","axis","cycle",{"free","x","y"},"free"},
  {"Solid collision","solid","bool",nil,1},
  {"Enabled","enabled","bool",nil,1},
  {"One-way floor","one_way","bool",nil,1},
  {"Slope gravity","slope_gravity","bool",nil,1},
  {"Ice behavior","ice","bool",nil,0},
  {"Show in game","visible","bool",nil,1},
  {"Conveyor speed","conveyor","number",nil,0},
  {"Friction","friction","number",nil,1},
  {"Acceleration","accel","number",nil,1},
  {"Contact damage","damage","number",nil,0},
  {"Bounce force","bounce","number",nil,0},
  {"Thickness","thickness","number",nil,2},
  {"Color (R,G,B)","color","text",nil,"255,190,72"},
  {"Alpha","alpha","number",nil,1},
  {"X1","x1","coordinate",nil,line.x1},
  {"Y1","y1","coordinate",nil,line.y1},
  {"X2","x2","coordinate",nil,line.x2},
  {"Y2","y2","coordinate",nil,line.y2},
  {"Delete line","__delete","action",nil,"Remove"},
 }
end
function I.open(line,callbacks)
 I.line=line; I.callbacks=callbacks or {}; I.scroll=0; I.input=nil; I.focus=true
 if not I.w then I.w,I.h=360,440 end
end
function I.close() I.line,I.input,I.drag,I.resize=nil,nil,nil,nil; I.focus=false end
function I.active() return I.line~=nil end
function I.wantsKeys() return I.input~=nil end
local function startInput(row)
 local line=I.line; local value
 if row[2]:match("^x[12]$") or row[2]:match("^y[12]$") then value=line[row[2]] else value=line.props[row[2]] end
 I.input={key=row[2],kind=row[3],text=tostring(value==nil and row[5] or value),label=row[1]}
end
local function apply(key,kind,value)
 local line=I.line; if not line then return end
 if I.callbacks.snap then I.callbacks.snap() end
 if kind=="coordinate" then
  line[key]=tonumber(value) or line[key]
  local axis=tostring(line.props.axis or "free")
  if axis=="x" then if key=="y1" then line.y2=line.y1 elseif key=="y2" then line.y1=line.y2 end
  elseif axis=="y" then if key=="x1" then line.x2=line.x1 elseif key=="x2" then line.x1=line.x2 end end
 elseif kind=="text" then line.props[key]=value:gsub("[\r\n;]","")
 else line.props[key]=tonumber(value) or value end
end
local function cycleValue(row)
 local p=I.line.props; local key,values,default=row[2],row[4],row[5]
 local current=tostring(p[key] or default)
 local index=1; for i,v in ipairs(values) do if v==current then index=i; break end end
 local nextValue=values[index%#values+1]
 if I.callbacks.snap then I.callbacks.snap() end
 p[key]=nextValue
 if key=="axis" then
  if nextValue=="x" then
   I.line.y2=I.line.y1
   if p.collision=="wall" then p.collision="auto" end
  elseif nextValue=="y" then
   I.line.x2=I.line.x1
   if p.collision==nil or p.collision=="floor" or p.collision=="roof" or p.collision=="both" then p.collision="auto" end
  end
 elseif key=="collision" then
  if nextValue=="wall" then
   -- Wall collision is an X-axis blocker, so keep its geometry vertical.
   I.line.x2=I.line.x1; p.axis="y"
  elseif (nextValue=="floor" or nextValue=="roof" or nextValue=="both") and abs(I.line.x2-I.line.x1)<=0.001 then
   -- Floor/ceiling surfaces need horizontal extent.
   I.line.y2=I.line.y1; p.axis="x"
  end
 end
end
local function toggle(row)
 local p=I.line.props; local key,default=row[2],row[5]
 if I.callbacks.snap then I.callbacks.snap() end
 local current=tonumber(p[key]); if current==nil then current=tonumber(default) or 0 end
 p[key]=(current==0) and 1 or 0
 if key=="ice" then
  if p.ice==1 then
   if tonumber(p.friction)==nil or tonumber(p.friction)==1 then p.friction=0.18 end
   if tonumber(p.accel)==nil or tonumber(p.accel)==1 then p.accel=0.72 end
  else
   if tonumber(p.friction)==0.18 then p.friction=1 end
   if tonumber(p.accel)==0.72 then p.accel=1 end
  end
 end
end
local function layout()
 local x,y,w,h=box(); local rows={}; local list=fields(I.line)
 local rowH=21; local visible=max(1,floor((h-74)/rowH)); I.max=max(0,#list-visible); I.scroll=max(0,min(I.scroll or 0,I.max))
 for i=I.scroll+1,min(#list,I.scroll+visible) do
  local row=list[i]; local yy=y+52+(i-I.scroll-1)*rowH
  rows[#rows+1]={x+8,yy,w-16,rowH-2,text=row[1],value=row,fn=function()
   if row[3]=="cycle" then cycleValue(row)
   elseif row[3]=="bool" then toggle(row)
   elseif row[3]=="action" then if I.callbacks.delete then I.callbacks.delete(I.line) end
   else startInput(row) end
  end}
 end
 return rows
end
local function hit(mx,my,r) return mx>=r[1] and my>=r[2] and mx<r[1]+r[3] and my<r[2]+r[4] end
function I.contains(mx,my)
 if not I.line then return false end
 if I.input then return true end
 local x,y,w,h=box(); return mx>=x and mx<x+w and my>=y and my<y+h
end
function I.mouse(mx,my,b)
 if not I.line then return false end
 if I.input then return true end
 local x,y,w,h=box()
 if mx<x or mx>=x+w or my<y or my>=y+h then return false end
 if b~=1 then return true end
 I.focus=true
 if mx>=x+w-18 and my>=y+h-18 then I.resize={mx,my,w,h}; return true end
 if my<y+26 then
  if mx>=x+w-28 then I.close()
  else I.drag={mx-(I.dx or 0),my-(I.dy or 0)} end
  return true
 end
 for _,row in ipairs(layout()) do if hit(mx,my,row) then row.fn(); return true end end
 return true
end
function I.wheel(y) I.scroll=max(0,min(I.max or 0,(I.scroll or 0)-y)); return true end
local function uiConfirm(k)
	return O.matches("ui_confirm",k) or (k=="kpenter" and O.get("ui_confirm")=="return")
end

function I.key(k)
	local q=I.input

	if q then
		if uiConfirm(k) then
			apply(q.key,q.kind,q.text)
			I.input=nil
		elseif O.matches("ui_cancel",k) then
			I.input=nil
		elseif O.matches("ui_backspace",k) then
			q.text=q.text:sub(1,-2)
		end
	elseif O.matches("ui_cancel",k) and I.focus then
		I.close()
	end
end
function I.text(t) if I.input then I.input.text=I.input.text..t end end
local function valueText(row)
 local line=I.line; local key,kind,default=row[2],row[3],row[5]
 local v
 if kind=="coordinate" then v=line[key] else v=line.props[key] end
 if v==nil then v=default end
 if kind=="bool" then return tonumber(v)==1 and "[x]" or "[ ]" end
 return tostring(v)
end
function I.draw()
 if not I.line then return end
 local g=love.graphics; local sw,sh=g.getDimensions()
 if I.resize then
  if love.mouse.isDown(1) then local mx,my=love.mouse.getPosition(); I.w=max(260,min(sw-8,I.resize[3]+mx-I.resize[1])); I.h=max(190,min(sh-8,I.resize[4]+my-I.resize[2])) else I.resize=nil end
 end
 if I.drag then
  if love.mouse.isDown(1) then local mx,my=love.mouse.getPosition(); I.dx,I.dy=mx-I.drag[1],my-I.drag[2] else I.drag=nil end
 end
 local x,y,w,h=box(); if not skin.ready then loadSkin() end
 rect(g,"window",x,y,w,h); g.setColor(skin.colors.border); g.rectangle("line",x,y,w,h)
 rect(g,"title",x,y,w,24); g.setColor(skin.colors.text)
 g.setScissor(x+6,y+2,max(1,w-38),20); g.print("Collision Line Properties",x+8,y+5); g.setScissor()
 rect(g,"button",x+w-28,y+2,22,20); g.setColor(skin.colors.text); g.print("×",x+w-20,y+4)
 g.setColor(skin.colors.border); g.rectangle("fill",x+w-13,y+h-13,8,8)
 local rows=layout(); g.setScissor(x+2,y+27,max(1,w-4),max(1,h-30))
 for _,r in ipairs(rows) do
  rect(g,"panel",r[1],r[2],r[3],r[4]); rect(g,"field",r[1]+r[3]*0.49,r[2]+1,r[3]*0.51,r[4]-2)
  g.setColor(skin.colors.text); g.setScissor(r[1]+2,r[2],r[3]*0.46,r[4]); g.print(r.text,r[1]+4,r[2]+3)
  g.setScissor(r[1]+r[3]*0.50,r[2],r[3]*0.49,r[4]); g.print(valueText(r.value),r[1]+r[3]*0.50+4,r[2]+3)
  g.setScissor(x+2,y+27,max(1,w-4),max(1,h-30))
 end
 g.setScissor()
 if I.input then
  rect(g,"panel",x+8,y+h/2-30,max(1,w-16),60); g.setColor(skin.colors.text)
  g.setScissor(x+14,y+h/2-27,max(1,w-28),54); g.print(I.input.label.." (Enter/Esc)",x+16,y+h/2-22); g.print(I.input.text.."_",x+16,y+h/2+2); g.setScissor()
 end
end
return I
