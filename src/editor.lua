local Pick=require("src.picker")
local Tileset=require("src.tileset")
local AssetEditor=require("src.asseteditor")
local R,V,F,I=require("src.res"),require("src.level"),require("src.fx"),require("src.inspector")
local World=require("src.world")
local O=require("src.options")
local LineInspector=require("src.lineinspector")
local EditorWindows=require("src.editorwindows")
local E={name="1",sec=1,camx=0,camy=0,page=0,zoom=2,gsize=16,tool="Paint",kind="Tiles",cat={},closed={},undo={},redo={},msg="",side=0,map=true,fx=false}
local function data() return E.world and World or V end
local L,S
local palettePicked
local preview
local floor,max,min,abs=math.floor,math.max,math.min,math.abs
local BAR={"Paint","Erase","Box","Fill","Select","Copy","Line","Undo","Redo","Save","Test","Levels","Level","Grid","Zoom-","Zoom+","Fg","FX","Help","Tileset","Assets","Reload"}
local TOOLS={"Paint","Erase","Box","Fill","Select","Copy","Line"}
local HELP={
"1-7 tools: Paint, Erase, Box, Fill, Select, Copy, Line    right mouse erases",
"Middle click: pick the tile/object under the cursor",
"Tiles / Objects palettes: movable windows. Search includes every registered definition.",
"Palette: right-click removes an entry from a tab only; drag entries between groups.",
"Floating windows are modeless: clicks outside them continue editing the level.",
"Arrows or Space+drag: scroll (Shift faster)    Ctrl+wheel / Zoom: zoom",
"Ctrl+S save   Ctrl+Z undo   Ctrl+Y redo   Del delete selection",
"Copy tool: drag an area, Ctrl+V, click to stamp (Esc/right cancels)",
"Select: drag to move; drag the green corner to resize a trigger. Select collision lines to edit them.",
"Line tool: click-drag to create floor, roof, wall or all-axis collision. Shift locks to horizontal/vertical. Select a line for its floating properties window.",
"F1 save and test    F test from the cursor    P set start point",
"G grid   M minimap   V preview lights/weather/water   T path name",
"B (Fg button): paint FAKE WALLS in front of the player",
"Tileset: edit tile materials and flags. Assets: create/edit NPCs, players, particles, rules, backgrounds, materials and water.",
"Reload: rescan every asset folder and register added, changed or removed definitions. F5 does the same.",
"Entity Report: inspect every placed entity, teleport, remove, or double-click for properties",
"Section Settings: Front Parallax selects a TXT stack from assets/parallax.",
"F3 new level   PageUp/PageDown previous/next level   Esc level list",
}
local W,BOTTOM=0,110
function E.open(name,kind)
	E.world=(kind=="world" or (kind==nil and E.world)) or false
	E.name=name or E.name
	local D=data()
	L=D.load(E.name)
	S,E.sec,E.camx,E.camy,E.undo,E.redo,E.sel,E.input=L.sections[1],1,0,0,{},{},nil,nil
	E.selLine,E.lineDraft,E.lineDragging=nil,nil,nil
	E.paste,E.box,E.drag,E.moving,E.sizing,E.resizing,E.dirty,E.leaving,E.msg=nil,nil,nil,nil,nil,nil,false,false,""
	if E.world then E.zoom=max(1,min(8,tonumber(L.zoom) or E.zoom)); E.gsize=tonumber(L.grid) or 16; E.map=tonumber(L.show_minimap or 1)~=0 end
	E.camy=max(0,S.height*16-(love.graphics.getHeight()-BOTTOM-32)/E.zoom)
	I.close()
	LineInspector.close()
	Pick.setup(R,palettePicked)
	R.song(nil)
end
palettePicked=function(kind,id)
	E.kind,E.page,E.search=kind,0,nil
	local d=(kind=="Tiles" and R.tiles or R.npcs)[id]
	if d then E.cat[kind]=tostring(d.category or d.kind or d.set or "Misc.") end
	Pick.setSelected(kind,id)
	if kind=="Tiles" then E.tile=id else E.npc=id end
	if E.tool=="Select" or E.tool=="Erase" or E.tool=="Copy" then E.tool="Paint" end
	E.paste=nil
end
function E.typing() return Pick.wantsText() or E.input~=nil or I.input~=nil or LineInspector.wantsKeys() or (AssetEditor.isActive() and AssetEditor.input~=nil) end
function E.text(t)
	if Tileset.active then return Tileset.text(t) end
	if AssetEditor.isActive() then return AssetEditor.text(t) end
	if Pick.wantsText() then return Pick.text(t) end
	if LineInspector.wantsKeys() then return LineInspector.text(t) end
	if I.input then return I.text(t) end
	if E.input and not E.skip then E.input.text=E.input.text..t end
end
function E.drop(file) if Tileset.active then return Tileset.drop(file) end if AssetEditor.isActive() then return AssetEditor.drop(file) end end
function E.modal() return Tileset.active or AssetEditor.isActive() end
function E.loaded() return S~=nil end
function E.save() if not S then return end; data().save(L,E.name); E.msg,E.dirty="Saved",false end
function E.reload()
	local ok,result=pcall(R.load)
	if not ok then E.msg="Reload failed: "..tostring(result); return false end
	pcall(O.load)
	LineInspector.refresh()
	if E.tile and not R.tiles[E.tile] then E.tile=nil end
	if E.npc and not R.npcs[E.npc] then E.npc=nil end
	if E.sel and not R.npcs[E.sel.id] then E.sel=nil; I.close() end
	if I.c then
		local current=R.npcs[I.c.e.id]
		if current then I.c.d=current else I.close() end
	end
	Pick.refresh()
	I.refresh()
	local function validCategory(defs,current)
		for _,d in pairs(defs or {}) do if tostring(d.category or d.kind or d.set or "") == tostring(current or "") then return current end end
		for _,d in pairs(defs or {}) do return tostring(d.category or d.kind or d.set or "") end
	end
	E.cat.Tiles=validCategory(R.tiles,E.cat.Tiles)
	E.cat.NPCs=validCategory(R.npcs,E.cat.NPCs)
	E.msg=("Reloaded assets · %d tiles · %d NPCs"):format(result.tiles or 0,result.npcs or 0)
	return true
end
local function snap()
	E.dirty,E.redo,E.leaving=true,{},false
	table.insert(E.undo,data().text(L))
	if #E.undo>60 then table.remove(E.undo,1) end
end
local function section(i)
	E.sec=(i-1)%#L.sections+1
	S,E.sel,E.selLine,E.camx,E.camy=L.sections[E.sec],nil,nil,0,0
	LineInspector.close()
end
local function history(from,to)
	if #from==0 then return end
	table.insert(to,data().text(L))
	local camx,camy=E.camx,E.camy
	L=data().parse(table.remove(from)); section(min(E.sec,#L.sections))
	E.camx,E.camy,E.dirty=camx,camy,true
end
local function undo() history(E.undo,E.redo) end
local function redo() history(E.redo,E.undo) end
local function keys(t)
	local o={}
	for k in pairs(t) do o[#o+1]=k end
	table.sort(o)
	return o
end
local function cycle(t,v,d)
	for i,x in ipairs(t) do if x==v then return t[(i-1+d)%#t+1] end end
	return t[1]
end
local function ask(label,value,done) E.input={label=label,text=tostring(value or ""),done=done}; E.skip=true end
local function files(dir)
	local o={}
	for _,f in ipairs(R.files(dir,{txt=true})) do o[#o+1]=f[1] end
	return o
end
local function defs() return E.kind=="Tiles" and R.tiles or R.npcs end
local function category(d) return tostring(d.category or d.kind or d.set) end
local function categories()
	local seen={}
	for _,d in pairs(defs()) do seen[category(d)]=true end
	return keys(seen)
end
local function palette()
	if E.search then
		local o={}
		for _,id in ipairs(E.kind=="Tiles" and R.tileList or R.npcList) do
			if id:find(E.search,1,true) then o[#o+1]=id end
		end
		return o,categories(),nil
	end
	local cats=categories()
	local c=E.cat[E.kind]
	if not c then c=cats[1]; E.cat[E.kind]=c end
	local o={}
	for _,id in ipairs(E.kind=="Tiles" and R.tileList or R.npcList) do
		if category(defs()[id])==c then o[#o+1]=id end
	end
	return o,cats,c
end
local function resize(l,t,r,b)
	l,r=max(l,4-S.width),max(r,4-S.width)
	t,b=max(t,4-S.height),max(b,4-S.height)
	S.width,S.height=S.width+l+r,S.height+t+b
	local tiles={}
	for key,id in pairs(S.tiles) do
		local x,y=key%65536+l,floor(key/65536)+t
		if x>=0 and y>=0 and x<S.width and y<S.height then tiles[V.key(x,y)]=id end
	end
	S.tiles=tiles
	local front={}
	for key,id in pairs(S.front) do
		local x,y=key%65536+l,floor(key/65536)+t
		if x>=0 and y>=0 and x<S.width and y<S.height then front[V.key(x,y)]=id end
	end
	S.front=front
	for n,old in pairs(S.layers) do
		local new={}
		for key,id in pairs(old) do
			local x,y=key%65536+l,floor(key/65536)+t
			if x>=0 and y>=0 and x<S.width and y<S.height then new[V.key(x,y)]=id end
		end
		S.layers[n]=new
	end
	for i=#S.ents,1,-1 do
		local e=S.ents[i]
		e.x,e.y=e.x+l,e.y+t
		if e.x<0 or e.y<0 or e.x>=S.width or e.y>=S.height then table.remove(S.ents,i) end
	end
	for i=#(S.slopeLines or {}),1,-1 do
		local line=S.slopeLines[i]
		line.x1,line.x2=line.x1+l*16,line.x2+l*16
		line.y1,line.y2=line.y1+t*16,line.y2+t*16
		if max(line.x1,line.x2)<0 or min(line.x1,line.x2)>S.width*16 or max(line.y1,line.y2)<0 or min(line.y1,line.y2)>S.height*16 then table.remove(S.slopeLines,i) end
	end
	if E.sec==L.start then L.sx,L.sy=max(0,L.sx+l),max(0,L.sy+t) end
	E.camx,E.camy,E.sel=E.camx+l*16,E.camy+t*16,nil
end
local function remove(e)
	for i,o in ipairs(S.ents) do if o==e then table.remove(S.ents,i); break end end
	E.sel=nil
end
-- sidebar: collapsible groups of clickable rows
local function world(mx,my) return mx/E.zoom+E.camx,(my-32)/E.zoom+E.camy end
-- position snapped to the editor grid, in tile units
local function snapped()
	local x,y=world(love.mouse.getPosition())
	local g=E.gsize
	return floor(x/g)*g/16,floor(y/g)*g/16
end
local function inWorld(mx,my) return my>32 and my<love.graphics.getHeight()-BOTTOM and mx<love.graphics.getWidth()-W end
local function find(wx,wy)
	for i=#S.ents,1,-1 do
		local e=S.ents[i]
		local d=R.npcs[e.id]
		local fw,fh=16,16
		if d and d.kind~="trigger" then fw,fh=max(16,d.fw or 16),max(16,d.fh or 16) end
		if wx>=e.x*16 and wx<e.x*16+fw and wy>=e.y*16+16-fh and wy<e.y*16+16 then return e end
	end
	for i=#S.ents,1,-1 do
		local e=S.ents[i]
		local d=R.npcs[e.id]
		if d and d.kind=="trigger" and wx>=e.x*16 and wx<e.x*16+(tonumber(e.p.tw) or 1)*16
			and wy>=e.y*16 and wy<e.y*16+(tonumber(e.p.th) or 1)*16 then return e end
	end
end
local function segmentDistance(px,py,x1,y1,x2,y2)
	local dx,dy=x2-x1,y2-y1
	local len=dx*dx+dy*dy
	local u=len>0 and max(0,min(1,((px-x1)*dx+(py-y1)*dy)/len)) or 0
	local ax,ay=x1+u*dx,y1+u*dy
	return math.sqrt((px-ax)^2+(py-ay)^2),u
end
local function findLine(wx,wy)
	local best,bestD
	for _,line in ipairs(S.slopeLines or {}) do
		local d=segmentDistance(wx,wy,line.x1,line.y1,line.x2,line.y2)
		if d<=max(7,6/E.zoom) and (not bestD or d<bestD) then best,bestD=line,d end
	end
	return best
end
local function gridPoint(wx,wy)
	local g=max(1,E.gsize or 16)
	local x=math.floor(wx/g+0.5)*g
	local y=math.floor(wy/g+0.5)*g
	if S then x=max(0,min(S.width*16,x)); y=max(0,min(S.height*16,y)) end
	return x,y
end
local function put(x,y,erase)
	local n=max(1,floor(E.gsize/16))
	if erase then
		local e=find(x*16+1,y*16+1)
		if e then remove(e); return end
	end
	for i=0,n-1 do
		for j=0,n-1 do
			local tx,ty=floor(x)+i,floor(y)+j
			if tx>=0 and ty>=0 and tx<S.width and ty<S.height then
				local layer=E.front and S.front or S.tiles
				if (E.layer or 0)~=0 then S.layers[E.layer]=S.layers[E.layer] or {}; layer=S.layers[E.layer] end
				if erase then layer[V.key(tx,ty)]=nil
				elseif E.kind=="Tiles" and E.tile then layer[V.key(tx,ty)]=E.tile end
			end
		end
	end
	if not erase and E.kind=="NPCs" and E.npc and x>=0 and y>=0 and x<S.width and y<S.height then
		for _,e in ipairs(S.ents) do if e.x==x and e.y==y and e.id==E.npc and (tonumber(e.p.layer) or 0)==(E.layer or 0) then return end end
		local p={}
		local d=R.npcs[E.npc]
		if d.kind=="node" then p.path=E.path or "track1" end
		if d.world_node then p.level=tostring(d.level or "1"); p.unlock=d.unlock or "none" end
		if d.kind=="trigger" and d.tw then p.tw,p.th=tostring(d.tw),tostring(d.th) end
		if (E.layer or 0)~=0 then p.layer=tostring(E.layer) end
		table.insert(S.ents,{x=x,y=y,id=E.npc,p=p})
		if d.kind=="start" then
			local new=S.ents[#S.ents]
			for _,sec in ipairs(L.sections) do
				for i=#sec.ents,1,-1 do
					local o=sec.ents[i]
					if o~=new and R.npcs[o.id] and R.npcs[o.id].kind=="start" and not o.p.name then table.remove(sec.ents,i) end
				end
			end
			L.start,L.sx,L.sy=E.sec,x,y
		end
	end
end
local function fill(x,y,erase)
	local new=not erase and E.tile or nil
	if not erase and (E.kind~="Tiles" or not new) then E.msg="Pick a tile to fill with"; return end
	if x<0 or y<0 or x>=S.width or y>=S.height then return end
	local layer=E.front and S.front or S.tiles
	local old=layer[V.key(x,y)]
	if old==new then return end
	local stack={{x,y}}
	while #stack>0 do
		local c=table.remove(stack)
		local cx,cy=c[1],c[2]
		local key=V.key(cx,cy)
		if cx>=0 and cy>=0 and cx<S.width and cy<S.height and layer[key]==old then
			layer[key]=new
			stack[#stack+1]={cx+1,cy}; stack[#stack+1]={cx-1,cy}
			stack[#stack+1]={cx,cy+1}; stack[#stack+1]={cx,cy-1}
		end
	end
end
local function copy(x1,y1,x2,y2)
	x1,y1=max(0,x1),max(0,y1)
	x2,y2=min(S.width-1,x2),min(S.height-1,y2)
	if x2<x1 or y2<y1 then return end
	local c={w=x2-x1+1,h=y2-y1+1,tiles={},front={},ents={},lines={}}
	for x=x1,x2 do
		for y=y1,y2 do
			local id=S.tiles[V.key(x,y)]
			if id then c.tiles[#c.tiles+1]={x-x1,y-y1,id} end
			local f=S.front[V.key(x,y)]
			if f then c.front[#c.front+1]={x-x1,y-y1,f} end
		end
	end
	for _,line in ipairs(S.slopeLines or {}) do
		local minx,maxx=min(line.x1,line.x2),max(line.x1,line.x2)
		local miny,maxy=min(line.y1,line.y2),max(line.y1,line.y2)
		if minx>=x1*16 and maxx<=(x2+1)*16 and miny>=y1*16 and maxy<=(y2+1)*16 then
			local props={}; for k,v in pairs(line.props or {}) do props[k]=v end
			c.lines[#c.lines+1]={x1=line.x1-x1*16,y1=line.y1-y1*16,x2=line.x2-x1*16,y2=line.y2-y1*16,props=props}
		end
	end
	for _,e in ipairs(S.ents) do
		if e.x>=x1 and e.x<x2+1 and e.y>=y1 and e.y<y2+1 then
			local p={}
			for k,v in pairs(e.p) do if k~="name" then p[k]=v end end
			c.ents[#c.ents+1]={x=e.x-x1,y=e.y-y1,id=e.id,p=p}
		end
	end
	E.clip=c
	E.msg=("Copied %dx%d, Ctrl+V to paste"):format(c.w,c.h)
end
local function paste(x,y)
	for _,t in ipairs(E.clip.front) do
		local tx,ty=x+t[1],y+t[2]
		if tx>=0 and ty>=0 and tx<S.width and ty<S.height then S.front[V.key(tx,ty)]=t[3] end
	end
	for _,t in ipairs(E.clip.tiles) do
		local tx,ty=x+t[1],y+t[2]
		if tx>=0 and ty>=0 and tx<S.width and ty<S.height then S.tiles[V.key(tx,ty)]=t[3] end
	end
	for _,e in ipairs(E.clip.ents) do
		local ex,ey=x+e.x,y+e.y
		if ex>=0 and ey>=0 and ex<S.width and ey<S.height then
			local p={}
			for k,v in pairs(e.p) do p[k]=v end
			table.insert(S.ents,{x=ex,y=ey,id=e.id,p=p})
		end
	end
	for _,line in ipairs(E.clip.lines or {}) do
		local p={}; for k,v in pairs(line.props or {}) do p[k]=v end
		S.slopeLines=S.slopeLines or {}
		S.slopeLines[#S.slopeLines+1]={x1=line.x1+x*16,y1=line.y1+y*16,x2=line.x2+x*16,y2=line.y2+y*16,props=p}
	end
end
local function handle(e)
	local d=e and R.npcs[e.id]
	if d and d.kind=="trigger" then
		return e.x*16+(tonumber(e.p.tw) or 1)*16,e.y*16+(tonumber(e.p.th) or 1)*16
	end
end
-- minimap rectangle and scale
local function minimap()
	local s=min(180/S.width,70/S.height)
	local w,h=S.width*s,S.height*s
	return love.graphics.getWidth()-W-w-8,love.graphics.getHeight()-BOTTOM-h-8,w,h,s
end
local function edge(wx,wy)
	local w,h=S.width*16,S.height*16
	if wy>=0 and wy<=h then
		if wx<0 and wx>-12 then return "left" elseif wx>w and wx<w+12 then return "right" end
	end
	if wx>=0 and wx<=w then
		if wy<0 and wy>-12 then return "top" elseif wy>h and wy<h+12 then return "bottom" end
	end
end
function E.update(dt)
	if Tileset.active or AssetEditor.isActive() then return end
	Pick.update()
	E.skip=false
	if E.input or I.input or LineInspector.wantsKeys() or not S then return end
local keyboardBlocked=Pick.wantsKeys() or I.wantsKeys()
local v=(O.down("editor_fast") and 600 or 250)*dt
local mx,my=love.mouse.getPosition()
local dx=not keyboardBlocked and ((O.down("editor_move_right") and 1 or 0)-(O.down("editor_move_left") and 1 or 0)) or 0
local dy=not keyboardBlocked and ((O.down("editor_move_down") and 1 or 0)-(O.down("editor_move_up") and 1 or 0)) or 0
	local left,right=love.mouse.isDown(1),love.mouse.isDown(2)
	if E.lineDraft and left then
		local wx,wy=world(mx,my); wx,wy=gridPoint(wx,wy)
		local dx,dy=wx-E.lineDraft.x1,wy-E.lineDraft.y1
		local axis=E.lineDraft.props and E.lineDraft.props.axis or "free"
		if axis=="free" and love.keyboard.isDown("lshift","rshift") then
			axis=abs(dx)>=abs(dy) and "x" or "y"; E.lineDraft.props.axis=axis
		end
		if axis=="x" then wy=E.lineDraft.y1
		elseif axis=="y" then wx=E.lineDraft.x1 end
		E.lineDraft.x2,E.lineDraft.y2=wx,wy
	end
	if E.lineDragging and left then
		local wx,wy=world(mx,my); wx,wy=gridPoint(wx,wy)
		local line=E.lineDragging.line
		if E.lineDragging.endpoint==3 then
			local dx,dy=wx-E.lineDragging.lastX,wy-E.lineDragging.lastY
			line.x1,line.x2=max(0,min(S.width*16,line.x1+dx)),max(0,min(S.width*16,line.x2+dx))
			line.y1,line.y2=max(0,min(S.height*16,line.y1+dy)),max(0,min(S.height*16,line.y2+dy))
			E.lineDragging.lastX,E.lineDragging.lastY=wx,wy
		else
			local axis=tostring(line.props and line.props.axis or "free")
			if E.lineDragging.endpoint==1 then
				line.x1,line.y1=wx,wy
				if axis=="x" then line.y2=wy elseif axis=="y" then line.x2=wx end
			else
				line.x2,line.y2=wx,wy
				if axis=="x" then line.y1=wy elseif axis=="y" then line.x1=wx end
			end
		end
	end
	if E.pan then
		if left and love.keyboard.isDown("space") then
			E.camx,E.camy=E.camx-(mx-E.pan[1])/E.zoom,E.camy-(my-E.pan[2])/E.zoom
			E.pan={mx,my}
		else E.pan=nil end
	end
	if E.drag or E.box or E.resizing or E.moving then
		if mx>love.graphics.getWidth()-W-30 then dx=1 elseif mx<30 then dx=-1 end
		if my>love.graphics.getHeight()-BOTTOM-30 then dy=1 elseif my<62 then dy=-1 end
	end
	E.camx=max(-64,min(E.camx+dx*v,S.width*16-64))
	E.camy=max(-64,min(E.camy+dy*v,S.height*16-64))
	local x,y=snapped()
	if E.resizing and left then
		local tx,ty=floor(x),floor(y)
		if E.resizing=="left" then resize(-tx,0,0,0)
		elseif E.resizing=="right" then resize(0,0,tx+1-S.width,0)
		elseif E.resizing=="top" then resize(0,-ty,0,0)
		else resize(0,0,0,ty+1-S.height) end
	elseif E.moving and left then E.moving.x,E.moving.y=max(0,x-(E.grab and E.grab[1] or 0)),max(0,y-(E.grab and E.grab[2] or 0))
	elseif E.sizing and left then
		local wx,wy=world(mx,my)
		E.sizing.p.tw=tostring(max(1,floor(wx/16-E.sizing.x+0.5)))
		E.sizing.p.th=tostring(max(1,floor(wy/16-E.sizing.y+0.5)))
	elseif E.drag and (left or right) then
		-- join the dots so fast strokes leave no gaps
		local lx,ly=E.last and E.last[1] or x,E.last and E.last[2] or y
		local n=max(1,math.ceil(max(abs(x-lx),abs(y-ly))))
		local g=E.gsize/16
		for i=1,n do
			local px,py=lx+(x-lx)*i/n,ly+(y-ly)*i/n
			put(floor(px/g+0.5)*g,floor(py/g+0.5)*g,E.drag=="erase")
		end
		E.last={x,y}
	end
	if not left and not right then
		if E.box then
			local x1,x2=min(floor(x),E.box.x),max(floor(x),E.box.x)
			local y1,y2=min(floor(y),E.box.y),max(floor(y),E.box.y)
			if E.box.copy then copy(x1,y1,x2,y2)
			else
				for i=x1,x2 do
					for j=y1,y2 do put(i,j,E.box.erase) end
				end
			end
		end
		E.box,E.drag,E.resizing,E.moving,E.sizing,E.last=nil,nil,nil,nil,nil,nil
		E.lineDragging=nil
	end
end
local function per() return max(1,floor((love.graphics.getWidth()-W)/40)) end
function E.mouse(mx,my,b)
	if Tileset.active then return Tileset.mouse(mx,my,b) end
	if AssetEditor.isActive() then return AssetEditor.mouse(mx,my,b) end
	if not S then return end
	-- Floating windows consume only clicks on their own surfaces. The level
	-- canvas remains live everywhere else, even while these windows stay open.
	local function windowContext()
		return {
			level=L,section=S,sectionIndex=E.sec,registry=R.npcs,world=E.world,
			jump=function(o) E.jump(o) end,
			inspect=function(o) E.sel=o; E.inspect() end,
			remove=function(o)
				snap()
				for _,sec in ipairs(L.sections) do
					for i=#sec.ents,1,-1 do if sec.ents[i]==o then table.remove(sec.ents,i); break end end
				end
				if E.sel==o then E.sel=nil end
			end,
			section=function(i) section(max(1,min(#L.sections,i))) end,
			addSection=function() snap(); table.insert(L.sections,data().section()); section(#L.sections) end,
			deleteSection=function() if #L.sections>1 then snap(); table.remove(L.sections,E.sec); section(max(1,min(E.sec,#L.sections))) end end,
			edit=function(key)
				local worldTop={name=true,start_node=true,player_x=true,player_y=true,grid=true,wrap_x=true,wrap_y=true,zoom=true,show_grid=true,show_minimap=true}
				local obj=(E.world and worldTop[key]) or key=="name" or key=="next" or key=="time" or key=="rules"
				obj=obj and L or S
				local prop=key
				if key=="_section" then return end
				if key=="width" or key=="height" then
					ask(key,S[key],function(v) snap(); local n=tonumber(v); if n then if key=="width" then resize(0,0,n-S.width,0) else resize(0,n-S.height,0,0) end end end)
				elseif key=="free" then snap(); S.free=S.free==1 and 0 or 1
				else ask(key,obj[key],function(v) snap(); obj[key]=tonumber(v) or v end) end
			end
		}
	end
	if EditorWindows.mouse(mx,my,b,windowContext()) then return end
	if LineInspector.active() and LineInspector.contains(mx,my) then
		Pick.blur()
		if LineInspector.mouse(mx,my,b) then return end
	elseif LineInspector.active() and b==1 then
		LineInspector.focus=false
	end
	if I.c and I.contains(mx,my) then
		Pick.blur()
		if I.mouse(mx,my,b) then return end
	end
	if Pick.active() and Pick.mouse(mx,my,b) then
		if I.c then I.focus=false end
		return
	end
	if I.c and I.picking then
		if b==1 then
			local wx=mx/E.zoom+E.camx; local wy=(my-32)/E.zoom+E.camy
			for i=#S.ents,1,-1 do
				local o=S.ents[i]
				if wx>=o.x*16 and wx<o.x*16+16 and wy>=o.y*16 and wy<o.y*16+16 then I.picked(o); return end
			end
		else I.picking=false end
		return
	end
	if I.c and b==1 then I.focus=false end
	local h,w=love.graphics.getHeight(),love.graphics.getWidth()
	if E.input then return end
	if E.help then E.help=false; return end
	if my<=32 then
		if mx>=w-116 then EditorWindows.toggleReport(); return end
		local toolbarW=w-120
		local t=BAR[floor(mx/floor(toolbarW/#BAR))+1]
		if t=="Undo" then undo()
		elseif t=="Redo" then redo()
		elseif t=="Levels" then return E.leave()
		elseif t=="Level" then EditorWindows.toggleLevel()
		elseif t=="FX" then E.fx=not E.fx
		elseif t=="Fg" then E.front=not E.front
		elseif t=="Help" then E.help=true
		elseif t=="Tileset" then Tileset.open(R)
		elseif t=="Assets" then AssetEditor.open(R)
		elseif t=="Reload" then E.reload()
		elseif t=="Save" then E.save()
		elseif t=="Test" then E.save(); return "test"
		elseif t=="Grid" then if E.world and b==2 then snap(); L.show_grid=(tonumber(L.show_grid or 1)==0) and 1 or 0; E.dirty=true elseif E.world then snap(); L.grid=cycle({32,16,8,4,2},E.gsize,b==2 and -1 or 1); E.gsize=L.grid else E.gsize=cycle({32,16,8,4,2},E.gsize,b==2 and -1 or 1) end
		elseif t=="Zoom-" then E.zoom=max(1,E.zoom-1); if E.world then L.zoom=E.zoom; E.dirty=true end
		elseif t=="Zoom+" then E.zoom=min(8,E.zoom+1); if E.world then L.zoom=E.zoom; E.dirty=true end
		elseif t then E.tool,E.paste=t,nil end
	elseif my>=h-BOTTOM then
		if my>=h-BOTTOM+35 and my<h-BOTTOM+55 then
			if mx>=9 and mx<137 then Pick.toggle("Tiles",palettePicked)
			elseif mx>=147 and mx<283 then Pick.toggle("NPCs",palettePicked) end
		end
	else
		if my<52 and mx<(E.statusW or 0) then return end
		if E.map then
			local px,py,pw,ph,s=minimap()
			if mx>=px and mx<px+pw and my>=py and my<py+ph then
				E.camx=(mx-px)/s*16-(w-W)/E.zoom/2
				E.camy=(my-py)/s*16-(h-BOTTOM-32)/E.zoom/2
				return
			end
		end
		if b==1 and love.keyboard.isDown("space") then E.pan={mx,my}; return end
		local wx,wy=world(mx,my)
		local x,y=snapped()
		if E.paste then
			if b==1 then snap(); paste(floor(x),floor(y)) else E.paste=nil end
			return
		end
		if E.tool=="Line" and b==1 then
			snap()
			local px,py=world(mx,my); px,py=gridPoint(px,py)
			E.lineDraft={x1=px,y1=py,x2=px,y2=py,props={collision="auto",axis="free",conveyor=0,friction=1,accel=1,damage=0,bounce=0,ice=0,solid=1,one_way=1,enabled=1,slope_gravity=1,visible=1,thickness=2,color="255,190,72",alpha=1}}
			E.sel,E.selLine=nil,nil
			return
		end
		local hx,hy=handle(E.sel)
		if b==1 and E.tool=="Select" and hx and abs(wx-hx)<6 and abs(wy-hy)<6 then snap(); E.sizing=E.sel; return end
		if b==1 and E.tool=="Select" then
			local hit=find(wx,wy)
			local t=love.timer.getTime()
			if hit and hit==E.sel and t-(E.clicked or 0)<0.35 then E.inspect(); return end
			E.clicked=t
		end
		local side=b==1 and edge(wx,wy)
		if side then snap(); E.resizing=side
		elseif b==3 then
			local e=find(wx,wy)
			local t=S.tiles[V.key(floor(x),floor(y))]
			if e then E.kind,E.npc="NPCs",e.id; E.cat.NPCs=category(R.npcs[e.id]); Pick.setSelected("NPCs",e.id)
			elseif t then E.kind,E.tile="Tiles",t; E.cat.Tiles=category(R.tiles[t]); Pick.setSelected("Tiles",t) end
		elseif E.tool=="Select" then
			local hitLine=findLine(wx,wy)
			if hitLine then
				E.sel,E.selLine=nil,hitLine
				LineInspector.open(hitLine,{snap=snap,delete=function(line)
					snap()
					for i,v in ipairs(S.slopeLines or {}) do if v==line then table.remove(S.slopeLines,i); break end end
					E.selLine=nil; LineInspector.close()
				end})
				local d1=math.sqrt((wx-hitLine.x1)^2+(wy-hitLine.y1)^2)
				local d2=math.sqrt((wx-hitLine.x2)^2+(wy-hitLine.y2)^2)
				if b==1 then
					snap()
					if min(d1,d2)<max(10,8/E.zoom) then
						E.lineDragging={line=hitLine,endpoint=d1<d2 and 1 or 2}
					else
						E.lineDragging={line=hitLine,endpoint=3,lastX=wx,lastY=wy}
					end
				end
			else
				E.selLine=nil; E.sel=find(wx,wy)
				if E.sel and b==1 then snap(); E.moving,E.grab=E.sel,{x-E.sel.x,y-E.sel.y} end
				if b==2 and E.sel then snap(); remove(E.sel) end
			end
		elseif E.tool=="Erase" or b==2 then
			local hitLine=findLine(wx,wy)
			if hitLine then
				snap()
				for i,v in ipairs(S.slopeLines or {}) do if v==hitLine then table.remove(S.slopeLines,i); break end end
				if E.selLine==hitLine then E.selLine=nil; LineInspector.close() end
			else snap(); E.drag,E.last="erase",{x,y}; put(x,y,true) end
		elseif E.tool=="Copy" then
			if b==1 then E.box={x=floor(x),y=floor(y),copy=true} end
		else
			snap()
			local erase=b==2 or E.tool=="Erase"
			if E.tool=="Fill" then fill(floor(x),floor(y),erase)
			elseif E.tool=="Box" then E.box={x=floor(x),y=floor(y),erase=erase}
			else E.drag,E.last=erase and "erase" or "paint",{x,y}; put(x,y,erase) end
		end
	end
end
function E.release(mx,my,b)
	if Tileset.active or AssetEditor.isActive() then return end
	if b==1 and E.lineDraft then
		local draft=E.lineDraft; E.lineDraft=nil
		local wx,wy=world(mx,my); wx,wy=gridPoint(wx,wy)
		local dx,dy=wx-draft.x1,wy-draft.y1
		local axis=draft.props and draft.props.axis or "free"
		if axis=="free" and love.keyboard.isDown("lshift","rshift") then
			axis=abs(dx)>=abs(dy) and "x" or "y"; draft.props.axis=axis
		end
		if axis=="x" then wy=draft.y1
		elseif axis=="y" then wx=draft.x1 end
		draft.x2,draft.y2=wx,wy
		if math.abs(draft.x2-draft.x1)<0.001 and math.abs(draft.y2-draft.y1)<0.001 then E.msg="Collision line needs a non-zero length"
		else
			if math.abs(draft.x2-draft.x1)<0.001 then draft.props.collision,draft.props.axis="wall","y" end
			S.slopeLines=S.slopeLines or {}; S.slopeLines[#S.slopeLines+1]=draft; E.selLine=draft
			LineInspector.open(draft,{snap=snap,delete=function(line)
				snap()
				for i,v in ipairs(S.slopeLines or {}) do if v==line then table.remove(S.slopeLines,i); break end end
				E.selLine=nil; LineInspector.close()
			end})
			E.msg="Collision line created · edit properties in the floating window"
		end
	end
	E.lineDragging=nil
	Pick.release(mx,my,b)
end
function E.wheel(y)
	if Tileset.active then return Tileset.wheel(y) end
	if AssetEditor.isActive() then return AssetEditor.wheel(y) end
	if not S then return end
	local mx,my=love.mouse.getPosition()
	if EditorWindows.wheel(y,mx,my) then return end
	if LineInspector.active() and LineInspector.contains(mx,my) then return LineInspector.wheel(y) end
	if I.c and I.contains(mx,my) then return I.wheel(y) end
	if Pick.wheel(y) then return end
	if my>=love.graphics.getHeight()-BOTTOM then return
	elseif love.keyboard.isDown("lctrl") then E.zoom=max(1,min(8,E.zoom+y)); if E.world then L.zoom=E.zoom; E.dirty=true end
	else E.camx=max(-64,E.camx-y*48) end
end
function E.jump(o)
	for i,sec in ipairs(L.sections) do
		for _,t in ipairs(sec.ents) do
			if t==o then
				if i~=E.sec then section(i) end
				E.sel,E.tool=o,"Select"
				E.camx=o.x*16-(love.graphics.getWidth()-W)/E.zoom/2
				E.camy=o.y*16-(love.graphics.getHeight()-BOTTOM-32)/E.zoom/2
				return
			end
		end
	end
end
function E.inspect()
	local e=E.sel
	local d=e and R.npcs[e.id]
	if not d then E.msg="Select an object first"; return end
	I.open({e=e,d=d,snap=snap,jump=E.jump,all=function()
		local o={}
		for _,sec in ipairs(L.sections) do for _,t in ipairs(sec.ents) do o[#o+1]=t end end
		return o
	end})
end
-- ask twice before dropping unsaved work
function E.leave()
	if E.dirty and not E.leaving then E.leaving=true; E.msg="Unsaved! Ctrl+S, or leave again to discard"; return end
	return "browse"
end
function E.key(k)
	if Tileset.active then return Tileset.key(k) end
	if AssetEditor.isActive() then return AssetEditor.key(k) end
	if LineInspector.wantsKeys() or (O.matches("ui_cancel",k) and LineInspector.active() and LineInspector.focus) then
		return LineInspector.key(k)
	end

	local layerDown=O.matches("editor_layer_down",k)
	local layerUp=O.matches("editor_layer_up",k)

	if (layerDown or layerUp) and not E.input and not Pick.wantsText() and not I.wantsKeys() then
		E.layer=max(-3,min(3,(E.layer or 0)+(layerUp and 1 or -1)))
		E.msg="Layer "..E.layer
		return
	end

	if Pick.wantsKeys() or (O.matches("ui_cancel",k) and Pick.active()) then
		Pick.key(k)
		return
	end

	if I.wantsKeys() or (O.matches("ui_cancel",k) and I.c and I.focus) then
		I.key(k)
		return
	end

	if O.matches("editor_palette",k) and not E.input then
		Pick.toggle(E.kind,palettePicked)
		return
	end

	if not S then return end

	local n=E.input
	if n then
		if O.matches("ui_confirm",k) then n.done(n.text); E.input=nil
		elseif O.matches("ui_cancel",k) then E.input=nil
		elseif O.matches("ui_backspace",k) then n.text=n.text:sub(1,-2) end
		return
	end

	local ctrl=O.down("editor_ctrl")
	local toolKeys={
		"editor_tool_paint",
		"editor_tool_erase",
		"editor_tool_box",
		"editor_tool_fill",
		"editor_tool_select",
		"editor_tool_copy",
		"editor_tool_line"
	}
	local tool
	for i,id in ipairs(toolKeys) do
		if O.matches(id,k) then tool=TOOLS[i]; break end
	end

	if O.matches("ui_cancel",k) then
		if E.help then E.help=false
		elseif E.paste then E.paste=nil
		elseif E.sel then E.sel=nil
		else return E.leave() end
	elseif ctrl and O.matches("editor_undo",k) then undo()
	elseif ctrl and O.matches("editor_redo",k) then redo()
	elseif ctrl and O.matches("editor_save",k) then E.save()
	elseif ctrl and O.matches("editor_paste",k) then if E.clip then E.paste=true end
	elseif ctrl and O.matches("editor_copy",k) then E.tool="Copy"
	elseif tool then E.tool,E.paste=tool,nil
	elseif O.matches("editor_grid",k) then E.gsize=cycle({32,16,8,4,2},E.gsize,1); if E.world then snap(); L.grid=E.gsize end
	elseif O.matches("editor_minimap",k) then E.map=not E.map; if E.world then L.show_minimap=E.map and 1 or 0; E.dirty=true end
	elseif O.matches("editor_effects",k) then E.fx=not E.fx
	elseif O.matches("editor_foreground",k) then E.front=not E.front
	elseif O.matches("editor_inspect",k) then E.inspect()
	elseif O.matches("editor_help",k) then E.help=not E.help
	elseif O.matches("editor_test_here",k) and not E.world then
		E.save()
		local x,y=snapped()
		return "testhere",{i=E.sec,x=floor(x),y=floor(y)}
	elseif O.matches("editor_delete",k) and E.selLine then
		snap()
		for i,v in ipairs(S.slopeLines or {}) do
			if v==E.selLine then table.remove(S.slopeLines,i); break end
		end
		E.selLine=nil
		LineInspector.close()
	elseif O.matches("editor_delete",k) and E.sel then
		snap()
		remove(E.sel)
	elseif O.matches("editor_search",k) then
		ask("Search tiles and NPCs (empty clears)",E.search or "",function(v)
			E.search=v~="" and v:lower() or nil
			E.page=0
		end)
	elseif O.matches("editor_save_alt",k) then E.save()
	elseif O.matches("editor_new_level",k) then
		ask("New level file name","",function(v)
			if v~="" then E.open(v); E.save() end
		end)
	elseif O.matches("editor_prev_level",k) or O.matches("editor_next_level",k) then
		E.save()
		E.open(cycle(files(data().dir()),E.name,O.matches("editor_prev_level",k) and -1 or 1))
	elseif O.matches("editor_path",k) then
		ask("Path name for new nodes",E.path or "track1",function(v) E.path=v end)
	elseif O.matches("editor_start_point",k) and not E.world then
		snap()
		for _,sec in ipairs(L.sections) do
			for i=#sec.ents,1,-1 do
				local o=sec.ents[i]
				if R.npcs[o.id] and R.npcs[o.id].kind=="start" and not o.p.name then
					table.remove(sec.ents,i)
				end
			end
		end
		E.sel=nil
		L.sx,L.sy=snapped()
		L.start=E.sec
	end
end
local cache=setmetatable({},{__mode="k"})
function preview(now,w,h)
	local function solid(tx,ty) local t=R.tiles[S.tiles[V.key(tx,ty)]]; return t~=nil and t.solid==1 end
	local lights,env={},nil
	for _,e in ipairs(S.ents) do
		local d=R.npcs[e.id]
		if d and tonumber(e.p.start_off or d.start_off)~=1 then
			local function get(k) local v=e.p[k]; if v==nil then v=d[k] end; return tonumber(v) or v end
			if d.action=="weather" then
				local st=cache[e] or {}
				cache[e]=st
				local box={x=e.x*16,y=e.y*16,w=(tonumber(e.p.tw) or 1)*16,h=(tonumber(e.p.th) or 1)*16}
				F.weather(box,st,get,min(0.05,love.timer.getDelta()),solid)
				F.weatherDraw(st,get,solid)
			elseif d.kind=="light" then
				if d.environment==1 then env=get else lights[#lights+1]={x=e.x*16+8,y=e.y*16+8,get=get} end
			end
		end
	end
	local map=F.lightmap(lights,env,E.camx,E.camy,w/E.zoom,h/E.zoom,function(tx,ty) return solid(max(0,min(S.width-1,tx)),ty) end)
	F.applyLight(map)
end
function E.draw()
	if not S then return end
	if not S then return end
	local g=love.graphics
	local w,h=g.getDimensions()
	local now=love.timer.getTime()
	R.background(S.bg,E.camx,E.camy,w/E.zoom,h/E.zoom,E.zoom,32)
	g.push(); g.translate(0,32); g.scale(E.zoom); g.translate(-floor(E.camx),-floor(E.camy))
	for key,id in pairs(S.tiles) do
		local t=R.tiles[id]
		if t then
			local x,y=key%65536,floor(key/65536)
			local above=t.liquid==1 and R.tiles[S.tiles[V.key(x,y-1)]]
			if not (E.fx and t.liquid==1 and F.water(t,x*16,y*16,not (above and above.liquid==1),now)) then
				R.draw(t,x*16,y*16,now)
			end
		end
	end
	local sw,sh=S.width*16,S.height*16
	g.setColor(1,1,1,0.12)
	local step=max(E.gsize,8/E.zoom)
	if not E.world or tonumber(L.show_grid or 1)~=0 then
		for x=0,sw,step do g.line(x,0,x,sh) end
		for y=0,sh,step do g.line(0,y,sw,y) end
	end
	g.setColor(1,1,1)
	for _,line in ipairs(S.slopeLines or {}) do
		local selected=line==E.selLine
		local p=line.props or {}
		local mode=tostring(p.collision or "auto")
		local lineColor=mode=="roof" and {0.75,0.55,1} or mode=="wall" and {1,0.55,0.25} or (tonumber(p.damage or 0)>0 and {1,0.25,0.22} or (tonumber(p.conveyor or 0)~=0 and {1,0.72,0.18} or {0.3,0.85,1}))
		g.setColor(selected and {0.2,1,0.45} or lineColor)
		g.setLineWidth(selected and 3 or 2)
		g.line(line.x1,line.y1,line.x2,line.y2)
		if selected then g.circle("fill",line.x1,line.y1,4); g.circle("fill",line.x2,line.y2,4) end
	end
	if E.lineDraft then g.setColor(1,0.85,0.2,0.9); g.setLineWidth(3); g.line(E.lineDraft.x1,E.lineDraft.y1,E.lineDraft.x2,E.lineDraft.y2) end
	g.setLineWidth(1); g.setColor(1,1,1)
	local last={}
	for _,e in ipairs(S.ents) do
		local d=R.npcs[e.id]
		if d then
			local x,y=e.x*16,e.y*16
			if d.kind=="node" then
				local n=(d.camtrack and "cam:" or "")..(e.p.path or "")
				if last[n] then g.line(last[n][1],last[n][2],x+8,y+8) end
				last[n]={x+8,y+8}
			end
			if d.ai=="plant" then
				local dir=e.p.dir or d.dir
				local rot=({up=0,down=math.pi,left=-math.pi/2,right=math.pi/2})[dir] or 0
				local off=tonumber(e.p.offset)
				if not off then
					local below=R.tiles[S.tiles[V.key(e.x,e.y+(dir=="down" and -1 or 1))]]
					off=(dir=="up" or dir=="down") and below and (below.pipe=="left" and 8 or below.pipe=="right" and -8) or 0
				end
				local ox,oy=8,dir=="down" and 0 or 16
				if dir=="up" or dir=="down" then ox=8+off
				else ox,oy=dir=="left" and 16 or 0,8+off end
				g.draw(d.img,d.quads[1],x+ox,y+oy,rot,1,1,8,d.fh)
			else R.draw(d,x,y+16-d.fh) end
			if d.kind=="trigger" then g.rectangle("line",x,y,(tonumber(e.p.tw) or 1)*16,(tonumber(e.p.th) or 1)*16) end
			local range=e==E.sel and d.action=="ambient" and (tonumber(e.p.range or d.range) or 0)*16
			if range and range>0 then
				g.setColor(0.4,0.9,1,0.7)
				g.rectangle("line",x-range,y-range,(tonumber(e.p.tw) or 1)*16+range*2,(tonumber(e.p.th) or 1)*16+range*2,range,range)
				g.setColor(1,1,1)
			end
			if e.p.name then g.print(e.p.name,x,y-10,0,0.6) end
			if e==E.sel then
				g.setColor(1,0.9,0.2); g.rectangle("line",x-1,y-1,18,18)
				if d.kind=="light" and d.environment~=1 then
					local get=function(k) return tonumber(e.p[k] or d[k]) end
					local r=get("radius") or 64
					if d.spot==1 then
						local a,c=math.rad(get("angle") or 90),math.rad((get("cone") or 50)/2)
						g.line(x+8+math.cos(a-c)*r,y+8+math.sin(a-c)*r,x+8,y+8,x+8+math.cos(a+c)*r,y+8+math.sin(a+c)*r)
					else g.circle("line",x+8,y+8,r) end
				end
				local hx,hy=handle(e)
				if hx then g.setColor(0.3,1,0.4); g.rectangle("fill",hx-4,hy-4,8,8) end
				g.setColor(1,1,1)
			end
		end
	end
	-- the start point is shown as a faded player
	if E.sec==L.start then
		local f=R.forms.small or {}
		local imgName=f.image or (R.player and R.player.image) or "player.png"
		local ok,img=pcall(R.image,R.assetPath("assets/player",imgName))
		if ok and img then
			g.setColor(1,1,1,0.5)
			g.draw(img,g.newQuad(0,0,f.frame_w or 16,f.frame_h or 16,img:getDimensions()),L.sx*16,L.sy*16)
			g.setColor(1,1,1)
		end
	end
	for n=-3,3 do
		for key,id in pairs(S.layers[n] or {}) do
			local t=R.tiles[id]
			if t then g.setColor(1,1,1,n==(E.layer or 0) and 1 or 0.6); R.draw(t,key%65536*16,floor(key/65536)*16) end
		end
	end
	g.setColor(1,1,1)
	for key,id in pairs(S.front) do
		local t=R.tiles[id]
		if t then
			local x,y=key%65536*16,floor(key/65536)*16
			g.setColor(1,1,1,E.front and 1 or 0.7); g.draw(t.img,t.quads[1],x,y)
			if E.front then g.setColor(0.2,1,1,0.8); g.rectangle("line",x+1,y+1,14,14) end
		end
	end
	g.setColor(1,1,1)
	if E.sel then
		local named={}
		for _,o in ipairs(S.ents) do if o.p.name then named[o.p.name]=o end end
		local function links(from,r,gr,b,only)
			for k,v in pairs(from.p) do
				if k:match("^on_") then
					for _,out in ipairs(I.parse(v)) do
						local t=named[out.target]
						if t and (not only or t==only) then
							g.setColor(r,gr,b); g.line(from.x*16+8,from.y*16+8,t.x*16+8,t.y*16+8)
							g.circle("fill",t.x*16+8,t.y*16+8,3)
						end
					end
				end
			end
		end
		links(E.sel,0.3,1,0.3)
		for _,o in ipairs(S.ents) do if o~=E.sel then links(o,1,0.9,0.2,E.sel) end end
		g.setColor(1,1,1)
	end
	if E.fx then preview(now,w,h) end
	g.setColor(1,0.8,0.2,0.5)
	g.rectangle("fill",-8,0,8,sh); g.rectangle("fill",sw,0,8,sh); g.rectangle("fill",0,-8,sw,8); g.rectangle("fill",0,sh,sw,8)
	g.setColor(1,1,1)
	local x,y=snapped()
	if E.paste then
		g.setColor(1,1,1,0.6)
		for _,t in ipairs(E.clip.tiles) do
			local d=R.tiles[t[3]]
			if d then g.draw(d.img,d.quads[1],(floor(x)+t[1])*16,(floor(y)+t[2])*16) end
		end
		for _,e in ipairs(E.clip.ents) do
			local d=R.npcs[e.id]
			if d then g.draw(d.img,d.quads[1],(floor(x)+e.x)*16,(floor(y)+e.y)*16+16-d.fh) end
		end
		g.setColor(1,1,1); g.rectangle("line",floor(x)*16,floor(y)*16,E.clip.w*16,E.clip.h*16)
	elseif E.box then
		local bx,by=floor(x),floor(y)
		g.rectangle("line",min(bx,E.box.x)*16,min(by,E.box.y)*16,(abs(bx-E.box.x)+1)*16,(abs(by-E.box.y)+1)*16)
	elseif inWorld(love.mouse.getPosition()) then
		local d=(E.tool=="Paint" or E.tool=="Box" or E.tool=="Fill") and defs()[E.kind=="Tiles" and E.tile or E.npc]
		if d then
			g.setColor(1,1,1,0.45); g.draw(d.img,d.quads[1],x*16,y*16+16-d.fh); g.setColor(1,1,1)
		end
		g.rectangle("line",x*16,y*16,E.gsize,E.gsize)
	end
	g.pop()
	local function button(text,bx,by,bw,on)
		g.setColor(on and {0.85,0.6,0.15} or {0.2,0.2,0.27}); g.rectangle("fill",bx+1,by+1,bw-2,20)
		g.setColor(1,1,1); g.print(text,bx+6,by+4)
	end
	g.setColor(0.09,0.09,0.13)
	g.rectangle("fill",0,0,w,32); g.rectangle("fill",0,h-BOTTOM,w,BOTTOM)
	local toolbarW=w-120
	local bw=floor(toolbarW/#BAR)
	for i,t in ipairs(BAR) do
		local compact={Paint="P",Erase="Er",Box="Bx",Fill="F",Select="Sel",Copy="Cp",Line="Ln",Undo="U",Redo="R",Save="Sv",Test="T",Levels="Menu",Level="Lvl",Grid="G",["Zoom-"]="-",["Zoom+"]="+",Fg="Fg",FX="Fx",Help="?",Tileset="Ts",Assets="As",Reload="Rl"}
		local label=t=="Level" and (E.world and "World" or "Lvl") or t=="Grid" and "G "..E.gsize or t=="Levels" and "Menu" or t=="Tileset" and "Tiles" or t=="Assets" and "Data" or t=="Reload" and "Rld" or t
		if bw<48 then label=compact[t] or label end
		button(label,(i-1)*bw,5,bw,E.tool==t or (t=="FX" and E.fx) or (t=="Fg" and E.front))
	end
	button("Entity Report",w-116,5,116,EditorWindows.report.open)

	g.setColor(0.09,0.09,0.13); g.rectangle("fill",0,h-BOTTOM,w-W,BOTTOM)
	g.setColor(1,1,1); g.print(E.tool=="Line" and "Line tool: create floor / roof / wall collision · Shift locks X or Y axis · select to edit in floating window" or (E.world and "World map · nodes link levels via the World Node inspector · floating palettes" or "Floating palettes and settings · Entity Report lists every placed entity"),10,h-BOTTOM+8)
	button("Tiles Palette",8,h-BOTTOM+34,130,Pick.isOpen("Tiles"))
	button("Objects Palette",146,h-BOTTOM+34,138,Pick.isOpen("NPCs"))
	local function currentPreview(kind,id,xp)
		local d=id and (kind=="Tiles" and R.tiles[id] or R.npcs[id])
		if d then
			g.setColor(1,1,1); g.draw(d.img,d.quads[1],xp,h-BOTTOM+36,0,26/max(d.fw,d.fh))
			g.setColor(1,1,1); g.print(id,xp+32,h-BOTTOM+41)
		else g.setColor(0.7,0.7,0.75); g.print("(none selected)",xp,h-BOTTOM+41) end
	end
	currentPreview("Tiles",E.tile,300)
	currentPreview("NPCs",E.npc,510)
	g.setColor(0.72,0.72,0.78); g.print("Search checks all registered definitions; removing an icon from a tab never deletes the asset.",10,h-BOTTOM+78)
	if E.map then
		local px,py,pw,ph,s=minimap()
		g.setColor(0,0,0,0.7); g.rectangle("fill",px,py,pw,ph)
		g.setColor(0.7,0.6,0.45)
		for key in pairs(S.tiles) do g.rectangle("fill",px+(key%65536)*s,py+floor(key/65536)*s,max(1,s),max(1,s)) end
		g.setColor(1,0.4,0.6)
		for _,e in ipairs(S.ents) do g.rectangle("fill",px+e.x*s,py+e.y*s,2,2) end
		g.setScissor(px,py,pw,ph)
		g.setColor(1,1,1); g.rectangle("line",px+E.camx/16*s,py+E.camy/16*s,(w-W)/E.zoom/16*s,(h-BOTTOM-32)/E.zoom/16*s)
		g.setScissor()
	end
	local status=("%s%s  sec %d/%d  x %d y %d  %s  %s"):format(E.name,E.dirty and "*" or "",E.sec,#L.sections,floor(x),floor(y),E.paste and "Paste" or E.tool,E.msg)
	g.setColor(0,0,0,0.65); E.statusW=g.getFont():getWidth(status)+16; g.rectangle("fill",0,32,E.statusW,20)
	g.setColor(1,1,1); g.print(status,8,35)
	if E.help then
		g.setColor(0,0,0,0.93); g.rectangle("fill",30,60,w-60,#HELP*22+24)
		g.setColor(1,1,1)
		for i,t in ipairs(HELP) do g.printf(t,44,50+i*22,w-88) end
	end
	if E.input then
		g.setColor(0,0,0,0.92); g.rectangle("fill",w/2-200,h/2-30,400,60)
		g.setColor(1,1,1); g.print(E.input.label.." (Enter/Esc)",w/2-190,h/2-22); g.print(E.input.text.."_",w/2-190,h/2+2)
	end
	if not E.modal() then
		Pick.draw()
		if I.c then I.draw() end
		if LineInspector.active() then LineInspector.draw() end
		EditorWindows.draw({level=L,section=S,sectionIndex=E.sec,registry=R.npcs})
	end
	Tileset.draw()
	AssetEditor.draw()
end
function E.mousemoved(x,y,dx,dy)
	return EditorWindows.moved(x,y,dx,dy)
end
function E.windowrelease(x,y,b) EditorWindows.release(x,y,b) end
return E
