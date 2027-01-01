-- World map play: a walker moving between player_world_path nodes, level points,
-- roaming enemies, color switches and shared relays.
local R,V,Sh,C=require("src.res"),require("src.level"),require("src.shared"),require("src.cfg")
local Wd={}
local W
local T=16
local floor,min,max,abs=math.floor,math.min,math.max,math.abs
local cfg,walker,quad={},{},nil
function Wd.bind(api) W=api end

local function file(p) return love.filesystem.getInfo(p) and R.parse(p) or {} end
function Wd.load()
	cfg=file("assets/settings/world.txt")
	walker=file("assets/player/world.txt")
end
function Wd.cfg(k,d) local v=cfg[k]; if v==nil or v=="" then return d end; return v end
local function color(k,d,a)
	local r,g,b=tostring(Wd.cfg(k,d)):match("(%d+)%D+(%d+)%D+(%d+)")
	love.graphics.setColor((r or 255)/255,(g or 255)/255,(b or 255)/255,a or 1)
end

local NODE={map_path=true,map_level=true,map_start=true}
local function key(e,sec) return e.p.name or (sec.."_"..floor((e.x+e.w/2)/T).."_"..floor((e.y+e.h/2)/T)) end
local function center(e) return e.x+e.w/2,e.y+e.h/2 end
local function open(e) return not e.off and not e.dead and Sh.test(W.prop(e,"requires")) end

local function neighbors(node)
	local out={}
	local x,y=center(node)
	local reach=(tonumber(W.prop(node,"reach")) or tonumber(Wd.cfg("reach",1)))*T
	local links=","..tostring(W.prop(node,"links") or "")..","
	for _,e in ipairs(W.S().ents) do
		if e~=node and NODE[e.d.kind] then
			local ex,ey=center(e)
			local dx,dy=ex-x,ey-y
			local linked=(e.p.name and links:find(","..e.p.name..",",1,true))
				or (node.p.name and (","..tostring(W.prop(e,"links") or "")..","):find(","..node.p.name..",",1,true))
			local r=max(reach,(tonumber(W.prop(e,"reach")) or 1)*T)
			if linked or (abs(dy)<T*0.75 and abs(dx)>1 and abs(dx)<=r+4) or (abs(dx)<T*0.75 and abs(dy)>1 and abs(dy)<=r+4) then
				out[#out+1]={e=e,dx=dx,dy=dy,d=abs(dx)+abs(dy)}
			end
		end
	end
	return out
end

local DIRS={left={-1,0},right={1,0},up={0,-1},down={0,1}}
local function pick(node,dir)
	local d,best=DIRS[dir]
	for _,q in ipairs(neighbors(node)) do
		local along=q.dx*d[1]+q.dy*d[2]
		local across=abs(q.dx*d[2]-q.dy*d[1])
		if along>1 and along>=across and (not best or q.d<best.d) then best=q end
	end
	return best and best.e
end

-- look of the walker for the current state
local function look(k,d)
	local st=Wd.state
	if st then
		if Wd.override and Wd.override[k] then return Wd.override[k] end
		for _,s in ipairs(walker.sections or {}) do
			if s.id=="state_"..st and s[k]~=nil and s[k]~="" then return s[k] end
		end
	end
	local v=walker[k]
	if v==nil or v=="" then return d end
	return v
end

local function applyState(node)
	local state,over=W.prop(node,"state"),nil
	for _,e in ipairs(W.S().ents) do
		if not e.off and not e.dead and W.overlap(node,e) and e.d.map_state then
			state=state or e.d.map_state
			over={speed=e.d.map_speed,image=e.d.map_image,tint=e.d.map_tint}
		end
	end
	local x,y=center(node)
	local t=W.tileAt(floor(x/T),floor(y/T))
	if not state and t then state=t.map_state or (t.liquid==1 and "swim") or nil end
	Wd.state,Wd.override=state,over
end

local function camera()
	local P,S,G=W.P(),W.S(),W.G
	S.camx=max(0,min(P.x+P.w/2-G.vw/2,S.w*T-G.vw))
	S.camy=max(0,min(P.y+P.h/2-120,S.h*T-240))
end
local function place(node)
	local P=W.P()
	local x,y=center(node)
	P.x,P.y,P.vx,P.vy=x-P.w/2,y-P.h/2,0,0
end

function Wd.enterWorld()
	local S=W.S()
	Wd.at,Wd.to,Wd.from,Wd.pending=nil,nil,nil,nil
	Wd.anim,Wd.version=0,nil
	local saved=Sh.data.node
	local start
	for _,e in ipairs(S.ents) do
		if NODE[e.d.kind] then
			if saved and key(e,W.sec())==saved then Wd.at=e end
			if e.d.kind=="map_start" then start=e end
		end
		if e.d.kind=="map_roamer" then
			if Sh.get("gone:"..key(e,W.sec())) then e.dead=true end
		end
	end
	Wd.at=Wd.at or start
	if not Wd.at then
		for _,e in ipairs(S.ents) do if NODE[e.d.kind] then Wd.at=e; break end end
	end
	if Wd.at then place(Wd.at); applyState(Wd.at) end
	camera()
end

local function enterLevel(e,roamer)
	local level=tostring(W.prop(e,"level") or "")
	if level=="" or not Wd.levelExists(level) then W.note("Level not found: "..level); return end
	Sh.data.node=key(Wd.at,W.sec())
	C.sfx(nil~=walker.sound_enter and "enter" or "warp",nil,tostring(look("sound_enter","level_enter")))
	W.goLevel(level,{node=Sh.data.node,level=level,roamer=roamer and key(roamer,W.sec()),unlock=e.p.unlock or e.d.unlock})
end
function Wd.levelExists(n)
	local m=V.mode
	V.mode="level"
	local ok=V.exists(n)
	V.mode=m
	return ok
end

local function moveRoamers()
	for _,e in ipairs(W.S().ents) do
		if e.d.kind=="map_roamer" and not e.dead and not e.off then
			e.turn=(e.turn or 0)+1
			local here
			for _,n in ipairs(W.S().ents) do
				if NODE[n.d.kind] and W.overlap(n,{x=e.x+e.w/2-1,y=e.y+e.h-9,w=2,h=2}) then here=n end
			end
			if here and e.turn%max(1,tonumber(W.prop(e,"every")) or 1)==0 then
				local list={}
				for _,q in ipairs(neighbors(here)) do if open(q.e) and q.e.d.kind=="map_path" then list[#list+1]=q.e end end
				if #list>0 then e.goal=list[love.math.random(#list)] end
			end
		end
	end
end

function Wd.update(dt)
	local P=W.P()
	local e=Wd.at
	for _,r in ipairs(W.S().ents) do
		if r.d.kind=="map_roamer" and r.goal then
			local gx,gy=center(r.goal)
			local dx,dy=gx-(r.x+r.w/2),gy+8-(r.y+r.h)
			local d=math.sqrt(dx*dx+dy*dy)
			local s=(tonumber(W.prop(r,"speed")) or 48)*dt
			if d<=s then r.x,r.y,r.goal=r.x+dx,r.y+dy,nil else r.x,r.y=r.x+dx/d*s,r.y+dy/d*s end
		end
	end
	if not e then return end
	if Wd.to then
		local tx,ty=center(Wd.to)
		local dx,dy=tx-(P.x+P.w/2),ty-(P.y+P.h/2)
		local d=math.sqrt(dx*dx+dy*dy)
		local speed=tonumber(W.prop(Wd.to,"speed")) or tonumber(look("speed",80))
		if d<=speed*dt then
			W.emit(Wd.at,"leave")
			Wd.from,Wd.at,Wd.to=Wd.at,Wd.to,nil
			place(Wd.at)
			applyState(Wd.at)
			W.emit(Wd.at,"enter")
			Sh.data.node=key(Wd.at,W.sec())
		else
			P.x,P.y=P.x+dx/d*speed*dt,P.y+dy/d*speed*dt
			if dx~=0 then P.face=dx>0 and 1 or -1 end
		end
		Wd.anim=Wd.anim+dt
	else
		for _,r in ipairs(W.S().ents) do
			if r.d.kind=="map_roamer" and not r.dead and not r.off and not r.goal and W.overlap(P,r) then
				return enterLevel(r,r)
			end
		end
		for name in pairs(DIRS) do
			if W.held(name) then
				local n=pick(e,name)
				local stuck=tonumber(Wd.cfg("block_uncleared",1))==1 and e.d.kind=="map_level"
					and not Sh.get("cleared:"..tostring(W.prop(e,"level"))) and Wd.from and n~=Wd.from
				if n and open(n) and not stuck then
					Wd.to=n
					moveRoamers()
					C.sfx("map_move",nil,tostring(look("sound_move","none")))
				elseif not Wd.bumped then
					C.sfx("map_blocked",nil,tostring(look("sound_blocked","bump")))
				end
				Wd.bumped=true
				camera()
				return
			end
		end
		Wd.bumped=false
	end
	camera()
end

function Wd.key(k,keys)
	if (k==keys.jump or k=="return") and Wd.at and not Wd.to and Wd.at.d.kind=="map_level" then
		enterLevel(Wd.at)
	end
end

-- Runs in levels and worlds: color switches, color blocks and shared relays.
function Wd.logic(ents)
	local P=W.P()
	for _,e in ipairs(ents) do
		local kind=e.d.kind
		if kind=="color_switch" and not e.off then
			local flag="switch_"..tostring(W.prop(e,"color") or "red")
			if not e.coloured then e.coloured=true; W.recolor(e,Wd.cfg("color_"..tostring(W.prop(e,"color") or "red"),"255,90,90")) end
			local touch=W.overlap(P,e)
			if touch and not e.touching then
				if tostring(W.prop(e,"mode") or "toggle")=="on" then Sh.set(flag,true) else Sh.toggle(flag) end
				C.sfx("switch",e,"message_pop_up")
				W.emit(e,Sh.get(flag) and "on" or "off")
			end
			e.touching=touch
		elseif kind=="color_block" then
			if not e.coloured then e.coloured=true; W.recolor(e,Wd.cfg("color_"..tostring(W.prop(e,"color") or "red"),"255,90,90")) end
			local on=Sh.get("switch_"..tostring(W.prop(e,"color") or "red"))
			if tonumber(W.prop(e,"invert"))==1 then on=not on end
			e.off,e.solidBody=not on,on
		elseif kind=="relay" then
			local v=Sh.test(W.prop(e,"requires"))
			if v~=e.value then e.value=v; W.emit(e,v and "true" or "false") end
		end
	end
end

function Wd.draw(now)
	local g=love.graphics
	local S=W.S()
	-- outlines for inactive color blocks
	for _,e in ipairs(S.ents) do
		if e.d.kind=="color_block" and e.off then
			color("color_"..tostring(W.prop(e,"color") or "red"),"255,90,90",0.5)
			g.rectangle("line",e.x+0.5,e.y+0.5,e.w-1,e.h-1)
		end
	end
	g.setColor(1,1,1)
	if not W.G.worldMode then return end
	if tonumber(Wd.cfg("show_paths",1))==1 then
		for _,e in ipairs(S.ents) do
			if NODE[e.d.kind] and open(e) then
				local x,y=center(e)
				for _,q in ipairs(neighbors(e)) do
					if open(q.e) then color("path_color","250,230,160",0.8); g.setLineWidth(3); g.line(x,y,x+q.dx,y+q.dy) end
				end
			end
		end
		g.setLineWidth(1)
		for _,e in ipairs(S.ents) do
			if NODE[e.d.kind] then
				local x,y=center(e)
				local hidden=tonumber(W.prop(e,"hidden"))==1
				if open(e) or not hidden then
					if e.d.kind=="map_level" then
						local done=Sh.get("cleared:"..tostring(W.prop(e,"level")))
						if not open(e) then color("locked_color","120,120,120")
						elseif done then color("cleared_color","90,220,120")
						else color("color_red","255,90,90") end
						g.circle("fill",x,y,6); g.setColor(0,0,0); g.circle("line",x,y,6)
						g.setColor(1,1,1); g.circle("fill",x,y,2+math.sin(now*4)*(done and 0 or 0.7))
					elseif open(e) then
						color("path_color","250,230,160"); g.circle("fill",x,y,3)
					end
				end
			end
		end
	end
	g.setColor(1,1,1)
	for _,e in ipairs(S.ents) do
		if e.d.kind=="map_roamer" and not e.dead and not e.off then
			local d=e.d
			g.draw(d.img,d.quads[floor(now*(d.fps or 4))%#d.quads+1],floor(e.x+e.w/2),floor(e.y+e.h),0,1,1,d.fw/2,d.fh)
		end
	end
	-- the walker
	local P=W.P()
	local path=tostring(look("image","player.png"))
	if not path:find("/") then
		path=love.filesystem.getInfo("assets/player/"..path) and "assets/player/"..path or "assets/"..path
	end
	if not love.filesystem.getInfo(path) then return end
	local img=R.image(path)
	local fw,fh=tonumber(look("frame_w",16)),tonumber(look("frame_h",15))
	local frames=max(1,tonumber(look("frames",4)))
	local f=(Wd.to or Wd.state) and floor(Wd.anim*tonumber(look("fps",8)))%frames or 0
	quad=quad or g.newQuad(0,0,1,1,img:getDimensions())
	quad:setViewport(tonumber(look("frame_x",0))+f*fw,tonumber(look("frame_y",0)),fw,fh,img:getDimensions())
	local r,gr,b=tostring(look("tint","255,255,255")):match("(%d+)%D+(%d+)%D+(%d+)")
	g.setColor((r or 255)/255,(gr or 255)/255,(b or 255)/255)
	local sc=tonumber(look("scale",1))
	g.draw(img,quad,floor(P.x+P.w/2+tonumber(look("offset_x",0))),floor(P.y+P.h/2+tonumber(look("offset_y",-4))),
		0,(P.face or 1)*sc,sc,fw/2,fh/2)
	g.setColor(1,1,1)
end

function Wd.title()
	if Wd.at and Wd.at.d.kind=="map_level" and not Wd.to then
		return tostring(W.prop(Wd.at,"title") or ("Level "..tostring(W.prop(Wd.at,"level") or "?")))
	end
end
function Wd.hud()
	local g=love.graphics
	local G=W.G
	g.setColor(0,0,0,0.6); g.rectangle("fill",0,0,G.vw,16)
	g.setColor(1,1,1)
	g.print(("LIVES %d   COINS %d   SCORE %d"):format(G.lives,G.coins,G.score),4,1)
end
return Wd
