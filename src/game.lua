local R,V,F,I=require("src.res"),require("src.level"),require("src.fx"),require("src.inspector")
local C=require("src.cfg")
local LineCollision=require("src.linecollision")
local G={vw=256,state="title",score=0,coins=0,lives=3}
local T=16
local cfg,phys,L,secs,S,P,time,wait,check,note,noteT
local stopAllAmbient
local floor,min,max,abs=math.floor,math.min,math.max,math.abs
local O=require("src.options")
local postShader
local POST={blur=1,wave=2,underwater=3,pixel=4}

local Sm,It,Wd,Sh=require("src.smbx"),require("src.items"),require("src.world"),require("src.shared")
local function postFx(p)
	if not p then return end
	local profile=(R.postprocessing and R.postprocessing[tostring(p.profile or "default")]) or {}
	local effect=p.effect or profile.effect
	if not POST[effect] or tonumber(profile.enabled)==0 then return end
	postShader=postShader or love.graphics.newShader([[
		extern number mode, strength, time, angle;
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc){
			vec2 d = vec2(cos(angle), sin(angle));
			if (mode < 1.5) {
				vec4 sum = vec4(0.0);
				for (int i=-3;i<=3;i++) sum += Texel(tex, uv + d*float(i)*0.003*strength);
				return sum/7.0*color;
			}
			if (mode > 3.5) return Texel(tex, (floor(uv*vec2(256.0,240.0)/(1.0+strength*3.0))+0.5)*(1.0+strength*3.0)/vec2(256.0,240.0))*color;
			vec2 side = vec2(-d.y, d.x);
			uv += side*sin(dot(uv,d)*30.0+time*4.0)*0.006*strength;
			vec4 c = Texel(tex, uv)*color;
			if (mode > 2.5) c.rgb *= vec3(0.6,0.85,1.15);
			return c;
		}
	]])
	local function value(k,default)
		return tonumber(p[k]) or tonumber(profile[k]) or default
	end
	local function send(k,v)
		if postShader:hasUniform(k) then postShader:send(k,v) end
	end
	send("mode",POST[effect])
	send("strength",value("strength",1))
	send("angle",math.rad(value("angle",0)))
	send("time",love.timer.getTime())
	love.graphics.setShader(postShader)
end

local Waves=require("src.waves")
local hole

local function holeShader(cx,cy,radius,k)
	hole=hole or love.graphics.newShader([[
		extern vec2 centre;
		extern number radius;
		extern number scale;
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc){
			vec2 p = floor(sc/scale);
			float d = distance(p, centre);
			if (d < radius-4.0 || (d < radius && mod(p.x+p.y,2.0) < 1.0)) discard;
			return Texel(tex,uv)*color;
		}
	]])
	hole:send("centre",{cx,cy})
	hole:send("radius",radius)
	hole:send("scale",k)
	love.graphics.setShader(hole)
end

local function view()
	G.vw=max(256,min(480,floor(240*love.graphics.getWidth()/love.graphics.getHeight())))
end

local Light,Parts=require("src.light"),require("src.particles")

local function fx(name,x,y,vx,vy)
	local first=#S.fx+1
	Parts.spawn(S.fx,name,x,y)
	for i=first,#S.fx do
		local p=S.fx[i]
		p.vx=p.vx+(vx or 0)
		p.vy=p.vy+(vy or 0)
	end
end

local queue,cv={}
local AI=require("src.ai")
local M=require("src.moves")
local pickup
local rules={}

local function stateOption(state,key)
	local f=P and P.f or {}
	local s=R.states[state] or {}
	local value=f[state.."_"..key]
	if value==nil then value=s[key] end
	return value
end

local function stateFx(n,fallbackSound)
	if not n then return end
	local sound=stateOption(n,"sound")
	if sound==nil or sound=="" then sound=fallbackSound end

	if sound and sound~="" and sound~="none" then
		R.play(tostring(sound))
	end

	if not P then return end
	P.lastStateFx=n
	if not S then return end

	local particle=stateOption(n,"particle") or stateOption(n,"particles")
	if particle and particle~="none" then
		local x=P.x+P.w/2+(tonumber(stateOption(n,"particle_x")) or 0)
		local y=P.y+P.h/2+(tonumber(stateOption(n,"particle_y")) or 0)
		for name in tostring(particle):gmatch("[^,%s]+") do
			Parts.spawn(S.fx,name,x,y)
		end
	end

	local shake=tonumber(stateOption(n,"shake")) or 0
	if shake>0 then
		F.shake(
			shake,
			tonumber(stateOption(n,"shake_frequency")) or 28,
			tonumber(stateOption(n,"shake_duration")) or 0.3
		)
	end
end

local function playerState()
	if not P then return "idle" end
	if P.dying or G.state=="dead" then return "die" end

	if P.warp then
		if P.warp.style=="door" then return "warp_door"
		elseif P.warp.style=="instant" or P.warp.style=="teleport" then return "warp_teleport"
		else return "warp_pipe" end
	end

	if P.hurtTimer and P.hurtTimer>0 then return "hurt" end
	if P.pose then return "goal_pose" end
	if P.goal then return "goal" end
	if P.pound then return "ground_pound" end
	if P.wallJump and P.wallJump>0 then return "wall_jump" end
	if P.wall then return "wall_slide" end

	if P.actionTimer and P.actionTimer>0 then
		return P.actionState or "attack"
	end

	if (P.twirl or 0)>0 or P.wild or P.spinJump then return "twirl" end
	if P.shell then return P.sliding and "shell_sliding" or "shell_moving" end
	if P.duck then return "crouch" end
	if P.climbing then return "climb" end
	if P.sliding then return "slide" end
	if P.wet then return "swim" end
	if P.leafGliding then return "leaf_glide" end

	if not P.ground then
		if P.f.fly==1 and P.flight and P.flight>0 then return "fly" end
		return P.vy<0 and "jump" or "fall"
	end

local walkSpeed=phys and tonumber(phys.walk_speed) or 90

if P.runTurnTimer and P.runTurnTimer>0
	and abs(P.vx)>walkSpeed+5 then
	return "run_turn"
end

if abs(P.vx)>walkSpeed+5 then return "run" end
	if abs(P.vx)>5 then return "walk" end
	return "idle"
end

local function syncPlayerState(dt)
	if not P then return end
	local name=playerState()

	if P.visualState~=name then
		P.visualState=name
		P.stateTime=0

		-- Some moves already play their entry effect directly.
		-- Avoid playing that same effect twice.
		if P.lastStateFx~=name then
			stateFx(name)
		end
	else
		P.stateTime=(P.stateTime or 0)+dt
	end

	P.lastStateFx=nil

	-- Optional continuous particle emitter for the current movement.
	local emit=stateOption(name,"emit")
	if emit and emit~="" and S then
		P.stateEmitters=P.stateEmitters or {}
		P.stateEmitters[name]=P.stateEmitters[name] or {}
		local x=P.x+(tonumber(stateOption(name,"emit_x")) or 0)
		local y=P.y+(tonumber(stateOption(name,"emit_y")) or 0)
		local rate=tonumber(stateOption(name,"emit_rate")) or 5

		Parts.emit(
			S.fx,
			P.stateEmitters[name],
			tostring(emit),
			rate,
			dt,
			x,y,P.w,P.h
		)
	end
end

local playerSpriteCache={}
R.onReload(function() playerSpriteCache={} end)

local function playerSprite(f,state)
	local isDeath=state=="die"

	-- Death has its own profile, instead of inheriting the current form.
	local profile=isDeath and (R.death or {}) or (R.states[state] or {})

	local function option(key,default)
		local value
		if not isDeath then
			value=f[state.."_"..key]
		end
		if value==nil then value=profile[key] end
		if value==nil then value=default end
		return value
	end

	local rp=R.player or {}
	local defaultImage=isDeath
		and (profile.image or rp.image)
		or (f.image or rp.image)

	local imageName=option("image",defaultImage) or "player.png"
	local imgPath=R.assetPath("assets/player",imageName)
	if not love.filesystem.getInfo(imgPath) then
		local alt=R.assetPath("assets",imageName)
		if love.filesystem.getInfo(alt) then imgPath=alt end
	end
	local ok,img=pcall(R.image,imgPath)
	if not ok or not img then ok,img=pcall(R.image,R.assetPath("assets/player","player.png")) end
	assert(img,"player image not found: "..tostring(imageName))

	local defaultFW=isDeath and 16 or (f.frame_w or 16)
	local defaultFH=isDeath and 16 or (f.frame_h or 16)
	local fw=tonumber(option("frame_w",defaultFW)) or defaultFW
	local fh=tonumber(option("frame_h",defaultFH)) or defaultFH

	local defaultX=isDeath and 0 or (f.x or 0)
	local defaultY=isDeath and 0 or (f.y or 0)
	local x=tonumber(option("x",defaultX)) or defaultX
	local y=tonumber(option("y",defaultY)) or defaultY
	local iw,ih=img:getDimensions()

	local available=max(1,floor((iw-x)/fw))
	local defaultFrames=isDeath and available or (f.frames or (R.player and R.player.frames))
	local count=tonumber(option("frames",defaultFrames)) or available
	count=max(1,min(floor(count),available))

	local cacheKey=table.concat({
		tostring(img),
		fw,
		fh,
		x,
		y,
		count
	},"|")

	local sprite=playerSpriteCache[cacheKey]

	if not sprite then
		sprite={
			img=img,
			quads={},
			fw=fw,
			fh=fh
		}

		for i=0,count-1 do
			sprite.quads[i+1]=love.graphics.newQuad(
				x+i*fw,
				y,
				fw,
				fh,
				iw,
				ih
			)
		end

		playerSpriteCache[cacheKey]=sprite
	end

	local fallback={
		idle=f.idle or f.walk or "0",
		walk=f.walk or f.idle or "0",
		run=f.run or f.walk or "0",
		run_turn=f.run_turn or f.run or f.walk or "0",
		crouch=f.crouch or f.idle or "0",
		slide=f.slide or f.walk or "0",
		swim=f.swim or f.walk or "0",
		climb=f.climb or f.walk or "0",
		jump=f.jump or "0",
		fall=f.fall or f.jump or "0",
		wall_slide=f.wall_slide or f.fall or f.jump or "0",
		fly=f.fly_animation or f.jump or "0",
		wall_jump=f.wall_jump or f.jump or "0",
		twirl=f.twirl or f.jump or "0",
		ground_pound=f.ground_pound or f.jump or "0",
		ground_pound_impact=f.ground_pound_impact or f.jump or "0",
		attack=f.attack or f.run or f.walk or "0",
		tail_attack=f.tail_attack or f.attack or f.walk or "0",
		shell=f.shell_animation or f.walk or "0",
		shell_moving=f.shell_moving or f.shell_animation or f.walk or "0",
		shell_sliding=f.shell_sliding or f.shell_animation or f.run or f.walk or "0",
		warp_door=f.warp_door or f.warp or f.idle or "0",
		warp_pipe=f.warp_pipe or f.idle or "0",
		warp_teleport=f.warp_teleport or f.warp or f.idle or "0",
		goal=f.goal or f.walk or "0",
		goal_pose=f.goal_pose or f.pose or f.idle or "0",
		hurt=f.hurt or f.idle or "0",
		leaf_glide=f.fly_animation or f.jump or "0",
		fly=f.fly_animation or f.jump or "0",
		die=profile.animation or "0"
	}

	local list=option("animation",nil)

	-- Never use f.die, f.hurt or f.idle for the death animation.
	if list==nil and not isDeath and type(f[state])=="string" then
		list=f[state]
	end
	list=list or fallback[state] or "0"

	local sequence={}
	for token in tostring(list):gmatch("[^,%s]+") do
		local frame=tonumber(token)
		if frame then sequence[#sequence+1]=frame end
	end
	if #sequence==0 then sequence[1]=0 end

	local defaultScale=isDeath and 1 or (f.scale or 1)
	local scale=tonumber(option("scale",defaultScale)) or defaultScale
	local sx=tonumber(option("scale_x",scale)) or scale
	local sy=tonumber(option("scale_y",scale)) or scale

	local defaultTint=isDeath
		and (profile.tint or "255,255,255")
		or (P.tint or f.tint or "255,255,255")

	return sprite,sequence,
		tonumber(option("fps",6)) or 6,
		sx,sy,
		tonumber(option("offset_x",0)) or 0,
		tonumber(option("offset_y",0)) or 0,
		math.rad(tonumber(option("rotation",0)) or 0),
		tonumber(option("origin_x",fw/2)) or fw/2,
		tonumber(option("origin_y",fh)) or fh,
		option("tint",defaultTint),
		tonumber(option("alpha",1)) or 1
end

-- Outputs look like: on_killed=door.enable,spawner.spawn(coin):2!
local function emit(e,event)
	local list=e and (e.p["on_"..event] or e.d["on_"..event])
	if not list then return end
	for n,o in ipairs(I.parse(list)) do
		local id=event..n
		if not (o.once and e.fired and e.fired[id]) then
			e.fired=e.fired or {}
			e.fired[id]=true
			table.insert(queue,{
				t=tonumber(o.delay) or 0,
				name=o.target,
				input=o.input,
				param=o.param~="" and o.param or nil
			})
		end
	end
end

local function autopilot(script)
	P.auto={}
	for act,t in tostring(script):gmatch("(%a+):?([%d%.]*)") do
		table.insert(P.auto,{act,tonumber(t) or 0.1})
	end
end

local function down(code)
	if not P.auto then return love.keyboard.isDown(code) end
	local step=P.auto[1]
	return step~=nil and cfg.keys[step[1]]==code
end

local NUMERIC={}
for k in ("emit_rate charge segments delay respawn on_time off_time power flight height throw_x throw_y hop_every gravity life light_radius light_brightness light_flicker speed jump damage every duration radius fuse shake length spin hp size timer wave amplitude frequency force zoom angle walk pose period ampx ampy count loop once range rise stay hide offset shoot rate uses coins respawn volume pitch current_x current_y drag swim start_level walk_speed slide_speed points time_points fireworks life_top start_angle min_angle max_angle distance orbit_distance direction"):gmatch("%a+") do
	NUMERIC[k]=true
end

local function prop(e,k)
	local v=e.p[k]
	if v==nil then v=e.d[k] end
	local n=tonumber(v)
	if n then return n end
	if NUMERIC[k] then return tonumber(e.d[k]) end
	return v
end

local function make(id,x,y,p)
	local d=R.npcs[id]
	if not d then return end

	local e={d=d,p=p or {},x=x,y=y,t=0,vy=0}
	e.w,e.h=d.w or 14,d.h or 14

	if d.kind=="trigger" then
		e.w,e.h=(tonumber(e.p.tw) or tonumber(d.tw) or 1)*T,
			(tonumber(e.p.th) or tonumber(d.th) or 1)*T
	end

	e.base,e.vx=y,-(prop(e,"speed") or 0)
	e.hp,e.size=prop(e,"hp"),prop(e,"size") or 1

	if d.kind~="trigger" then
		if d.stacked==1 then e.h=2+12*(e.hp or 1) end
		e.w,e.h=e.w*e.size,e.h*e.size
	end

	local ai=e.p.ai or d.ai
	e.solidBody=ai=="flop" or (d.kind=="switch" and (e.p.effect or d.effect)=="pow")
	return e
end

local function build(src)
	local s={
		track={},water={},donuts={},fx={},physicsTiles={},walls={},secretTiles={},
		free=src.free==1,tiles={},ents={},loot={},bumps={},bumpAnim={},paths={},
		camx=0,camy=0,zoom=1,angle=0,zoomTarget=1,angleTarget=0,cameraEase=0.8,
		w=src.width,h=src.height,auto=0,speed=tonumber(src.autoscroll) or 0,
		speed_y=tonumber(src.autoscroll_y) or 0,music=src.music,bg=src.bg,
		frontParallax=src.front_parallax
	}

	for k,v in pairs(src.tiles) do s.tiles[k]=v end
	s.layers=src.layers or {}
	s.slopeLines={}

	for _,lineData in ipairs(src.slopeLines or {}) do
		local line={
			x1=tonumber(lineData.x1),
			y1=tonumber(lineData.y1),
			x2=tonumber(lineData.x2),
			y2=tonumber(lineData.y2)
		}
		for k,v in pairs(lineData.props or {}) do
			line[k]=tonumber(v) or v
		end
		line.enabled=line.enabled==nil and 1 or line.enabled
		line.solid=line.solid==nil and 1 or line.solid
		line.one_way=line.one_way==nil and 1 or line.one_way

		if line.ice==1 then
			if line.friction==nil or line.friction==1 then line.friction=0.18 end
			if line.accel==nil or line.accel==1 then line.accel=0.72 end
		end

		local dx,dy=line.x2-line.x1,line.y2-line.y1
		if line.x1 and line.y1 and line.x2 and line.y2 and (math.abs(dx)>0.001 or math.abs(dy)>0.001) then
			line._collisionLine=true
			if math.abs(dx)>0.001 then
				local gradient=dy/dx
				line.slope=gradient<0 and 1 or (gradient>0 and -1 or 0)
			else
				line.slope=0
			end
			if tonumber(line.slope_gravity)==0 then line.slope=0 end
			s.slopeLines[#s.slopeLines+1]=line
		end
	end

	-- Front tiles are grouped into connected fake walls that fade together.
	s.front,s.walls={},{}
	for k,v in pairs(src.front or {}) do s.front[k]=v end
	local seen={}

	for k in pairs(s.front) do
		if not seen[k] then
			local wall={alpha=1,keys={}}
			local stack={k}
			seen[k]=true

			while #stack>0 do
				local c=table.remove(stack)
				wall.keys[#wall.keys+1]=c
				for _,n in ipairs({c-1,c+1,c-65536,c+65536}) do
					if s.front[n] and not seen[n] then
						seen[n]=true
						stack[#stack+1]=n
					end
				end
			end

			s.walls[#s.walls+1]=wall
		end
	end

	for _,n in ipairs(src.ents) do
		local d=R.npcs[n.id]
		if d then
			local key=V.key(n.x,n.y)
			local t=R.tiles[s.tiles[key]]

			if d.camtrack==1 then
				table.insert(s.track,{
					x=n.x*T+8,
					y=n.y*T+8,
					speed=tonumber(n.p.speed),
					wait=tonumber(n.p.wait) or 0,
					order=tonumber(n.p.order) or (#s.track+1)
				})
			elseif d.kind=="node" then
				local name=n.p.path or ""
				s.paths[name]=s.paths[name] or {}
				table.insert(s.paths[name],{x=n.x*T+8,y=n.y*T+8})
			elseif d.mover==1 then
				if t then
					local e=make(n.id,n.x*T,n.y*T,n.p)
					e.tile,e.w,e.h=t,T,T
					s.tiles[key]=nil
					table.insert(s.ents,e)
				end
			elseif t and (t.container==1 or t.breakable==1) and d.kind~="trigger" and d.kind~="light" then
				s.loot[key]={id=n.id,p=n.p,count=tonumber(n.p.count) or 1,next=s.loot[key]}
			else
				local e=make(n.id,n.x*T,n.y*T,n.p)
				if d.action=="tide" then e.t=0 end
				if d.kind~="trigger" then
					e.x,e.y=e.x+(T-e.w)/2,e.y+T-e.h
					e.base=e.y
				end
				table.insert(s.ents,e)
				if d.action=="swim" or d.action=="body" then table.insert(s.water,e) end
				if tonumber(n.p.start_off)==1 then e.off=true end

				-- Plants stay anchored to the pipe mouth they were placed against.
				if d.ai=="plant" then
					local dir=n.p.dir or d.dir or "up"
					local off=tonumber(n.p.offset)
					if not off then
						local below=R.tiles[s.tiles[V.key(n.x,n.y+(dir=="down" and -1 or 1))]]
						off=(dir=="up" or dir=="down") and below and (below.pipe=="left" and 8 or below.pipe=="right" and -8) or 0
					end
					e.dir,e.ext,e.clock,e.state,e.hidden=dir,0,0,"hidden",true
					e.ax,e.ay=n.x*T+8,n.y*T+8
					if dir=="up" then
						e.ax,e.ay=e.ax+off,e.ay+8
					elseif dir=="down" then
						e.ax,e.ay=e.ax+off,e.ay-8
					elseif dir=="left" then
						e.ax,e.ay=e.ax+8,e.ay+off
					else
						e.ax,e.ay=e.ax-8,e.ay+off
					end
					e.x,e.y,e.w,e.h=e.ax,e.ay,0,0
				end
			end
		end
	end

	table.sort(s.track,function(a,b) return a.order<b.order end)
	return s
end

local function prepare(s)
	for _,e in ipairs(s.ents) do
		if tonumber(e.p.start_hidden)==1 then e.off=true end

		if e.d.action=="hide" then
			e.veil={}
			for tx=floor(e.x/T),floor((e.x+e.w-1)/T) do
				for ty=floor(e.y/T),floor((e.y+e.h-1)/T) do
					local k=V.key(tx,ty)
					if s.tiles[k] then
						s.veil=s.veil or {}
						s.veil[k],s.tiles[k]=s.tiles[k],nil
						e.veil[#e.veil+1]=k
					end
				end
			end
		end

		if e.d.action=="secret" then
			for tx=floor(e.x/T),floor((e.x+e.w-1)/T) do
				for ty=floor(e.y/T),floor((e.y+e.h-1)/T) do
					local k=V.key(tx,ty)
					if s.tiles[k] then
						s.front[k],s.tiles[k]=s.tiles[k],nil
						s.secretTiles[k]=true
					end
				end
			end
		end
	end

	-- A circular reveal is evaluated once for each connected secret-wall mass,
	-- not independently for every tile or trigger rectangle.
	local seen={}

	for first in pairs(s.secretTiles) do
		if not seen[first] then
			local wall={alpha=1,keys={}}
			local stack={first}
			seen[first]=true

			while #stack>0 do
				local key=table.remove(stack)
				wall.keys[#wall.keys+1]=key
				for _,near in ipairs({key-1,key+1,key-65536,key+65536}) do
					if s.secretTiles[near] and not seen[near] then
						seen[near]=true
						stack[#stack+1]=near
					end
				end
			end

			s.walls[#s.walls+1]=wall
		end
	end
end

local function setForm(name)
	local f=R.forms[name]
	if not f then return end

	-- A giant may not appear inside walls it cannot break.
	if f.mega==1 and S then
		for ty=math.floor((P.y+P.h-f.h)/T),math.floor((P.y+P.h-1)/T) do
			for tx=math.floor(P.x/T),math.floor((P.x+f.w-1)/T) do
				local t=R.tiles[S.tiles[V.key(tx,ty)]]
				if t and t.solid==1 and t.breakable~=1 then return end
			end
		end
	end

	P.formTime=f.duration
	P.shell=nil
	P.y=P.y+P.h-(f.h or 14)
	P.duck=false
	P.duckHeight=nil
	P.form,P.f,P.w,P.h=name,f,f.w or 12,f.h or 14
end

local function enter(i,x,y)
	stopAllAmbient()
	S,P.section,P.hold=secs[i],i,nil
	P.pound,P.tongue=nil,nil
	if P.mount then P.mount.tongue=nil end
	P.x,P.y,P.vx,P.vy=x,y+T-P.h,0,0
	S.camx=max(0,min(x-G.vw/2+16,S.w*T-G.vw))
	R.song(P.star>0 and C.song("star") or S.music)
end

function G.start(name,form,test)
	G.name,G.test=name,test
	R.setZone(nil)
	view()
	L=V.load(name)
	local rp=R.assetPath("assets/gameplay",tostring(L.rules or "default")..".txt")
	rules=love.filesystem.getInfo(rp) and R.parse(rp) or {}
	phys={}
	for k,v in pairs(R.physics) do phys[k]=v end
	for k,v in pairs(rules) do phys[k]=v end
	Sm.load(); Wd.load(); Sm.apply(phys,rules)
	G.worldMode=V.mode=="world"
	G.keys=0
	secs={}
	for i,s in ipairs(L.sections) do secs[i]=build(s) end
	time,noteT=L.time,0
	S=nil
	local mount=G.carry
	G.carry,G.counts=nil,G.counts or {}
	P={x=0,y=0,h=14,vx=0,vy=0,face=1,inv=0,star=0,anim=0,combo=0,spin=0,flip=0}
	M.reset(P)
	P.mount=mount
	setForm(form or "small")
	G.state,R.current="play",nil
	queue={}

	local c=check or G.startAt
	local placed
	if not c then c={i=L.start,x=L.sx,y=L.sy} end
	F.shakeReset()

	for i,s in ipairs(secs) do
		for _,e in ipairs(s.ents) do
			emit(e,"start")
			if not check and not G.startAt and e.d.kind=="start" then
				local here={i=i,x=floor((e.x+e.w/2)/T),y=floor((e.y+e.h-1)/T)}
				if G.startName and e.p.name==G.startName then
					c,placed=here,"named"
				elseif placed~="named" and (not placed or i==L.start) then
					c,placed=here,true
				end
			end
		end
	end

	for _,s in ipairs(secs) do prepare(s) end
	It.snapshot(secs)
	enter(secs[c.i] and c.i or 1,c.x*T+2,c.y*T)
	if G.worldMode then
		local want=Sh.data.section
		if want and secs[want] and want~=P.section then enter(want,32,32) end
		Wd.enterWorld()
	end
end

function G.begin(name,test)
	local defaults=R.gameplay.default or {}
	local gameOptions={lives=3,coins_per_life=100,timer_rate=2.5,first_level=1}

	for _,section in ipairs(defaults.sections or {}) do
		if section.id=="game" then
			for k,v in pairs(section) do
				if k~="id" then gameOptions[k]=v end
			end
		end
	end

	cfg={game=gameOptions,keys=O.keys}
	G.score,G.coins,G.lives,check=0,0,tonumber(cfg.game.lives) or 3,nil
	G.counts,G.carry,G.reserve={},nil,nil
	G.ctx,G.worldName=nil,nil
	Sh.reset(); Wd.load()
	if not name then
		local w=tostring(Wd.cfg("start_world",""))
		V.mode="world"
		if w~="" and V.exists(w) then name=w else V.mode="level" end
	end
	local form="small"
	if V.mode=="world" then
		G.worldName=name
		if not test and Sh.load(name) then
			G.lives=max(1,tonumber(Sh.data.lives) or G.lives)
			G.coins,G.score=tonumber(Sh.data.coins) or 0,tonumber(Sh.data.score) or 0
			form=tostring(Sh.data.form or "small")
		end
	end
	G.start(name or tostring(cfg.game.first_level or 1),form,test)
end

function G.saveWorld()
	if not G.worldName then return end
	local d=Sh.data
	d.lives,d.coins,d.score=G.lives,G.coins,G.score
	if P and P.form then d.form=P.form end
	if not G.test and tonumber(Wd.cfg("autosave",1))==1 then Sh.save(G.worldName) end
end
function G.goLevel(level,ctx)
	ctx.form,ctx.section,G.exit=P.form,P.section,nil
	Sh.data.section=P.section
	G.saveWorld()
	G.ctx,V.mode,check,G.startName=ctx,"level",nil,nil
	G.start(level,ctx.form,G.test)
end
-- back to the world map from a level entered there
function G.returnWorld(cleared)
	local ctx=G.ctx
	if not ctx then return end
	local form=cleared and P.form or "small"
	if cleared then
		Sh.set("cleared:"..ctx.level,true)
		if G.exit then Sh.set("cleared:"..ctx.level..":"..G.exit,true) end
		for f in tostring(ctx.unlock or ""):gmatch("[^,%s]+") do Sh.set(f,true) end
		if ctx.roamer then Sh.set("gone:"..ctx.roamer,true) end
	end
	G.ctx,V.mode,check,G.startName,G.exit=nil,"world",nil,nil,nil
	Sh.data.section,Sh.data.node=ctx.section,ctx.node
	G.start(G.worldName,form,G.test)
	P.form=P.form or form
	if cleared then
		for _,e in ipairs(S.ents) do
			if e.d.kind=="map_level" and tostring(e.p.level or e.d.level)==ctx.level then emit(e,"clear") end
		end
	end
	G.saveWorld()
end

local function tileAt(tx,ty)
	if tx<0 or tx>=S.w then return nil end
	local key=V.key(tx,ty)
	local t=R.tiles[S.tiles[key]]

	if not t and S.layers then
		-- Plain solid scenery on another layer still collides.
		for _,layer in pairs(S.layers) do
			local o=R.tiles[layer[key]]
			if o and (o.solid==1 or o.semisolid==1) and o.breakable~=1 and o.container~=1 then
				return o
			end
		end
	end
	return t
end

local function blocks(tx,ty,vy,bottom)
	if tx<0 or tx>=S.w then return true end
	if S.veil and vy and vy<0 and S.veil[V.key(tx,ty)] then return true end
	local t=tileAt(tx,ty)
	if not t then return false end
	if t.hidden==1 then return vy~=nil and vy<0 end
	return t.solid==1 or (t.semisolid==1 and vy and vy>=0 and bottom<=ty*T+0.5)
end

local function solidClip(e,oldX,oldY)
	local previousOnEnt=e.onEnt
	e.onEnt,e.headEnt,e.sideEnt=nil,nil,nil

	for _,b in ipairs(S.solids or {}) do
		if b~=e and not b.dead and e.x<b.x+b.w and b.x<e.x+e.w and e.y<b.y+b.h and b.y<e.y+e.h then
			if prop(b,"ai")=="flop" then
				-- Whomps are one-way platforms: only descending entities land on top.
				local tolerance=max(0,tonumber(prop(b,"platform_tolerance")) or 5)
				local crossedTop=e.y+e.h>=b.y
				local wasAbove=previousOnEnt==b or oldY+e.h<=b.y+tolerance
				if e.vy>=0 and crossedTop and wasAbove then
					e.y,e.vy,e.ground,e.onEnt=b.y-e.h,0,true,b
				end
			elseif oldY+e.h<=b.y+5 and e.vy>=0 then
				e.y,e.vy,e.ground,e.onEnt=b.y-e.h,0,true,b
			elseif oldY>=b.y+b.h-5 and e.vy<0 then
				e.y,e.vy,e.headEnt=b.y+b.h,0,b
			else
				if e.x+e.w/2<b.x+b.w/2 then
					e.x=b.x-e.w
				else
					e.x=b.x+b.w
				end
				e.hitx,e.sideEnt=true,b
			end
		end
	end
end

local function move(e,dt)
	e.hitx,e.head=false,nil
	e.headLine,e.wallLine,e.lineTouch=nil,nil,nil
	local v=e.vx+(type(e.ground)=="table" and e.ground.conveyor or 0)
	local feet=e.y+e.h
	local oldX,oldY=e.x,e.y
	e.x=e.x+v*dt
	local lead=v>0 and e.w-0.01 or 0
	local col=floor((e.x+lead)/T)

	for ty=floor(e.y/T),floor((feet-0.01)/T) do
		if v~=0 then
			local wall=blocks(col,ty)
			-- A character following a custom line may step across the top edge of
			-- an adjoining block without the side collision catching its feet.
			if wall and e.slope and ty*T>=feet-9 then wall=false end
			if wall then
				e.x=v>0 and col*T-e.w or (col+1)*T
				e.hitx=true
				break
			end
		end
	end

	-- Vertical collision lines are genuine X-axis blockers for horizontal movement.
	if v~=0 then
		for _,line in ipairs(S.slopeLines or {}) do
			if tonumber(line.enabled)~=0 and tonumber(line.solid)~=0 then
				local corrected=LineCollision.verticalWall(line,oldX,e.x,e.w,v,oldY,e.y+e.vy*dt,e.h)
				if corrected then
					e.x=corrected
					e.hitx=true
					e.wallLine=line
					e.lineTouch=line
					break
				end
			end
		end
	end

	local bottom=e.y+e.h
	local wasGround=e.ground
	e.was,e.ground=wasGround,false
	e.y=e.y+e.vy*dt
	local cx=e.x+e.w/2
	local on,surface
	local ceilingHit=false
	local newBottom=e.y+e.h
	local travel=max(1,abs(e.vy*dt)+2)

	if e.vy>=0 then
		-- Flat tiles remain block collisions; arbitrary slopes are resolved by
		-- the line segments below, never by special slope tile IDs.
		-- User-authored collision lines are real, continuous surfaces. Sampling
		-- the feet center keeps contact stable for sprites wider than the line.
		for _,line in ipairs(S.slopeLines or {}) do
			local minx,maxx=min(line.x1,line.x2),max(line.x1,line.x2)
			if tonumber(line.enabled)~=0 and tonumber(line.solid)~=0
				and math.abs(line.x2-line.x1)>0.001 and LineCollision.allows(line,"floor") then
				for _,footX in ipairs(LineCollision.overlapSamples(line,e.x+0.5,e.x+e.w-0.5,cx)) do
					if footX>=minx and footX<=maxx then
						local sy=LineCollision.yAt(line,footX)
						local gap=sy-newBottom
						local allowed=(wasGround and 7 or travel)
						if gap<=allowed and gap>=-max(10,travel) and (not surface or sy<surface) then
							on,surface=line,sy
						end
					end
				end
			end
		end

		-- Compare the custom line against ordinary tile tops as well. A line that
		-- runs through a solid block must not let the player sink into that block.
		local row=floor((newBottom-0.01)/T)
		for _,footX in ipairs({cx,e.x,e.x+e.w-0.01}) do
			local tx=floor(footX/T)
			for ty=row-1,row+1 do
				if blocks(tx,ty,e.vy,bottom) then
					local sy=ty*T
					local gap=sy-newBottom
					local allowed=(wasGround and 7 or travel)
					if gap<=allowed and gap>=-max(10,travel) and (not surface or sy<surface) then
						on,surface=tileAt(tx,ty) or true,sy
					end
				end
			end
		end

	elseif e.vy<0 then
		-- Roof lines stop upward movement from below. This is a true ceiling
		-- collision and is independent of floor one-way settings.
		local oldTop=e.y-e.vy*dt
		local roofLine,roofY

		for _,line in ipairs(S.slopeLines or {}) do
			if tonumber(line.enabled)~=0 and tonumber(line.solid)~=0 then
				local sy=LineCollision.roofCross(line,{e.x+0.5,cx,e.x+e.w-0.5},oldTop,e.y)
				if sy and (not roofY or sy>roofY) then
					roofLine,roofY=line,sy
				end
			end
		end

		if roofLine then
			e.y,e.vy=roofY,0
			e.head={floor(cx/T),floor(roofY/T)}
			e.headLine=roofLine
			e.lineTouch=roofLine
			ceilingHit=true
		else
			-- A floor line with one_way disabled also blocks from underneath.
			for _,line in ipairs(S.slopeLines or {}) do
				local minx,maxx=min(line.x1,line.x2),max(line.x1,line.x2)
				if tonumber(line.enabled)~=0 and tonumber(line.solid)~=0
					and tonumber(line.one_way)~=1 and math.abs(line.x2-line.x1)>0.001
					and LineCollision.allows(line,"floor") then
					for _,headX in ipairs(LineCollision.overlapSamples(line,e.x+0.5,e.x+e.w-0.5,cx)) do
						if headX>=minx and headX<=maxx then
							local sy=LineCollision.yAt(line,headX)
							if oldTop>=sy and e.y<=sy then
								e.y,e.vy=sy,0
								e.head={floor(headX/T),floor(sy/T)}
								e.headLine=line
								e.lineTouch=line
								ceilingHit=true
								break
							end
						end
					end
					if ceilingHit then break end
				end
			end
		end
	end

	e.slope=type(on)=="table" and (tonumber(on.slope) or 0)~=0
	if on then
		e.y,e.vy,e.ground=surface-e.h,0,on
		if type(on)=="table" and on._collisionLine then e.lineTouch=on end
	elseif not ceilingHit then
		local probe=(wasGround and e.vy>=0) and 3 or 0
		local row=floor((e.vy>=0 and e.y+e.h+probe or e.y)/T)

		for _,px in ipairs({cx,e.x,e.x+e.w-0.01}) do
			local tx=floor(px/T)
			if blocks(tx,row,e.vy,bottom) then
				if e.vy>=0 then
					e.y=row*T-e.h
					e.ground=tileAt(tx,row) or true
				else
					e.y=(row+1)*T
					e.head={tx,row}
				end
				e.vy=0
				break
			end
		end
	end

	solidClip(e,oldX,oldY)
end

local function overlap(a,b)
	return a.x<b.x+b.w and b.x<a.x+a.w and a.y<b.y+b.h and b.y<a.y+a.h
end

local function coin(silent)
	G.coins,G.score=G.coins+1,G.score+C.v("coin_score",200)
	if not silent then C.sfx("coin") end
	if G.coins>=cfg.game.coins_per_life then
		G.coins,G.lives=0,G.lives+1
		if not silent then C.sfx("life") end
	end
end

local function chain(o,e)
	o.combo=(o.combo or 0)+1
	if o.combo>C.v("combo_for_life",7) then
		G.lives=G.lives+C.v("combo_lives",1)
		C.sfx("life")
	else
		G.score=G.score+(e.d.score or C.v("enemy_score",100))*C.v("combo_multiplier",2)^(o.combo-1)
	end
end

local function deathType(e,o,requested)
	if requested and requested~="" then return requested end

	if not o then return "other" end

	if o.thrown then return "throw" end

	if o.shelled or o.kicked or (o.d and tonumber(o.d.shell)==1) then
		return "shell"
	end

	if o.d and o.d.kind=="shot" then
		local element=o.p and (o.p.element or o.p.damage_type)
		element=element or o.d.element or o.d.damage_type

		if element=="fire" or o.d.fire==1 or tostring(o.d.id):lower():find("fire") then
			return "fire"
		end

		return "projectile"
	end

	if o.d and o.d.ai=="keg" then return "explosion" end

	if o==P then return "stomp" end

	return "other"
end

local function deathEffects(e,cause)
	local function setting(name)
		return prop(e,"death_"..cause.."_"..name)
	end

	local particle=setting("particle")
	local sound=setting("sound")
	local spawn=setting("spawn")
	local count=tonumber(setting("count")) or 1

	if particle==nil then
		if cause=="fire" or cause=="shell" then
			particle=C.ev("particle_death_ko","npc_ko")
		else
			particle=prop(e,"particle") or C.ev("particle_death","kill")
		end
	end

	if particle~="none" and particle~="" then
		local definition=R.particles[particle]

		if definition and definition.behavior=="npc_ko" then
			Parts.spawnNPC(S.fx,particle,e,S.h*T)
		else
			fx(particle,e.x,e.y)
		end
	end

	if sound==nil then
		sound=prop(e,"sound_death") or C.ev("sound_death","kick")
	end

	if sound~="none" and sound~="" then
		R.playNPC(sound)
	end

	if spawn and spawn~="" and spawn~="none" then
		for i=1,count do
			local s=make(spawn,e.x+(i-1)*10,e.y)

			if s then
				s.awake=true
				s.vy=C.v("death_spawn_vy",-150)
				s.inv=C.v("death_spawn_invulnerability",0.4)
				s.vx=(i%2*2-1)*math.abs(s.vx)
				table.insert(S.ents,s)
			end
		end
	end

	emit(e,"death_"..cause)
	emit(e,"killed")
end

local function twirlAttackActive()
	if not P or not P.twirlSound then return false end

	local attack=P.twirlSound

	if attack.kind=="tail" then
		return (P.spin or 0)>0
	end

		return attack.kind=="twirl" and P.wild and P.spinJump
end

local function markTwirlEntityDamage(by)
	if by==P and twirlAttackActive() then
		P.twirlSound.entityHit=true
	end
end

local function markTwirlPlayerDamage()
	if twirlAttackActive() then
		M.twirlPlayerDamage()
	end
end

local function kill(e,o,cause)
	if e.inv and e.inv>0 or e.dead or e.d.invincible==1 then return end
	if e.d.ai=="flop" and not e.byStomp then return end

	e.byStomp=nil

	if o and o.d and o.d.kind=="shot" and e.d.fireproof==1 then return end

	-- Anything that would kill a keg sets it off instead.
if e.d.ai=="keg" then
	e.fuse=min(e.fuse or 9,0.05)
	markTwirlEntityDamage(o)
	return
end

	-- Enemies with multiple hit points take damage instead of dying.
	if e.hp and e.hp>1 then
		e.hp,e.inv=e.hp-1,0.6
				markTwirlEntityDamage(o)
		if e.d.stacked==1 then
			e.h,e.y=e.h-12,e.y+12
		end
		C.sfx("stomp")
		return
	end

	-- Determine the death type before marking the NPC as dead.
	cause=deathType(e,o,cause)

	e.dead=true
	markTwirlEntityDamage(o)
	-- Spawn the NPC's regular spawn_on_death entities.
	if e.d.spawn_on_death then
		for i=1,tonumber(e.d.spawn_count) or 1 do
			local s=make(e.d.spawn_on_death,e.x+(i-1)*10,e.y)
			if s then
				s.awake,s.vy,s.inv=true,-150,0.4
				s.vx=(i%2*2-1)*math.abs(s.vx)
				table.insert(S.ents,s)
			end
		end
	end

	-- Give coins configured on the NPC.
	for _=1,tonumber(e.d.coins) or 0 do
		coin()
	end

	-- Play the particle, sound, spawn entities and emit death events
	-- configured for this particular death type.
	deathEffects(e,cause)

	-- Update the combo and score.
	chain(o or {},e)

	-- Count player and projectile kills.
	if o==P or (o and o.d and o.d.kind=="shot") then
		M.count("kill",e.d.id)
	end
end

function M_anger(e)
	e.angry,e.grace=true,C.v("anger_grace",0.6)
	e.vx=(P.x>e.x and 1 or -1)*(tonumber(prop(e,"angry_speed")) or 60)
end

local function die(by)
	emit(by,"killedplayer")
	if G.state~="play" then return end
	stopAllAmbient()

	G.state,wait,G.lives="dead",C.v("death_wait",2.5),G.lives-1
	R.song(nil)
local sound=R.playerSounds and R.playerSounds.die
	if sound==nil then sound="die" end

	if sound~="" and sound~="none" then
		R.play(tostring(sound))
	end

	stateFx("die")
	P.dying={x=P.x,y=P.y,t=0,vy=C.v("death_jump",-270)}
	P.inv,P.pound,P.warp,P.twirl=0,nil,nil,0
end

local function hurt(n,by)
	n=n or 1

	if n>=99 then
		if twirlAttackActive() then
			markTwirlPlayerDamage()
			M.finishTwirlSounds()
		end
		return die(by)
	end

	if P.inv>0 or P.star>0 or P.f.mega==1 then return end
	if P.shell and (not by or by.d.ai~="boss") then return end

	if n>0 then markTwirlPlayerDamage() end

	P.hurtTimer=C.v("hurt_pose_time",0.35)
	if P.mount then
		M.dismount(false,true)
		P.inv=C.v("hurt_invulnerability",2)
		C.sfx("hurt")
		return
	end
	P.pound=nil
	for _=1,n do
		if not P.f.down then return die(by) end
		setForm(P.f.down)
	end
	P.inv=C.v("hurt_invulnerability",2)
	C.sfx("hurt")
	stateFx("hurt")
end

local function flopAllowsAttack(e,attack)
	local list=tostring(prop(e,"flop_attacks") or "ground_pound,pow")
	for token in list:gmatch("[^,%s]+") do
		if token==attack then return true end
	end
	return false
end

local function flopHit(e,attack,source)
	if not e or prop(e,"ai")~="flop" or e.state~="ground" then return false end
	if not flopAllowsAttack(e,attack) then return false end

	-- Ground pounds must strike the configured top weakpoint. POW and
	-- explicitly enabled heavy physics hits are area attacks and do not
	-- depend on the player's current horizontal position.
	if attack=="ground_pound" then
		local weakX=tonumber(prop(e,"weakpoint_x")) or 0
		local weakW=tonumber(prop(e,"weakpoint_w")) or e.w
		local playerCenter=P.x+P.w/2
		if playerCenter<e.x+weakX or playerCenter>e.x+weakX+weakW then return false end
	end

	local hp=tonumber(e.hp) or tonumber(prop(e,"hp")) or 1
	e.hp=hp-1
	e.damageLatch=true
	emit(e,"damaged")
	for _,pn in ipairs(C.particles("hit",e,nil,prop(e,"hit_particle"))) do fx(pn,e.x+e.w/2,e.y+e.h-2) end
	C.sfx("hit",e,nil,prop(e,"hit_sound"))

	if e.hp<=0 then
		e.byStomp=true
		e.inv=0
		e.hp=nil
		kill(e,P)
	else
		e.state="recover"
		e.stateClock=0
		e.inv=tonumber(prop(e,"hit_invulnerability")) or 0.25
	end
	return true
end

local function powHit(b)
	if b.dead or prop(b,"effect")~="pow" or (b.cool or 0)>0 then return end
	b.cool,b.uses=0.5,(b.uses or prop(b,"uses") or 1)-1
	F.shake(C.v("pow_shake",7),C.v("pow_shake_frequency",25),C.v("pow_shake_time",0.6))
	C.sfx("pow",b)
	emit(b,"killed")

	local function seen(o)
		return o.x+o.w>S.camx-8 and o.x<S.camx+G.vw+8 and o.y+o.h>S.camy and o.y<S.camy+240
	end

	for _,o in ipairs(S.ents) do
		if o~=b and not o.dead and not o.hidden and not o.off and seen(o) then
			if o.d.kind=="enemy" and prop(o,"ai")=="flop" then
				flopHit(o,"pow")
			elseif o.d.kind=="enemy" and o.ground and not o.solidBody and prop(o,"ai")~="boss" then
				o.byStomp,o.inv,o.hp=true,0,nil
				kill(o,P)
			elseif o.d.effect=="coin" and prop(b,"coins")==1 then
				o.dead=true
				coin()
			end
		end
	end

	if b.uses<=0 then
		b.dead=true
		for _,pn in ipairs(C.particles("break",b)) do fx(pn,b.x+4,b.y) end
	end
end

local function solidPound(b)
	if prop(b,"effect")=="pow" then
		powHit(b)
	elseif prop(b,"ai")=="flop" then
		flopHit(b,"ground_pound")
	elseif b.state=="down" then
		b.byStomp=true
		kill(b,P)
	end
end

local function explode(e)
	if e.dead then return end
	e.dead=true
	if P.hold==e then P.hold=nil end

	local cx,cy,r=e.x+e.w/2,e.y+e.h/2,prop(e,"radius") or 36

	-- Explosion visuals are data-driven: any NPC can select its own particle profiles.
	local particleList=prop(e,"explosion_particles") or C.ev("particle_explosion","explosion_flash,explosion_sparks,explosion_smoke")
	local spawned=false
	for name in tostring(particleList):gmatch("[^,%s]+") do
		if R.particles[name] then
			fx(name,cx,cy)
			spawned=true
		end
	end

	if not spawned then
		for _,pn in ipairs(C.particles("explosion")) do fx(pn,cx,cy) end
	end

	F.shake(prop(e,"shake") or C.v("explosion_shake",6),C.v("explosion_shake_frequency",22),C.v("explosion_shake_time",0.45))
	C.sfx("explode",e,nil,prop(e,"sound_death"))
	emit(e,"explode")

	local function within(x,y,w,h)
		local dx,dy=cx-max(x,min(cx,x+w)),cy-max(y,min(cy,y+h))
		return dx*dx+dy*dy<=r*r
	end

	for _,o in ipairs(S.ents) do
		if o~=e and not o.dead and not o.hidden and o.d.kind=="enemy" and within(o.x,o.y,o.w,o.h) then
			o.inv=0
			kill(o,e)
		end
	end

	for ty=floor((cy-r)/T),floor((cy+r)/T) do
		for tx=floor((cx-r)/T),floor((cx+r)/T) do
			local t=tileAt(tx,ty)
			if t and t.breakable==1 and within(tx*T,ty*T,T,T) then
				local key=V.key(tx,ty)
				if not S.loot[key] then
					S.tiles[key]=nil
					for _,pn in ipairs(C.particles("break",t,nil,t.particle)) do fx(pn,tx*T+4,ty*T) end
				end
			end
		end
	end

	if within(P.x,P.y,P.w,P.h) then hurt(prop(e,"damage") or 1,e) end
end

-- Swaps coins and breakable bricks, then puts back whatever is left.
local function swapTiles()
	local changed={}
	for key,id in pairs(S.tiles) do
		local t=R.tiles[id]
		if t and not S.loot[key] then
			local to=(t.coin==1 and t.set..":brick") or (t.breakable==1 and t.set..":coin")
			if to and R.tiles[to] then changed[key]={from=id,to=to} end
		end
	end
	for key,c in pairs(changed) do
		S.tiles[key]=c.to
	end
	return changed
end

local function unswap(sec)
	for key,c in pairs(sec.swap.changed) do
		if sec.tiles[key]==c.to then sec.tiles[key]=c.from end
	end
	sec.swap=nil
end

local function press(e)
	if S.swap then unswap(S) end
	S.swap={t=prop(e,"duration") or 8,changed=swapTiles(),by=e}
	e.dead=true
	for _,pn in ipairs(C.particles("activate",e)) do fx(pn,e.x,e.y) end
	F.shake(C.v("switch_shake",3),C.v("switch_shake_frequency",30),C.v("switch_shake_time",0.25))
	C.sfx("activate",e)
	emit(e,"killed")
end

local function finish(nextName,start,quiet)
	for _,s in ipairs(secs) do
		for _,e in ipairs(s.ents) do emit(e,"end") end
	end
	G.startName=start
	G.state,wait,G.goto_="clear",C.v("level_clear_wait",3),nextName
	G.score=G.score+max(0,floor(time))*C.v("time_bonus",50)
	R.song(nil)
	if not quiet then C.sfx("clear") end
end

local function collect(e)
	local d=e.d
	if d.effect=="coin" then
		for _=1,tonumber(d.value) or 1 do coin() end
		return
	end

	G.score=G.score+(d.score or 0)
	if d.effect=="life" then
		G.lives=G.lives+1
		C.sfx("collect",e,C.ev("sound_collect_life","life"))
	elseif d.effect=="checkpoint" then
		check={i=P.section,x=floor(e.x/T),y=floor(e.y/T)}
		C.sfx("collect",e,C.ev("sound_collect_checkpoint","item"))
	elseif d.effect=="star" then
		P.star=prop(e,"duration") or C.v("star_duration",10)
		C.sfx("collect",e,C.ev("sound_collect_star","power"))
		R.song(C.song("star"))
	elseif d.effect=="finish" then
		finish(prop(e,"level"))
	elseif d.effect=="key" then
		G.keys=G.keys+1
		C.sfx("collect",e,C.ev("sound_collect_key","item"))
	elseif d.effect=="form" then
		-- A second power-up is kept in reserve when the rules allow it.
		if P.form~="small"
			and rules.reserve_item==1
			and d.form
			and d.instant~=1
			and prop(e,"reserve_spawn")~=1 then
			G.reserve=d.id
			C.sfx("collect",e,C.ev("sound_collect_reserve","item"))
		else
			setForm(prop(e,"form"))
			C.sfx("collect",e,C.ev("sound_collect_power","power"))
		end
	end
end

local function animateBump(t,key)
	if tonumber(t.bump_animation)~=1 then return end
	local duration=max(0.01,tonumber(t.bump_duration) or 0.2)
	S.bumps[key]=duration
	S.bumpAnim[key]={
		duration=duration,
		height=tonumber(t.bump_height) or 5
	}
end

local function bump(tx,ty,pounded,forceBreak,silent)
	local k=V.key(tx,ty)
	if S.veil and S.veil[k] then
		S.tiles[k],S.veil[k]=S.veil[k],nil
		if not silent then C.sfx("reveal") end
	end

	local t=tileAt(tx,ty)
	if not t then return end
	local key=V.key(tx,ty)

	if t.sound_touch and not silent then R.playNPC(t.sound_touch) end

	for _,e in ipairs(S.ents) do
		if not pounded and e.d.kind=="enemy" and not e.hidden
			and abs(e.y+e.h-ty*T)<3 and e.x+e.w>tx*T and e.x<(tx+1)*T then
			kill(e)
		end
	end

	local loot=S.loot[key]
	if loot then
		for _,pn in ipairs(C.particles("loot",t,nil,t.particle)) do fx(pn,tx*T,(ty-1)*T) end
		local d=R.npcs[loot.id]

		if d.effect=="coin" then
			coin(silent)
		else
			-- Small players get the fallback item.
			local id=(P.form=="small" and d.small_item) or loot.id
			local e=make(id,tx*T+1,(ty+(pounded and 1 or -1))*T+2,loot.p)
			if e then
				table.insert(S.ents,e)
				if not silent then C.sfx("item_out",t) end
			end
		end

		loot.count=loot.count-1
		if loot.count<=0 then
			S.loot[key]=loot.next
			if not loot.next then S.tiles[key]=t.set..":used" end
		end
		animateBump(t,key)

elseif t.container==1 then
	local target=t.bump_to
	if target and R.tiles[target] then
		S.tiles[key]=target
	else
		S.tiles[key]=t.set..":used"
	end

	animateBump(t,key)
	for _,pn in ipairs(C.particles("bump",t,nil,t.particle)) do fx(pn,tx*T+8,ty*T) end
	if not silent then C.sfx("bump",t) end

	elseif pounded and t.breakable~=1 and t.container~=1 and not forceBreak then
		return

	elseif (t.breakable==1 and (P.f.breaks==1 or pounded and P.form~="small" or forceBreak))
		or (forceBreak and t.solid==1 and t.container~=1) then
		S.tiles[key]=nil
		for _,pn in ipairs(C.particles("break",t,nil,t.particle)) do fx(pn,tx*T+4,ty*T) end
		G.score=G.score+C.v("brick_score",50)
		if not silent then C.sfx("break",t) end

	else
		animateBump(t,key)
		if not silent then C.sfx("bump",t) end
	end
end

local function inWater(x,y)
	for _,w in ipairs(S.water) do
		local swim=true
		if w.d.action=="body" then
			swim=(prop(w,"swim") or (prop(w,"liquid")=="water" and 1 or 0))==1
		end
		if swim and not w.off and x>=w.x and x<w.x+w.w and y>=w.y and y<w.y+w.h then
			return true
		end
	end
	return false
end

local function wet(x,y)
	if inWater(x,y) then return true end
	local t=tileAt(floor(x/T),floor(y/T))
	return t~=nil and t.liquid==1
end

local function canSwim(e,x,y)
	if not wet(x+e.w/2,y+e.h/2) then return false end
	for _,px in ipairs({x+1,x+e.w/2,x+e.w-1}) do
		for _,py in ipairs({y+1,y+e.h/2,y+e.h-1}) do
			if blocks(floor(px/T),floor(py/T)) then return false end
		end
	end
	return true
end

-- Swimmers never leave the water; if they start outside it they drop until they reach it.
local function swim(e,dt)
	if not wet(e.x+e.w/2,e.y+e.h/2) then
		e.vy=min(e.vy+600*dt,200)
		local vx=e.vx
		e.vx=0
		move(e,dt)
		e.vx=vx
		e.base=e.y
		return
	end

	e.vy=0
	local nx=e.x+e.vx*dt
	local edge=nx+(e.vx>0 and e.w or 0)
	if canSwim(e,nx,e.y) and wet(edge,e.y+e.h/2) then
		e.x=nx
	else
		e.vx=-e.vx
		emit(e,"bounce")
	end

	local ny=e.base+math.sin(e.t*2)*(prop(e,"wave") or 8)
	if canSwim(e,e.x,ny) then e.y=ny end
end

local function follow(e,dt)
	local pts=S.paths[e.p.path]
	if not pts or #pts<2 then return end
	if not e.seg then
		e.seg,e.dir=1,1
		e.x,e.y=pts[1].x-e.w/2,pts[1].y-e.h/2
	end

	local n=e.seg+e.dir
	if not pts[n] then
		if prop(e,"loop")==1 then
			n=1
		else
			e.dir=-e.dir
			n=e.seg+e.dir
		end
	end

	local dx,dy=pts[n].x-e.w/2-e.x,pts[n].y-e.h/2-e.y
	local d,step=math.sqrt(dx*dx+dy*dy),(tonumber(e.p.speed) or 40)*dt
	if d<=step then
		e.x,e.y,e.seg=e.x+dx,e.y+dy,n
	else
		e.x,e.y=e.x+dx/d*step,e.y+dy/d*step
	end
end

local function fire(e)
	local a=e.d.action
	if a=="shake" then
		F.shake(prop(e,"amplitude"),prop(e,"frequency"),prop(e,"duration"))
		if prop(e,"sound") then R.playNPC(prop(e,"sound")) end
	elseif a=="level" then
		finish(prop(e,"level"),e.p.start)
	elseif a=="scroll" then
		S.override=prop(e,"speed")
	elseif a=="music" then
		S.music=prop(e,"music")
		R.song(S.music)
	elseif a=="message" then
		note,noteT=tostring(prop(e,"text")),4
	elseif a=="autopilot" then
		autopilot(prop(e,"script"))
	elseif a=="camera" then
		S.zoomTarget,S.angleTarget=tonumber(prop(e,"zoom")) or 1,math.rad(tonumber(prop(e,"angle")) or 0)
		S.cameraEase=tonumber(prop(e,"transition")) or 0.8
	elseif a=="goal" and not P.goal then
		local style=prop(e,"style") or "flag"
		local pole=e.x+e.w/2
		local ty=floor((P.y+P.h-1)/T)

		while ty<S.h and not blocks(floor(pole/T),ty,1,0) do
			ty=ty+1
		end

		G.score=G.score+max(0,floor(e.y+e.h-P.y))*(prop(e,"points") or C.v("goal_points",20))
		if prop(e,"life_top")==1 and P.y<=e.y+8 then
			G.lives=G.lives+1
			C.sfx("life",e)
		end

		local msg=prop(e,"message")
		if msg and msg~="" then note,noteT=tostring(msg),4 end
		R.song(nil)
		C.sfx("clear",e,nil,prop(e,"sound"))

		if style=="instant" then
			finish(prop(e,"level"),e.p.start,true)
			return
		end

		local phase=style=="gate" and "walk" or style=="orb" and "pose" or "grab"
		P.goal={
			phase=phase,
			t=0,
			e=e,
			pole=pole,
			floor=ty*T,
			from=P.y+P.h,
			dir=prop(e,"exit_dir")=="left" and -1 or 1
		}
		P.vx,P.vy,P.face,P.sliding,P.pound=0,0,1,false,nil
		if phase=="grab" then P.x=pole-P.w end
		if phase=="pose" then P.pose=true end
		e.lit=style=="flag" and 0 or 1
	end
end

local function warp(e)
	local target=tostring(prop(e,"target") or "")
	if target=="" then return false end

	for i,section in ipairs(secs) do
		for _,destination in ipairs(section.ents) do
			if destination~=e and destination.p.name and destination.p.name==target then
				destination.used=true
				local style=prop(e,"style") or "down"
				if style=="down" or style=="up" then
					P.x=e.x+(e.w-P.w)/2
				end
				local inverse={down="up",up="down",left="right",right="left",door="door"}
				local out=prop(destination,"exit") or (destination.d.action=="warp" and inverse[prop(destination,"style")])
				P.warp={
					t=0,
					style=style,
					i=i,
					x=destination.x+(destination.w-P.w)/2,
					y=destination.y,
					out=out
				}
				P.vx,P.vy,P.pound,P.spin=0,0,nil,0
				local warpState=style=="door" and "warp_door" or style=="instant" and "warp_teleport" or "warp_pipe"
				stateFx(warpState,prop(e,"sound"))
				emit(e,"warp")
				return true
			end
		end
	end

	return false
end

local function beginWind(e)
	local duration=max(0,prop(e,"duration") or 1.5)

	e.windActive=duration>0
	e.windElapsed=0
	e.windTimer=duration>0
		and duration
		or max(0,prop(e,"delay") or 3)
end

local function updateWind(e,dt)
	if e.windEnabled==false then return false end

	if e.windActive==nil then
		beginWind(e)
	end

	if e.windActive then
		e.windElapsed=(e.windElapsed or 0)+dt
		e.windTimer=(e.windTimer or 0)-dt

		if e.windTimer<=0 then
			local delay=max(0,prop(e,"delay") or 3)

			if delay>0 then
				e.windActive=false
				e.windTimer=delay
			else
				beginWind(e)
			end
		end
	else
		e.windTimer=(e.windTimer or 0)-dt

		if e.windTimer<=0 then
			beginWind(e)
		end
	end

	return e.windActive==true
end

local function npcTrigger(e,who,dt)
	e.inside=e.inside or {}

	for _,o in ipairs(S.ents) do
		local k=o.d.kind
		if (k=="enemy" or k=="item")
			and (who=="npc" or who=="all" or who==o.d.id or who==o.p.name) then

			local a,now=e.d.action,overlap(o,e)
if now and a=="wind" then
	if e.windActive then
		o.x=o.x+(prop(e,"force") or 40)*dt
	end
			elseif now and not e.inside[o] then
				emit(e,"touched")
				if a=="hurt" then
					kill(o)
				elseif a=="warp" then
					for _,t in ipairs(S.ents) do
						if t.p.name==e.p.target then
							o.x,o.y,o.base=t.x,t.y,t.y
							t.inside=t.inside or {}
							t.inside[o]=true
						end
					end
				elseif a~="swim" then
					fire(e)
				end
			end
			e.inside[o]=now or nil
		end
	end
end

local function physicsLiquidAt(x,y)
	for _,volume in ipairs(S.water or {}) do
		if not volume.off and x>=volume.x and x<=volume.x+volume.w and y>=volume.y and y<=volume.y+volume.h then
			return tostring(prop(volume,"liquid") or "water")
		end
	end

	local tile=tileAt(floor(x/T),floor(y/T))
	if tile and tile.liquid==1 then
		local kind=tostring(tile.liquid_type or tile.material or "water")
		if kind=="liquid" then kind="water" end
		return kind
	end
	return nil
end

local function activatePhysicsBox(e)
	local limit=max(1,floor(tonumber(prop(e,"physics_limit")) or 256))
	local made=0
	local firstNew=#S.physicsTiles+1
	local seen={}

	local function convert(map,key,tx,ty)
		-- A layer may not exist. Never index a nil table.
		if not map then return end
		local id=map[key]

		if not id or made>=limit or not R.tiles[id] then return end
		seen[map]=seen[map] or {}
		if seen[map][key] then return end

		seen[map][key]=true
		map[key]=nil

		local q={
			id=id,
			x=tx*T,
			y=ty*T,
			w=T,
			h=T,
			vx=tonumber(prop(e,"physics_initial_vx")) or 0,
			vy=tonumber(prop(e,"physics_initial_vy")) or 0,
			t=0,
			dead=false,
			ground=false,
			p={},
			d={kind="physics_tile",id=id},
			solidBody=true,
			awake=true,
			gravity=tonumber(prop(e,"physics_gravity")) or 900,
			maxFall=tonumber(prop(e,"physics_max_fall")) or 360,
			friction=tonumber(prop(e,"physics_friction")) or 5,
			bounce=tonumber(prop(e,"physics_bounce")) or 0.12,
			buoyancy=tonumber(prop(e,"physics_buoyancy")) or 0.65,
			waterDrag=tonumber(prop(e,"physics_water_drag")) or 2.5,
			killPlayer=tonumber(prop(e,"physics_kill_player")) or 1,
			killNPCs=tonumber(prop(e,"physics_kill_npcs")) or 1,
			damage=tonumber(prop(e,"physics_damage")) or 1,
			minImpact=tonumber(prop(e,"physics_min_impact")) or 90,
			lavaDestroy=tonumber(prop(e,"physics_lava_destroy")) or 1,
			life=tonumber(prop(e,"physics_life")) or 0,
			particle=tostring(prop(e,"physics_particle") or "break"),
			sound=tostring(prop(e,"physics_sound") or "bump"),
			hitSet={}
		}

		table.insert(S.physicsTiles,q)
		made=made+1
	end

	local left=floor(e.x/T)
	local right=floor((e.x+e.w-0.01)/T)
	local top=floor(e.y/T)
	local bottom=floor((e.y+e.h-0.01)/T)

	for ty=top,bottom do
		for tx=left,right do
			local key=V.key(tx,ty)
			if not S.secretTiles[key] then
				convert(S.tiles,key,tx,ty)
				for layer=-3,3 do
					convert(S.layers[layer],key,tx,ty)
				end
				convert(S.front,key,tx,ty)
			end
		end
	end

	-- Keep every tile from this trigger in one rigid cluster. Individual tile
	-- artwork is retained as offsets, while collision and movement are shared.
	if made>1 then
		local cells,minX,minY,maxX,maxY={},math.huge,math.huge,-math.huge,-math.huge
		for i=firstNew,#S.physicsTiles do
			local q=S.physicsTiles[i]
			minX,minY=math.min(minX,q.x),math.min(minY,q.y)
			maxX,maxY=math.max(maxX,q.x+q.w),math.max(maxY,q.y+q.h)
			cells[#cells+1]={id=q.id,x=q.x,y=q.y}
		end

		local base=S.physicsTiles[firstNew]
		base.cells={}
		for _,cell in ipairs(cells) do
			base.cells[#base.cells+1]={id=cell.id,dx=cell.x-minX,dy=cell.y-minY}
		end
		base.x,base.y,base.w,base.h=minX,minY,maxX-minX,maxY-minY

		for i=#S.physicsTiles,firstNew+1,-1 do
			table.remove(S.physicsTiles,i)
		end
	end

	e.activated=true
	if made>0 then
		C.sfx("physics_activate",e,nil,prop(e,"physics_activate_sound"))
		for _,pn in ipairs(C.particles("physics_activate",e,nil,prop(e,"physics_activate_particle"))) do fx(pn,e.x+e.w/2,e.y+e.h/2) end
	end
	emit(e,"activated")
	return made
end

local function stopAmbient(e)
	if not e then return end

	if e.src then
		e.src:stop()
		e.src=nil
	end

	if e.stream then
		if e.stream.source then
			e.stream.source:stop()
		end
		if R.ambientStreams then
			R.ambientStreams[e]=nil
		end
		e.stream=nil
	end

	e.srcName=nil
	e.clock=0
end

stopAllAmbient=function()
	for _,section in ipairs(secs or {}) do
		for _,e in ipairs(section.ents or {}) do
			if e.d and e.d.action=="ambient" then
				stopAmbient(e)
			end
		end
	end
end

function G.stopAmbientSounds()
	stopAllAmbient()
end

local function trigger(e,dt)
	local a=e.d.action
	local who=prop(e,"affects") or "player"

	if a=="physics_box" then
		if not e.activated and (overlap(P,e) or tonumber(prop(e,"activate_on_start"))==1) then
			activatePhysicsBox(e)
			if tonumber(prop(e,"once"))~=0 then e.off=true end
		end
		return
	end

	if a=="camera" then
		local inside=overlap(P,e)
		if inside and not e.cameraInside then fire(e) end
		e.cameraInside=inside
		return
	end

	if a=="wind" then
	updateWind(e,dt)
end

	-- Rotators manage their own entity attachments; do not send them through
	-- the ordinary overlapping-NPC trigger path.
	if a~="rotator" and who~="player" then
		npcTrigger(e,who,dt)
		if who~="all" then return end
	end

	if a=="tide" then
		-- A band of water or lava that rises and falls.
		e.top=e.top or e.y
		local rise=(prop(e,"length") or 48)*(0.5-0.5*math.cos(e.t*2*math.pi/(prop(e,"period") or 8)))
		e.t=e.t+dt
		e.y=e.top-rise
		if overlap(P,e) then
			if prop(e,"type")=="lava" then
				hurt(prop(e,"damage") or 1,e)
			else
				P.inwater=true
			end
		end
		return
	end

	if a=="body" then
		Waves.update(e,dt,prop)
		local kind=prop(e,"liquid")
		local damage=tonumber(prop(e,"damage")) or (kind=="lava" and 99 or kind=="poison" and 1 or 0)

		local function splash(x,y)
			local p,snd=prop(e,"splash_particle") or C.ev("particle_splash","splash"),prop(e,"splash_sound") or C.ev("sound_splash","splash")
			if p~="none" then fx(p,x,y) end
			if snd~="none" then R.playNPC(snd) end
		end

		local cx,cy=prop(e,"current_x") or 0,prop(e,"current_y") or 0
		local foes=prop(e,"enemies") or "default"

		if Waves.touch(e,P,splash) then
			if (prop(e,"swim") or (kind=="water" and 1 or 0))==1 then
				P.inwater,P.dragNext=true,prop(e,"drag") or 1
			end
			if cx~=0 or cy~=0 then P.flowNext={cx,cy} end
			local post=prop(e,"post")
			if post and post~="none" then
				S.post={effect=post,strength=prop(e,"post_strength") or 1,angle=0}
			end
			if damage>0 then hurt(damage,e) end
		end

		for _,o in ipairs(S.ents) do
			if o.d.kind=="enemy" and o.awake and not o.dead and Waves.touch(e,o,splash) then
				if foes~="none" and (foes=="kill" or damage>=99 and o.d.invincible~=1 and not o.d.fireproof) then
					o.dead=true
					for _,pn in ipairs(C.particles("water_kill",o)) do fx(pn,o.x,o.y) end
				elseif cx~=0 and not blocks(floor((o.x+(cx>0 and o.w or 0)+cx*dt)/T),floor((o.y+o.h/2)/T)) then
					o.x=o.x+cx*dt
				end
			end
		end

		local particle=prop(e,"particle")
		if particle and e.h>0 then
			e.spawn=(e.spawn or 0)+dt*(tonumber(prop(e,"rate")) or 4)
			while e.spawn>=1 do
				e.spawn=e.spawn-1
				local x=e.x+love.math.random()*e.w
				if x>S.camx-8 and x<S.camx+G.vw then
					fx(particle,x-4,Waves.surface(e,x)-4,1)
				end
			end
		end
		return
	end

	if a=="rotator" then
		if e.p.path then
			follow(e,dt)
		elseif prop(e,"period") then
			e.basex=e.basex or e.x
			local w=math.sin(love.timer.getTime()*2*math.pi/prop(e,"period"))*T
			e.x,e.y=e.basex+w*(prop(e,"ampx") or 0),e.base+w*(prop(e,"ampy") or 0)
		end

		if not e.rotatorInitialized then
			e.rotatorInitialized=true
			e.theta=math.rad(tonumber(prop(e,"start_angle")) or 0)
			e.rotatorDir=tonumber(prop(e,"direction")) or 1
			if e.rotatorDir==0 then e.rotatorDir=1 end
		end

		if tonumber(prop(e,"enabled"))~=0 and not e.rotatorStopped then
			local speed=tonumber(prop(e,"speed")) or 1.5
			local nextAngle=math.deg(e.theta)+speed*e.rotatorDir*dt
			local minAngle=tonumber(prop(e,"min_angle"))
			local maxAngle=tonumber(prop(e,"max_angle"))
			local mode=tostring(prop(e,"limit_mode") or "reverse")

			if minAngle and nextAngle<minAngle then
				nextAngle=minAngle
				if mode=="stop" then
					e.rotatorStopped=true
				else
					e.rotatorDir=1
				end
			elseif maxAngle and nextAngle>maxAngle then
				nextAngle=maxAngle
				if mode=="stop" then
					e.rotatorStopped=true
				else
					e.rotatorDir=-1
				end
			end

			e.theta=math.rad(nextAngle)
		end
		return
	end

	if a=="container" then
		if e.p.path then
			follow(e,dt)
		elseif prop(e,"period") then
			e.basex=e.basex or e.x
			local w=math.sin(love.timer.getTime()*2*math.pi/prop(e,"period"))*T
			e.x,e.y=e.basex+w*(prop(e,"ampx") or 0),e.base+w*(prop(e,"ampy") or 0)
		end
		return
	end

	if a=="soundfx" then
		if overlap(P,e) then
			S.soundfx={
				effect=prop(e,"effect") or "muffle",
				strength=prop(e,"strength") or 1,
				pitch=prop(e,"pitch") or 1,
				volume=prop(e,"volume") or 1,
				target=prop(e,"target") or "all"
			}
		end
		return
	end

	if a=="quicksand" or a=="post" then
		if overlap(P,e) then
			if a=="quicksand" then
				P.sandNext={
					sink=prop(e,"sink") or 12,
					jump=prop(e,"jump") or 170,
					slow=prop(e,"slow") or 0.5
				}
			else
				S.post={
					effect=prop(e,"effect"),
					profile=prop(e,"profile") or "default",
					strength=prop(e,"strength"),
					angle=prop(e,"angle")
				}
			end
		end
		return
	end

	if a=="weather" then
		local onScreen=e.x<S.camx+G.vw and e.x+e.w>S.camx and e.y<S.camy+240 and e.y+e.h>S.camy
		if onScreen then F.weather(e,e,function(k) return prop(e,k) end,dt,blocks) end
		return
	end

	if a=="shake" and (prop(e,"every") or 0)>0 then
		e.clock=(e.clock or 0)+dt
		if e.clock>=prop(e,"every") then
			e.clock=0
			fire(e)
		end
		return
	end

	if a=="ambient" then
		local name=prop(e,"sound")
		local stopInput=tostring(prop(e,"stop_input") or "none")

		-- Stop when the player leaves this trigger or presses its stop key.
		local stopByInput=stopInput~="none"
			and down(cfg.keys[stopInput] or stopInput)

		if G.state~="play" or not P or P.dying
			or not overlap(P,e) or stopByInput then
			stopAmbient(e)
			return
		end

		local vol=prop(e,"volume") or 1
		local range=(prop(e,"range") or 0)*T

		if range>0 then
			local px,py=P.x+P.w/2,P.y+P.h/2
			local dx,dy=max(e.x-px,0,px-e.x-e.w),max(e.y-py,0,py-e.y-e.h)
			vol=vol*max(0,1-math.sqrt(dx*dx+dy*dy)/range)
		end

		e.clock=(e.clock or 0)-dt
		if e.clock<=0 then
			e.clock=prop(e,"every") or 3

			if vol>0 and name and name~="" then
				if e.srcName~=name or not e.src then
					stopAmbient(e)

					if R.ambientSource then
						e.src,e.stream=R.ambientSource(name)
						if e.stream then
							R.ambientStreams=R.ambientStreams or {}
							R.ambientStreams[e]=e.stream
							e.stream:play()
						end
					elseif R.sfx[name] then
						e.src=R.sfx[name]:clone()
					end

					e.srcName=name
				end

				if e.src and not e.stream then
					e.src:stop()
					R.tune(e.src,R.vol.sfx*vol)
					e.src:play()
				end
			end
		end

		if e.src then
			R.tune(e.src,R.vol.sfx*vol)
		end
		return
	end

	if not overlap(P,e) then
		e.used=false
		return
	end

	if a=="swim" then
		P.inwater=true
elseif a=="wind" then
	if e.windActive then
		P.x=P.x+(prop(e,"force") or 40)*dt
	end
	elseif a=="hurt" then
		hurt(prop(e,"damage"),e)
	elseif a=="warp" then
		local need=prop(e,"key") or "down"
		local ready=need=="none" or down(cfg.keys[need] or need)
		if not e.used and not P.warp and ready then
			e.used=warp(e) and true or false
		end
		return
	elseif not e.used then
		emit(e,"touched")
		fire(e)
		if prop(e,"once")==1 then e.off=true end
	end

	e.used=true
end

-- Inputs that act on the whole game.
local function world(q)
	local i,p=q.input,q.param
	if i=="message" then
		note,noteT=p or "",4
	elseif i=="sound" then
		R.play(p)
	elseif i=="music" then
		S.music=p or S.music
		R.song(S.music)
	elseif i=="shake" then
		F.shake(tonumber(p) or 4,25,0.8)
	else
		return false
	end
	return true
end

local function recolor(e,v)
	local r,g,b=tostring(v):match("(%d+)%D+(%d+)%D+(%d+)")
	if r then
		e.d=setmetatable({tint=r..","..g..","..b},{__index=e.d})
	end
end

function M_freeze(e,t)
	if tonumber(prop(e,"immune_ice"))==1 or e.hp or e.frozen then return end
	e.vx0=e.vx
	It.freeze(e,t)
	C.sfx("freeze",e)
end

local function setWindValue(e,key,v)
	local n=tonumber(v)
	if not n then return false end

	if key~="force" then
		n=max(0,n)
	end

	local p={}
	for k,value in pairs(e.p or {}) do
		p[k]=value
	end

	p[key]=tostring(n)
	e.p=p

	if key=="delay" and e.windEnabled~=false and not e.windActive then
		e.windTimer=n
	elseif key=="duration" and e.windActive then
		e.windTimer=max(0,n-(e.windElapsed or 0))
	end

	return true
end

local function entityInput(e,i,v)
		if e.d.kind=="trigger" and e.d.action=="wind" then
		if i=="start" then
			e.off=false
			e.windEnabled=true
			beginWind(e)
			return true

		elseif i=="stop" then
			e.windEnabled=false
			e.windActive=false
			e.windTimer=0
			e.windElapsed=0
			return true

		elseif i=="setforce" then
			return setWindValue(e,"force",v)

		elseif i=="setdelay" then
			return setWindValue(e,"delay",v)

		elseif i=="setduration" then
			return setWindValue(e,"duration",v)
		end
	end
	if i=="show" and e.veil then
		for _,sec in ipairs(secs) do
			for _,k in ipairs(e.veil) do
				if sec.veil and sec.veil[k] then sec.tiles[k],sec.veil[k]=sec.veil[k],nil end
			end
		end
	elseif i=="show" then
		e.off=false
	elseif i=="hide" then
		e.off=true
	elseif i=="increment" or i=="decrement" then
		e.value=(e.value or 0)+(i=="increment" and 1 or -1)*(tonumber(v) or 1)
		if e.value>=(tonumber(prop(e,"count")) or 1) and not e.reached then
			e.reached=true
			emit(e,"reached")
		end
		if e.value<(tonumber(prop(e,"count")) or 1) then e.reached=nil end
	elseif i=="reset" then
		e.value,e.reached=0,nil
	elseif i=="setsprite" and R.npcs[v] then
		local o=R.npcs[v]
		e.d=setmetatable({img=o.img,quads=o.quads,fw=o.fw,fh=o.fh},{__index=e.d})
	elseif i=="setcolor" then
		recolor(e,v)
	elseif i=="setlevel" then
		e.level=(tonumber(v) or 0)*T
	elseif i=="setwarp" then
		local p={}
		for a,b in pairs(e.p) do p[a]=b end
		p.target=v
		e.p=p
	elseif i=="setstate" then
		if v=="angry" then
			M_anger(e)
		elseif v=="down" then
			e.down=5
		elseif v=="frozen" then
			M_freeze(e,6)
		else
			e.down,e.angry,e.frozen=nil,nil,nil
		end
	else
		return false
	end
	return true
end

local function input(q)
	if q.name=="shared" or q.name=="world" then
		local f=tostring(q.param or "")
		if q.input=="set" or q.input=="unlock" then Sh.set(f,true)
		elseif q.input=="clear" or q.input=="lock" then Sh.set(f,false)
		elseif q.input=="toggle" then Sh.toggle(f)
		elseif q.input=="save" then G.saveWorld() end
		return
	end
	if q.name=="player" then
		if q.input=="hurt" then
			hurt(1)
		elseif q.input=="kill" then
			die()
		elseif q.input=="setcolor" then
			P.tint=tostring(q.param):gsub("(%d+)%D+(%d+)%D+(%d+)","%1,%2,%3")
		elseif q.input=="launch" then
			P.vy=-(tonumber(q.param) or 350)
			P.ground=false
		elseif q.input=="freeze" then
			P.lock,P.lockvx,P.vx=tonumber(q.param) or 1,0,0
		elseif q.input=="form" then
			setForm(q.param or "small")
		elseif q.input=="star" then
			P.star=tonumber(q.param) or 10
			R.song(C.song("star"))
		elseif q.input=="give" then
			local what,n=tostring(q.param or "life"):match("^(%a+)=?(%d*)")
			for _=1,min(999,tonumber(n) or 1) do
				if what=="coins" then
					coin()
				elseif what=="life" then
					G.lives=G.lives+1
					C.sfx("life")
				end
			end
		end
		return
	end

	if q.name=="level" then
		if q.input=="finish" then
			finish(q.param)
		else
			world(q)
		end
		return
	end

	for _,s in ipairs(secs) do
		for n=#s.ents,1,-1 do
			local e=s.ents[n]
			if e.p.name==q.name then
				local i=q.input
				if entityInput(e,i,q.param) then
				elseif i=="enable" then
					e.off=false
				elseif i=="disable" then
					e.off=true
				elseif i=="toggle" then
					e.off=not e.off
				elseif i=="kill" then
					e.dead=true
				elseif i=="activate" then
					if e.d.kind=="trigger" and e.d.action=="physics_box" then
						if not e.activated then activatePhysicsBox(e) end
					else
						emit(e,"activate")
						if e.d.kind=="trigger" then fire(e) end
					end
				elseif i=="spawn" then
					local m=make(q.param or prop(e,"npc"),e.x,e.y)
					if m then
						m.awake=true
						table.insert(s.ents,m)
					end
				elseif i=="set" and q.param then
					local k,v=q.param:match("^([%w_]+)=(.*)$")
					if k then
						local p={}
						for a,b in pairs(e.p) do p[a]=b end
						p[k]=v
						e.p=p
						if k=="speed" then
							e.vx=(e.vx>0 and 1 or -1)*(tonumber(v) or 0)
						end
					end
				elseif i=="effect" then
					fx(q.param or C.ev("particle_input","kill"),e.x,e.y)
				else
					world(q)
				end
			end
		end
	end
end

-- Grab, slide, hop off, walk, celebrate, fade out, then count the time bonus.
local function goalStep(dt)
	local q=P.goal
	q.t=q.t+dt

	local function to(phase)
		q.phase,q.t=phase,0
	end

	local function walk()
		P.face=q.dir
		P.vx,P.vy=q.dir*(prop(q.e,"walk_speed") or 60),min(P.vy+900*dt,240)
		move(P,dt)
		if P.hitx and P.ground then P.vy=-200 end
		P.anim=P.anim+60*dt
	end

	if q.phase=="grab" then
		if q.t>=0.3 then to("slide") end

	elseif q.phase=="slide" then
		P.y=min(P.y+(prop(q.e,"slide_speed") or 90)*dt,q.floor-P.h)
		q.e.lit=min(1,(P.y+P.h-q.from)/max(1,q.floor-q.from))
		if P.y+P.h>=q.floor then
			q.e.lit=1
			C.sfx("goal_grab",q.e)
			to("hop")
		end

	elseif q.phase=="hop" then
		local k=min(1,q.t/0.35)
		local x0,x1=q.pole-P.w,q.dir>0 and q.pole+8 or q.pole-P.w-8
		P.x=x0+(x1-x0)*k
		P.y,P.ground=q.floor-P.h-math.sin(math.pi*k)*14,false
		if k==1 then
			P.ground=true
			to("walk")
		end

	elseif q.phase=="walk" then
		walk()
		if (P.x-q.pole)*q.dir>=(prop(q.e,"walk") or 4)*T or q.t>6 then
			P.vx,P.pose=0,true
			for _,pn in ipairs(C.particles("goal_pose",q.e)) do fx(pn,P.x,P.y-8) end
			C.sfx("goal_pose",q.e,"power")
			to("pose")
		end

	elseif q.phase=="pose" then
		if not P.ground then
			P.vx=0
			P.vy=min(P.vy+900*dt,240)
			move(P,dt)
		end

		local fw=min(12,prop(q.e,"fireworks") or 0)
		if (q.shots or 0)<fw and q.t>=(q.shots or 0)*0.3 then
			q.shots=(q.shots or 0)+1
			local x,y=S.camx+love.math.random(24,G.vw-24),S.camy+love.math.random(30,110)
			for _,pn in ipairs(C.particles("firework",q.e)) do fx(pn,x,y) end
			
			C.sfx("firework",q.e)
			G.score=G.score+C.v("firework_score",500)
		end

		if q.t>=max(prop(q.e,"pose") or 1.5,fw*0.3+0.4) then
			P.pose=false
			to("exit")
		end

	elseif q.phase=="exit" then
		walk()
		q.fade=min(1,q.t/1.2)
		if q.t>=1.2 then
			P.vx=0
			to("tally")
		end

	else
		local n=min(floor(time),4)
		time,G.score=time-n,G.score+n*(prop(q.e,"time_points") or C.v("goal_time_points",50))
		if n>0 and floor(q.t*60)%6==0 then C.sfx("tally",q.e) end
		if n<=0 and q.t>1 then G.exit=q.e.p.exit; finish(prop(q.e,"level"),q.e.p.start,true) end
	end

	S.camx=max(S.camx,min(P.x-G.vw/2+16,S.w*T-G.vw))
end

-- Goal, warps, autopilot steps and delayed outputs.
local function sequences(dt)
	for i=#queue,1,-1 do
		local q=queue[i]
		q.t=q.t-dt
		if q.t<=0 then
			table.remove(queue,i)
			input(q)
		end
	end

	local w,sl=P.warp,P.slide
	if w then
		w.t=w.t+dt
		local d=({down={0,1},up={0,-1},left={-1,0},right={1,0}})[w.style]
		if d then P.x,P.y=P.x+d[1]*24*dt,P.y+d[2]*24*dt end

		if w.style=="instant" or w.t>=1 then
			P.warp=nil
			if w.exiting then return true end
			enter(w.i,w.x,w.y)

			local o=({down={0,1},up={0,-1},left={-1,0},right={1,0}})[w.out]
			if o then
				P.x,P.y=P.x-o[1]*24,P.y-o[2]*24
				P.warp={t=0,style=w.out,exiting=true}
				stateFx("warp_pipe")
			elseif w.out=="door" then
				P.warp={t=0.4,style="door",exiting=true}
				stateFx("warp_door")
			elseif w.out=="instant" then
				P.warp={t=0,style="instant",exiting=true}
				stateFx("warp_teleport")
			end
		end
		return true

	elseif P.goal then
		goalStep(dt)
		return true
	end

	local step=P.auto and P.auto[1]
	P.pose=step and step[1]=="pose"
	if step then
		if step[1]=="jump" and not step.done then
			step.done=true
			G.autoKey=true
			G.key(cfg.keys.jump)
			G.autoKey=false
		elseif step[1]=="finish" then
			P.auto=nil
			finish()
			return true
		end

		step[2]=step[2]-dt
		if step[2]<=0 then
			table.remove(P.auto,1)
			if #P.auto==0 then P.auto=nil end
		end
	end
end

local function updatePlayer(dt)
	P.sand,P.sandNext,S.post,S.soundfx=P.sandNext,nil,nil,nil
	P.flow,P.flowNext,P.drag,P.dragNext=P.flowNext,nil,P.dragNext,nil

	if P.sand then
		P.vy=min(P.vy,P.sand.sink)
		P.vx=max(-90*P.sand.slow,min(90*P.sand.slow,P.vx))
	end

	P.prevFeet=P.y+P.h
	P.hurtTimer=max(0,(P.hurtTimer or 0)-dt)
	P.runTurnTimer=max(0,(P.runTurnTimer or 0)-dt)
	if (P.twirl or 0)>0 then P.twirl=P.twirl-dt end
	if P.ground or P.wet then P.wild,P.twirled=false,false end

	local k=cfg.keys
	local dir=(down(k.right) and 1 or 0)-(down(k.left) and 1 or 0)
	if P.sliding then dir=0 end
	local top=down(k.run) and phys.run_speed or phys.walk_speed

	if P.mount then top=top*(tonumber(rules.mount_speed or P.mount.d.speed) or 1.1) end
	if P.f.speed_scale then top=top*P.f.speed_scale end
	if P.pound then dir=0 end

	local was=P.wet
	P.wet,P.inwater=P.inwater or false,false
	if was~=nil and was~=P.wet then
		stateFx(P.wet and "water_enter" or "water_exit")
	end

	local cx=floor((P.x+P.w/2)/T)
	local ladder=false
	local vert=(down(k.down) and 1 or 0)-(down(k.up) and 1 or 0)

	for ty=floor(P.y/T),floor((P.y+P.h-1)/T) do
		local t=tileAt(cx,ty)
		if t then
			if t.climb==1 then ladder=true end
			if t.coin==1 then
				S.tiles[V.key(cx,ty)]=nil
				coin()
			end
		end
	end

	-- Damaging materials also hurt when merely touched.
	for ty=floor((P.y-1)/T),floor((P.y+P.h)/T) do
		for tx=floor((P.x-1)/T),floor((P.x+P.w)/T) do
			local t=tileAt(tx,ty)
			if t and t.damage and t.damage>0 then hurt(t.damage) end
			if t and t.lock==1 and G.keys>0 then
				G.keys=G.keys-1
				S.tiles[V.key(tx,ty)]=nil
				C.sfx("unlock",t)
			end
			if t and t.donut==1 and ty*T>=P.y+P.h-1 and P.ground then
				local key=V.key(tx,ty)
				S.donuts[key]=S.donuts[key] or {t=0.5,id=S.tiles[key],x=tx*T,y=ty*T}
			end
		end
	end

	local m=type(P.ground)=="table" and P.ground or {}
	local grip,slide=m.accel or 1,m.friction or 1
	if P.wet then top=top*0.6*(P.drag or 1) end

local smbx=Sm.on()
if smbx and not P.sliding then
	if dir~=0 and P.ground and not P.wet and P.face~=dir and abs(P.vx)>phys.walk_speed+5 then
		P.runTurnTimer=0.25
		stateFx("run_turn")
	end
	P.vx=Sm.horizontal(P.vx,{dir=dir,run=down(k.run),ground=P.ground and true or false,wet=P.wet,ducking=P.duck,
		grip=grip,slide=slide,scale=(top/(down(k.run) and phys.run_speed or phys.walk_speed))/(P.wet and 0.6 or 1)},dt)
	if dir~=0 then P.face=dir end
elseif smbx then
	-- sliding down a slope is handled below
elseif dir~=0 then
	local runTurnSpeed=tonumber(phys.walk_speed) or 90

if P.ground and not P.sliding and not P.wet
	and P.face and P.face~=dir
	and abs(P.vx)>runTurnSpeed+5 then
	P.runTurnTimer=0.25
	stateFx("run_turn")
end

	P.vx=P.vx+dir*((P.vx*dir<0) and phys.skid*slide or phys.accel*grip)
		*(P.wild and (tonumber(rules.twirl_control) or 0.3) or 1)*dt
	P.face=dir
		if abs(P.vx)>top then
			P.vx=(P.vx>0 and 1 or -1)*max(top,abs(P.vx)-phys.friction*2*slide*dt)
		end
	else
		local drag=(P.ground or P.wet) and phys.friction*slide or 0
		local s=max(0,abs(P.vx)-drag*dt)
		P.vx=P.vx<0 and -s or s
	end

	if P.slope and down(k.down) and not P.wet and not P.sliding then
		P.sliding=true
		stateFx("slide")
	end

	if P.sliding then
		if P.slope and type(P.ground)=="table" and P.ground.slope then
			P.vx=max(-230,min(230,P.vx-P.ground.slope*600*dt))
			P.face=-P.ground.slope
		elseif abs(P.vx)<20 or P.wet then
			P.sliding=false
		end
	end

	local g=P.wet and phys.swim_gravity or (P.vy<0 and down(k.jump)) and phys.gravity_held or phys.gravity
	P.vy=min(P.vy+g*(phys.gravity_scale or 1)*(P.f.gravity_scale or 1)*dt,P.wet and phys.swim_max_fall or phys.max_fall)

	local duck=rules.crouch==1
		and not P.sliding and not P.slope and not P.wet
		and P.ground and down(k.down)

	local crouchHeight=min(
		P.h,
		tonumber(P.f.crouch_height)
			or tonumber(rules.crouch_height)
			or 14
	)

	if duck and not P.duck then
		P.duckHeight=P.h
		P.y,P.h,P.duck=P.y+P.h-crouchHeight,crouchHeight,true
		stateFx("crouch")

	elseif P.duck and not down(k.down) then
		local restoreH=P.duckHeight or P.f.h or 14
		if not blocks(floor((P.x+P.w/2)/T),floor((P.y+P.h-restoreH)/T)) then
			P.y,P.h,P.duck=P.y+P.h-restoreH,restoreH,false
			P.duckHeight=nil
		end
	end

	if P.duck and P.ground and not smbx then P.vx=P.vx*0.9 end
	P.climbing=ladder and (P.climbing or vert~=0) and P.vy>-100
	if P.climbing then P.vx,P.vy=dir*50,vert*60 end

	M.pre(dt)

	local sand=tileAt(floor((P.x+P.w/2)/T),floor((P.y+P.h-2)/T))
	if sand and sand.quicksand==1 then
		P.vy,P.vx,P.coyote=min(P.vy,14),P.vx*0.85,0.1
	end

	if P.flow then
		local vx,vy=P.vx,P.vy
		P.vx,P.vy=P.flow[1],P.flow[2]
		move(P,dt)
		P.vx,P.vy=vx,vy
	end

	move(P,dt)

	local under=type(P.ground)=="table" and P.ground
	if under and tonumber(under.damage) and tonumber(under.damage)>0 then
		hurt(tonumber(under.damage))
	end
	if P.lineTouch and P.lineTouch~=under and tonumber(P.lineTouch.damage) and tonumber(P.lineTouch.damage)>0 then
		hurt(tonumber(P.lineTouch.damage))
	end

	if P.headLine and tonumber(P.headLine.bounce) and tonumber(P.headLine.bounce)>0 then
		P.vy=tonumber(P.headLine.bounce)
		P.headLine=nil
	end

	if under and tonumber(under.bounce) and tonumber(under.bounce)>0 then
		P.vy=-tonumber(under.bounce)*(down(k.jump) and 1.3 or 1)
		P.ground=false
		C.sfx("jump")
	end

	if P.ground then P.combo=0 end

	-- Hitting a ceiling cancels the current jump and spin. The sound is
	-- played once per contact, not once per frame while Pip is under the tile.
	if P.head then
		local headKey=V.key(P.head[1],P.head[2])
		local t=tileAt(P.head[1],P.head[2])

		if P.headSoundKey~=headKey then
			if t and t.sound_touch then
				C.sfx("touch",t)
			else
				C.sfx("bump",t)
			end
			P.headSoundKey=headKey
		end

		P.jumpHold=0
		P.twirl,P.wild,P.twirled,P.spinJump,P.spin=0,false,false,false,0

		if t and t.kick=="down" then
			P.vy=260
		end
	else
		P.headSoundKey=nil
	end

	if P.hitx then
		local t=tileAt(
			floor((P.face>0 and P.x+P.w+1 or P.x-1)/T),
			floor((P.y+P.h/2)/T)
		)
		if t and (t.kick=="left" or t.kick=="right") then
			local v=t.kick=="left" and -240 or 240
			P.vx,P.vy,P.lock,P.lockvx,P.face=v,-150,0.25,v,v>0 and 1 or -1
			C.sfx("jump")
		end
	end

	if P.head then bump(P.head[1],P.head[2],false,false,true) end
	if P.headEnt then powHit(P.headEnt) end

	M.post(dt)
	syncPlayerState(dt)
	P.inv,P.anim=max(0,P.inv-dt),P.anim+abs(P.vx)*dt

	if P.star>0 then
		P.star=P.star-dt
		if P.star<=0 then R.song(S.music) end
	end

	local tracked=#S.track>0
	local forced=S.override or S.speed
	S.auto=(tracked or forced~=0 or S.speed_y~=0) and 1 or 0

	if not tracked and S.auto==1 then
		if not S.px then S.px,S.py=S.camx,max(0,min(P.y-120,S.h*T-240)) end
		S.px=max(0,min(S.px+forced*dt,S.w*T-G.vw))
		S.py=max(0,min(S.py+S.speed_y*dt,S.h*T-240))
		S.camx=S.px
		S.camy=S.speed_y~=0 and S.py or max(0,min(P.y-120,S.h*T-240))
		if P.x+P.w>S.camx+G.vw then P.x=S.camx+G.vw-P.w end
		if S.speed_y~=0 and P.y>S.camy+250 then die() end

	elseif tracked then
		if not S.at then
			S.at,S.px,S.py,S.pause=1,
				S.track[1].x,
				S.track[1].y,
				S.track[1].wait
		end

		local node=S.track[S.at]
		if S.pause>0 then
			S.pause=math.max(0,S.pause-dt)
		elseif node then
			local dx,dy=node.x-S.px,node.y-S.py
			local d,step=math.sqrt(dx*dx+dy*dy),(S.override or node.speed or 90)*dt
			if d<=step then
				S.px,S.py=node.x,node.y
				S.pause=node.wait or 0
				S.at=S.at+1
			else
				S.px=S.px+dx/d*step
				S.py=S.py+dy/d*step
			end
		elseif #S.track==1 then
			S.px,S.py=S.track[1].x,S.track[1].y
		end

		-- Position the camera on the track.
		S.camx=max(0,min(S.px-G.vw/2,S.w*T-G.vw))
		S.camy=max(0,min(S.py-120,S.h*T-240))

		-- Treat all four camera edges as solid lethal boundaries.
		-- The player's complete bounding box must remain inside.
		local outsideCamera=
			P.x<S.camx
			or P.x+P.w>S.camx+G.vw
			or P.y<S.camy
			or P.y+P.h>S.camy+240

		if outsideCamera then
			die()
			return
		end

	else
		local want=max(0,min(P.x-G.vw/2+16,S.w*T-G.vw))
		S.camx=S.free and want or max(S.camx,want)
		S.camy=max(0,min(P.y-120,S.h*T-240))
	end

	if P.x<S.camx then
		P.x,P.vx=S.camx,max(0,P.vx)
		if blocks(floor((P.x+P.w)/T),floor((P.y+P.h/2)/T)) then die() end
	end
	if P.y>S.h*T then die() end

	for _,wall in ipairs(S.walls) do
		local inside=false
		for _,key in ipairs(wall.keys) do
			local x,y=key%65536*T,floor(key/65536)*T
			if P.x<x+T and x<P.x+P.w and P.y<y+T and y<P.y+P.h then
				inside=true
				break
			end
		end

		if inside and not wall.found then
			wall.found=true
			C.sfx("warp_locked")
		end
		wall.alpha=max(0.08,min(1,wall.alpha+(inside and -dt*(tonumber(rules.secret_reveal_speed) or 5) or dt*(tonumber(rules.secret_close_speed) or 3))))
	end
end

function pickup(e)
	local inside=e.p.contains or e.d.contains
	if inside then
		local list={}
		for id in tostring(inside):gmatch("[^,%s]+") do list[#list+1]=id end
		inside=list[love.math.random(max(1,#list))]
		e.dead=true
		e=make(inside,e.x,e.y-T)
		if not e then return end
		table.insert(S.ents,e)
		if e.d.grabbable~=1 then return end
	end

	e.awake,e.kicked,e.thrown,e.solidBody,P.hold=true,false,false,nil,e
	C.sfx("warp_locked")
end

local function aim(e,speed)
	local dx,dy=P.x+P.w/2-e.x,P.y+P.h/2-e.y
	local d=max(1,math.sqrt(dx*dx+dy*dy))
	return dx/d*speed,dy/d*speed
end

local function touchPlayer(e)
	if P.star>0 then
		kill(e,P)
	else
		hurt(prop(e,"damage"),e)
	end
end

local function plant(e,dt)
	-- Plants spawned by scripts have no placement data yet.
	e.clock,e.ext,e.state=e.clock or 0,e.ext or 0,e.state or "hidden"
	e.dir,e.ax,e.ay=e.dir or "up",e.ax or e.x+e.w/2,e.ay or e.y+e.h

	local len=(prop(e,"length") or 22)*e.size
	local rate=dt/max(0.05,prop(e,"rise") or 0.6)
	e.clock=e.clock+dt

	if e.state=="hidden" then
		local px,py=P.x+P.w/2,P.y+P.h/2
		local range=prop(e,"range") or 28
		local near=(e.dir=="up" or e.dir=="down") and abs(px-e.ax)<range and abs(py-e.ay)<64
		if e.clock>=(prop(e,"hide") or 1.6) and not near then e.state="rise" end

	elseif e.state=="rise" then
		e.ext=min(1,e.ext+rate)
		if e.ext>=1 then e.state,e.clock,e.shot="out",0,false end

	elseif e.state=="out" then
		local stay=prop(e,"stay") or 1.6
		if prop(e,"shoot")==1 and not e.shot and e.clock>stay/2 then
			e.shot=true
			local tip={up={0,-len},down={0,len},left={-len,0},right={len,0}}
			local s=make(tostring(prop(e,"shot") or C.v("plant_shot","seed")),e.ax+tip[e.dir][1]-3,e.ay+tip[e.dir][2]-3)
			if s then
				s.vx,s.vy=aim(s,s.d.speed or 70)
				s.awake=true
				table.insert(S.ents,s)
				C.sfx("shoot",e)
			end
		end
		if e.clock>=stay then e.state="sink" end

	else
		e.ext=max(0,e.ext-rate)
		if e.ext<=0 then e.state,e.clock="hidden",0 end
	end

	local vis=e.ext*len
	e.hidden=vis<3
	local ax,ay=e.ax,e.ay

	if e.hidden then
		e.x,e.y,e.w,e.h=ax,ay,0,0
	elseif e.dir=="up" then
		e.x,e.y,e.w,e.h=ax-6*e.size,ay-vis,12*e.size,vis
	elseif e.dir=="down" then
		e.x,e.y,e.w,e.h=ax-6*e.size,ay,12*e.size,vis
	elseif e.dir=="left" then
		e.x,e.y,e.w,e.h=ax-vis,ay-6*e.size,vis,12*e.size
	else
		e.x,e.y,e.w,e.h=ax,ay-6*e.size,vis,12*e.size
	end

	if not e.hidden and overlap(P,e) then
		emit(e,"touched")
		touchPlayer(e)
	end
end

local function keg(e,dt)
	if e.thrown or not e.fuse then
		e.vy=min(e.vy+600*dt,260)
		local vx=e.vx
		move(e,dt)
		if e.hitx then e.vx=-vx*(e.thrown and 0.6 or 1) end

		if e.thrown then
			if e.ground then
				e.vx=e.vx*max(0,1-6*dt)
				if abs(e.vx)<12 then e.thrown,e.vx=false,0 end
			end
		elseif e.ground and not e.slope
			and not blocks(floor((e.x+(e.vx>0 and e.w or 0))/T),floor((e.y+e.h+1)/T),0,e.y+e.h) then
			e.vx=-e.vx
		end
	else
		e.vy=min(e.vy+600*dt,260)
		e.vx=0
		move(e,dt)
	end

	if e.grace then e.grace=e.grace-dt end
	if e.y>S.h*T then
		e.dead=true
		return
	end
	if not overlap(P,e) or (e.grace and e.grace>0) then return end

	local stomp=not P.wet and P.vy>0 and P.y+P.h-e.y<9
	if e.fuse then
		if rules.grab==1 and not P.hold and down(cfg.keys.run) then
			pickup(e)
		else
			e.thrown,e.grace=true,0.3
			e.vx,e.vy=(P.x<e.x and 1 or -1)*120,-100
			if stomp then P.vy=-phys.bounce end
			C.sfx("kick",e)
		end
	elseif P.star>0 then
		e.fuse=0.05
	elseif stomp then
		P.vy,P.y=-phys.bounce,e.y-P.h
		e.fuse,e.vx,e.grace=prop(e,"fuse") or 3,0,0.25
		chain(P,e)
		C.sfx("lit",e)
		emit(e,"lit")
	else
		hurt(prop(e,"damage"),e)
	end
end

-- Rotator attachments reproduce func_rotating-style orbiting around a trigger.
local function hasToken(list,wanted)
	for token in tostring(list or ""):gmatch("[^,%s]+") do
		if token==wanted then return true end
	end
	return false
end

local function rotatorAllows(rot,obj)
	local affects=tostring(prop(rot,"affects") or "enemy,item,prop,platform,hazard,shot,mount,switch")

	if obj==P then
		return hasToken(affects,"all") or hasToken(affects,"player")
	end

	if not obj or not obj.d or obj==rot then return false end
	if obj.d.kind=="trigger" or obj.d.kind=="start" or obj.d.kind=="light" or obj.d.kind=="emitter" then
		return hasToken(affects,"all") or hasToken(affects,obj.d.id) or hasToken(affects,obj.p.name)
	end

	if tonumber(prop(obj,"rotatable"))==0 or tonumber(obj.d.rotatable)==0 then
		return false
	end

	local kind=tostring(obj.d.kind or "")
	return hasToken(affects,"all")
		or hasToken(affects,kind)
		or hasToken(affects,tostring(obj.d.id or ""))
		or hasToken(affects,tostring(obj.p.name or ""))
		or (hasToken(affects,"npc") and kind~="trigger" and kind~="start")
end

local function captureRotation(rot,obj,isPlayer)
	local cx,cy=rot.x+rot.w/2,rot.y+rot.h/2
	local ox,oy

	if isPlayer then
		ox,oy=obj.x+obj.w/2,obj.y+obj.h/2
	else
		ox,oy=obj.x+obj.w/2,obj.y+obj.h/2
	end

	local dx,dy=ox-cx,oy-cy
	local orbit=tonumber(prop(rot,"orbit_distance")) or 0
	if orbit>0 then
		local d=max(0.001,math.sqrt(dx*dx+dy*dy))
		dx,dy=dx/d*orbit,dy/d*orbit
	end

	local attachment={
		x=dx,
		y=dy,
		angle=rot.theta or 0
	}

	if isPlayer then
		rot.playerAttachment=attachment
	else
		obj.rotatorAttachment=attachment
		obj.rotatorParent=rot
	end
end

local function applyRotation(rot,obj,attachment,isPlayer)
	if not attachment then return end

	local cx,cy=rot.x+rot.w/2,rot.y+rot.h/2
	local angle=(rot.theta or 0)-attachment.angle
	local c,s=math.cos(angle),math.sin(angle)
	local dx=attachment.x*c-attachment.y*s
	local dy=attachment.x*s+attachment.y*c
	local x,y=cx+dx-obj.w/2,cy+dy-obj.h/2

	if isPlayer then
		obj.x,obj.y=x,y
		local vx,vy=obj.vx,obj.vy
		obj.vx,obj.vy=vx*c-vy*s,vx*s+vy*c
	else
		local oldX,oldY=obj.x,obj.y

		if obj.d.kind=="platform" and P.vy>=0
			and P.x+P.w>oldX and P.x<oldX+obj.w
			and abs(P.y+P.h-oldY)<4 then
			P.x=P.x+x-oldX
			P.y=y-P.h
			P.ground=true
		end

		obj.x,obj.y,obj.base=x,y,y
		local vx,vy=obj.vx,obj.vy
		if vx and vy then obj.vx,obj.vy=vx*c-vy*s,vx*s+vy*c end
		if obj.d.rotates==1 then obj.rot=(obj.rot or 0)+angle end
	end

	attachment.angle=rot.theta or 0
end

-- Objects with parent=name ride along with that object. Rotators can also
-- capture objects automatically when they enter the configured distance.
local function attach()
	local named={}
	for _,e in ipairs(S.ents) do
		if e.p.name then named[e.p.name]=e end
	end

	-- Preserve the original explicit parent=name behaviour.
	for _,e in ipairs(S.ents) do
		local q=e.p.parent and named[e.p.parent]
		if q and q~=e and not e.thrown and e~=P.hold then
			if q.d.action=="rotator" then
				if not e.rotatorAttachment then captureRotation(q,e,false) end
				applyRotation(q,e,e.rotatorAttachment,false)
			else
				local cx,cy=q.x+q.w/2,q.y+q.h/2
				if not e.rel then e.rel={e.x+e.w/2-cx,e.y+e.h/2-cy,q.theta or 0} end
				local a=(q.theta or 0)-e.rel[3]
				local x=cx+e.rel[1]*math.cos(a)-e.rel[2]*math.sin(a)-e.w/2
				local y=cy+e.rel[1]*math.sin(a)+e.rel[2]*math.cos(a)-e.h/2

				if e.d.kind=="platform" and P.vy>=0
					and P.x+P.w>e.x and P.x<e.x+e.w
					and abs(P.y+P.h-e.y)<4 then
					P.x,P.y,P.ground=P.x+x-e.x,y-P.h,true
				end

				e.x,e.y,e.base,e.basex,e.vy,e.hx,e.hy=x,y,y,nil,0,nil,nil
			end
		end
	end

	-- Automatically rotate every eligible object within the configured radius.
	for _,rot in ipairs(S.ents) do
		if rot.d.action=="rotator" and not rot.dead and not rot.off then
			local auto=tonumber(prop(rot,"auto"))~=0
			local range=tonumber(prop(rot,"distance")) or 112
			local range2=range*range
			local cx,cy=rot.x+rot.w/2,rot.y+rot.h/2

			if auto then
				for _,obj in ipairs(S.ents) do
					if obj~=rot and not obj.dead and not obj.off and not obj.thrown
						and obj~=P.hold and rotatorAllows(rot,obj) then

						if not obj.rotatorParent then
							local ox,oy=obj.x+obj.w/2,obj.y+obj.h/2
							local dx,dy=ox-cx,oy-cy
							if dx*dx+dy*dy<=range2 then
								captureRotation(rot,obj,false)
							end
						end

						if obj.rotatorParent==rot then
							applyRotation(rot,obj,obj.rotatorAttachment,false)
						end
					end
				end

				if rotatorAllows(rot,P) then
					if not rot.playerAttachment then
						local px,py=P.x+P.w/2,P.y+P.h/2
						local dx,dy=px-cx,py-cy
						if dx*dx+dy*dy<=range2 then
							captureRotation(rot,P,true)
						end
					end
					if rot.playerAttachment then
						applyRotation(rot,P,rot.playerAttachment,true)
					end
				end
			end
		end
	end
end

local function hitbox(e)
	if e.d.ai=="flop" or (e.size or 1)<2 then return e end
	return {
		x=e.x+e.w*0.18,
		y=e.y+e.h*0.18,
		w=e.w*0.64,
		h=e.h*0.82
	}
end

-- Spring activation rules. "all" accepts every movable entity. Other tokens
-- can match player, npc, enemy, item, prop, platform, or a specific NPC ID/name.
local function springAllows(spring,obj)
	local allow=tostring(prop(spring,"affects") or "player,npc,item,prop,platform,mount,hazard,shot")
	if hasToken(allow,"all") then return true end

	if obj==P then
		return hasToken(allow,"player")
	end

	if not obj or not obj.d or obj==spring then return false end
	if tonumber(prop(obj,"springable"))==0 or tonumber(obj.d.springable)==0 then return false end

	local kind=tostring(obj.d.kind or "")
	return hasToken(allow,kind)
		or hasToken(allow,tostring(obj.d.id or ""))
		or hasToken(allow,tostring(obj.p.name or ""))
		or (hasToken(allow,"npc") and kind~="trigger" and kind~="start")
end

local function springTouch(obj,spring,isPlayer)
	if overlap(obj,spring) then return true end

	local previousBottom
	if isPlayer then
		previousBottom=P.prevFeet or (obj.y+obj.h)
	else
		previousBottom=(obj.prevY or obj.y)+obj.h
	end

	local horizontal=obj.x+obj.w>spring.x and obj.x<spring.x+spring.w
	local currentBottom=obj.y+obj.h
	return horizontal
		and (obj.vy or 0)>=0
		and previousBottom<=spring.y+8
		and currentBottom>=spring.y
end

local function springLaunch(spring,obj,isPlayer)
	local direction=tostring(prop(spring,"direction") or "up")
	local power=tonumber(prop(spring,"power")) or 360
	local horizontal=tonumber(prop(spring,"launch_x")) or 0

	if isPlayer then
		if direction=="up" then
			obj.vy=-power
			obj.vx=obj.vx+horizontal
		elseif direction=="down" then
			obj.vy=power
			obj.vx=obj.vx+horizontal
		elseif direction=="left" then
			obj.vx=-power
		elseif direction=="right" then
			obj.vx=power
		end

		obj.ground=false
		obj.pound=nil
		obj.jumpHold=0
		obj.lock=0
		obj.lockvx=0
		obj.twirl=0
		obj.wild=false
		obj.twirled=false
		obj.spinJump=false
	else
		local ownPower=tonumber(prop(obj,"spring_power")) or power
		if direction=="up" then
			obj.vy=-ownPower
			obj.vx=(obj.vx or 0)+horizontal
		elseif direction=="down" then
			obj.vy=ownPower
		elseif direction=="left" then
			obj.vx=-ownPower
		elseif direction=="right" then
			obj.vx=ownPower
		end
		obj.ground=false
		obj.awake=true
	end

	spring.springState="jump"
	spring.springClock=0
	spring.springCooldown=tonumber(prop(spring,"cooldown")) or 0.2
	emit(spring,"triggered")
	C.sfx("launch",spring)
end

local function springContacts(dt)
	for _,spring in ipairs(S.ents) do
		if not spring.dead and not spring.off and prop(spring,"ai")=="spring" then
			spring.springCooldown=max(0,(spring.springCooldown or 0)-dt)

			if spring.springState=="idle" and spring.springCooldown<=0 then
				if springAllows(spring,P) and springTouch(P,spring,true) then
					springLaunch(spring,P,true)
				else
					for _,obj in ipairs(S.ents) do
						if obj~=spring and not obj.dead and not obj.off and not obj.hidden
							and springAllows(spring,obj) and springTouch(obj,spring,false) then
							springLaunch(spring,obj,false)
							break
						end
					end
				end
			end
		end
	end
end

local function updateEnts(dt)
	P.ride=nil

	for _,e in ipairs(S.ents) do
		e.prevX,e.prevY=e.x,e.y
		local d=e.d
		local ai=prop(e,"ai")
		e.awake=e.awake or e.p.path or d.kind=="trigger" or e.x<S.camx+G.vw+16

		if e.fuse and not e.dead then
			e.fuse=e.fuse-dt
			if e.fuse<=0 then
				explode(e)
				if G.state~="play" then break end
			end
		end

		if e.cool and e.cool>0 then e.cool=e.cool-dt end

		if e.dead then
		elseif e.off or d.kind=="start" then
		elseif It.update(e,dt) then

		elseif d.kind:sub(1,4)=="map_" or d.kind=="color_switch" or d.kind=="color_block" or d.kind=="relay" then

		elseif It.activate(e,dt) then

		elseif d.kind=="light" or d.kind=="emitter" then
			if e.p.path then follow(e,dt) end

		elseif d.kind=="spawner" then
			if e.x<S.camx+G.vw+32 and e.x>S.camx-64 then
				e.clock=(e.clock or 0)+dt
				if e.clock>=(prop(e,"every") or 3) then
					e.clock=0
					local s=make(tostring(prop(e,"npc") or "cannonball"),e.x,e.y)
					if s then
						s.awake=true
						s.vx=prop(e,"vx") and tonumber(prop(e,"vx")) or s.vx
						s.vy=tonumber(prop(e,"vy")) or 0
						table.insert(S.ents,s)
					end
				end
			end

		elseif d.ai=="plant" then
			plant(e,dt)

		elseif d.ai=="keg" then
			if e.awake then
				e.t=e.t+dt
				if prop(e,"lit")==1 and not e.fuse then e.fuse,e.vx=prop(e,"fuse") or 3,0 end
				keg(e,dt)
			end

		elseif d.kind=="cannon" then
			if e.awake then
				e.t=e.t+dt
				if e.t>=(prop(e,"every") or 3) then
					local dir=P.x>e.x and 1 or -1
					if abs(P.x-e.x)>32 and e.x>S.camx-16 and e.x<S.camx+G.vw then
						local b=make(prop(e,"shoot") or "cannonball",e.x+(dir>0 and e.w or -12),e.y)
						if b then
							b.vx,b.awake=dir*(prop(b,"speed") or 80),true
							table.insert(S.ents,b)
							C.sfx("shoot",e)
							F.shake(C.v("shot_shake",1.5),C.v("shot_shake_frequency",30),C.v("shot_shake_time",0.15))
						end
						e.t=0
					end
				end
			end

		elseif d.kind=="mount" then
			if e.awake then
				e.vy=min(e.vy+900*dt,240)
				move(e,dt)
				if e.hitx then e.vx=-e.vx end

				if e.grace and e.grace>0 then
					e.grace=e.grace-dt
				else
					if e.flee then
						if e.vx==0 then e.vx=120 end
					else
						e.vx=0
					end
					if not P.mount and P.vy>0 and overlap(P,e) and P.y+P.h-e.y<12 then
						M.mount(e)
					end
				end

				if e.y>S.h*T then e.dead=true end
			end

		elseif d.kind=="switch" then
			-- The POW block is a solid block: hit from below, ground pound it or throw a shell.
			if prop(e,"effect")~="pow" and P.vy>0 and overlap(P,e) then
				P.vy=-phys.bounce*0.8
				press(e)
			end

		elseif d.ai=="seed" then
			e.t=e.t+dt
			e.x,e.y=e.x+e.vx*dt,e.y+e.vy*dt
			if overlap(P,e) then
				hurt(prop(e,"damage"),e)
				e.dead=true
			end
			if e.t>4 or e.x<S.camx-16 or e.x>S.camx+G.vw or e.y>S.h*T then
				e.dead=true
			end

		elseif d.kind=="rod" then
			e.t=e.t+dt
			e.orbs={}
			for i=0,(prop(e,"length") or 4)-1 do
				local a=e.t*(prop(e,"spin") or 2)
				local o={x=e.x+math.cos(a)*i*9+3,y=e.y+math.sin(a)*i*9+3,w=8,h=8}
				e.orbs[#e.orbs+1]=o
				if overlap(P,o) then hurt(1,e) end
			end

		elseif d.kind=="trigger" then
			trigger(e,dt)
			if G.state~="play" then break end

		elseif e.awake and not e.dead then
			e.t=e.t+dt
			local ox,oy=e.x,e.y

			if prop(e,"timer") and not e.timed and e.t>=prop(e,"timer") then
				e.timed=true
				emit(e,"timer")
			end

			if prop(e,"sound_idle") and e.t%3<dt then
				R.playNPC(prop(e,"sound_idle"))
			end

			if e.inv then e.inv=e.inv-dt end

			if ai=="boss" then
				e.vx=(P.x>e.x and 1 or -1)*(prop(e,"speed") or 25)
				e.clock=(e.clock or 0)+dt
				if e.clock>=(prop(e,"every") or 2.5) then
					e.clock=0
					if e.ground then e.vy=-(prop(e,"jump") or 220) end
					local b=d.shoot and make(d.shoot,e.x+e.w/2,e.y+4)
					if b then
						b.vx,b.awake=(P.x>e.x and 1 or -1)*(b.d.speed or 80),true
						table.insert(S.ents,b)
						C.sfx("attack",e)
					end
				end
			end

			if e.down and not e.thrown then
				e.down=e.down-dt
				if e.down<=0 then e.down=nil end

			elseif e.p.path then
				follow(e,dt)

			elseif tonumber(prop(e,"hang"))==1 then
				AI.swing(e,dt)

			elseif prop(e,"period") then
				e.basex=e.basex or e.x
				local a=math.sin(e.t*2*math.pi/prop(e,"period"))*T
				e.x,e.y=e.basex+a*(prop(e,"ampx") or 0),e.base+a*(prop(e,"ampy") or 0)

			elseif ai=="bolt" then
				e.x=e.x+e.vx*dt
				if e.x<S.camx-16 or e.x>S.camx+G.vw then e.dead=true end

			elseif ai=="swoop" and not prop(e,"range") then
				local c=e.t%(prop(e,"every") or 4)
				if c<2.4 then
					e.x=e.x+(S.camx+G.vw/2+math.cos(e.t)*90-e.x)*min(1,dt*3)
					e.y=e.y+(S.camy+28-e.y)*min(1,dt*3)
					e.aim=P.y
				else
					e.x=e.x+(P.x>e.x and 70 or -70)*dt
					e.y=S.camy+28+math.sin((c-2.4)/1.6*math.pi)*(e.aim-S.camy-28)
				end

			elseif ai=="plant" then
				if abs(P.x-e.x)<28 and e.t%4<0.1 then
					e.t=e.t-dt
				else
					e.y=e.base+16-max(0,min(1,math.sin(e.t*1.6)*2))*16
				end

			elseif ai=="swim" then
				swim(e,dt)

			elseif ai=="fly" then
				e.x,e.y=e.x+e.vx*dt,e.base+math.sin(e.t*3)*(prop(e,"wave") or 24)

			elseif ai=="crush" then
				if not e.mode and abs((P.x+P.w/2)-(e.x+e.w/2))<e.w/2+(prop(e,"range") or 24) and P.y>e.y then
					e.mode="fall"
				end
				if e.mode=="fall" then
					e.vy=min(e.vy+900*dt,260)
					move(e,dt)
					if e.ground then
						e.mode,e.rest="rise",1
						C.sfx("impact",e)
						F.shake(prop(e,"impact_shake") or 4,C.v("impact_shake_frequency",25),prop(e,"impact_shake_time") or 0.3)
						for _,pn in ipairs(C.particles("impact",e)) do fx(pn,e.x+e.w/2,e.y+e.h-3) end
					end
				elseif e.mode=="rise" then
					e.rest=e.rest-dt
					if e.rest<=0 then
						e.y=max(e.base,e.y-40*dt)
						if e.y==e.base then e.mode=nil end
					end
				end

			elseif ai=="leap" then
				e.vy=e.vy+500*dt
				e.y=e.y+e.vy*dt
				if e.y>e.base then e.y,e.vy=e.base,-(prop(e,"jump") or 280) end

			elseif ai=="shy" then
				-- Creeps closer only while the player looks away.
				e.hiding=(e.x-P.x)*P.face>0
				if not e.hiding then
					local v=(prop(e,"speed") or 30)*dt
					e.x,e.y=e.x+(P.x>e.x and v or -v),e.y+(P.y>e.y and v or -v)
					e.vx=P.x>e.x and 1 or -1
				end

			elseif e.down then
				e.down=e.down-dt
				e.vy=min(e.vy+900*dt,240)
				local vx=e.vx
				e.vx=0
				move(e,dt)
				e.vx=vx
				if e.down<=0 then
					e.down=nil
					C.sfx("recover",e)
				end

			elseif AI[ai] then
				AI[ai](e,dt)

			elseif ai~="still" then
				local wet=inWater(e.x+e.w/2,e.y+e.h/2)
				e.vy=min(e.vy+(wet and 200 or d.gravity or Sm.acc("npc_gravity"))*dt,wet and 40 or Sm.spd("npc_max_fall"))
				local vx=e.vx
				if wet then e.vx=vx*0.6 end
				move(e,dt)
				e.vx=vx

				if e.hitx then
					e.vx=-vx
					emit(e,"bounce")
					C.sfx("collide",e,"none")
				end
				if e.kicked and e.sideEnt then powHit(e.sideEnt) end

				if e.ground then
					if ai=="hop" then e.vy=-(prop(e,"jump") or 200) end
					if ai=="shot" then e.vy=-150 end
					if d.edge_turn==1 and not e.onEnt and not e.slope and not e.shelled
						and not blocks(floor((e.x+(e.vx>0 and e.w or 0))/T),floor((e.y+e.h+1)/T),0,e.y+e.h) then
						e.vx=-e.vx
					end
				end

				if d.freeze and (e.ground or e.hitx) then
					e.dead=true
					for _,pn in ipairs(C.particles("destroy_wall",e)) do fx(pn,e.x,e.y) end
				end
				if ai=="shot" and (e.hitx or e.x<S.camx or e.x>S.camx+G.vw) then
					e.dead=true
				end
			end

			if ai=="flop" and not e.dead then
				-- Contact is handled by the Whomp itself; here only riding and outputs.
				if P.onEnt==e then P.x=P.x+e.x-ox end
				if P.x<e.x+e.w+1 and e.x<P.x+P.w+1 and P.y<e.y+e.h+1 and e.y<P.y+P.h+1 then
					emit(e,"touched")
				end
			end

			if d.kind=="platform" then
				e.ridden=false
				if not e.invisible and P.vy>=0 and P.x+P.w>ox and P.x<ox+e.w
					and (P.prevFeet or 0)<=oy+5 and P.y+P.h>=e.y-4 then
					P.x,P.y,P.vy,P.ground,P.pound=P.x+e.x-ox,e.y-P.h,0,true,nil
					e.ridden=true
				end
			else
				if d.kind=="shot" or e.kicked then
					for _,o in ipairs(S.ents) do
						if o~=e and not o.dead and not o.hidden and o.awake and o.d.kind=="enemy" and overlap(e,o) then
							if o.frozen then
								if not d.freeze then It.thaw(o) end
							elseif d.freeze then
								M_freeze(o,d.freeze)
							else
								kill(o,e)
							end
							if d.kind=="shot" then
								e.dead=true
								break
							end
						end
					end
				end

				if not e.dead and d.kind~="shot" and ai~="flop" and not e.thrown
					and e~=P.hold and overlap(P,hitbox(e)) then
					emit(e,"touched")
					local proofMode=tonumber(prop(e,"twirl_pound")) or 0
local twirlContact=P.wild
	and P.spinJump
	and P.twirlSound
	and P.twirlSound.kind=="twirl"
	and d.kind=="enemy"

local twirlOldHP,twirlOldDead,twirlOldFuse=e.hp,e.dead,e.fuse
					C.sfx("touch",e,"none")

					if rules.grab==1 and not P.hold and down(cfg.keys.run)
						and (d.grabbable==1 or (e.shelled and not e.kicked)) then
						pickup(e)

					elseif d.kind=="prop" then

					elseif d.kind=="hazard" then
						if proofMode==1 and (P.pound or P.wild) and P.vy>0 then
							P.pound,P.vy,P.y=nil,-phys.bounce,hitbox(e).y-P.h-1
						else
							hurt(1,e)
						end

					elseif d.kind=="item" then
						e.dead=true
						emit(e,"collected")
						collect(e)
						M.count("collect",d.id)

					elseif P.star>0 or (P.sliding and abs(P.vx)>40 and d.stomp~="hurt") then
						kill(e,P)

					elseif e.down then

					else
						local box=hitbox(e)
						local stomp=not P.wet and P.vy>0 and P.y+P.h-box.y<9 and d.stomp~="hurt"

						-- Ground pound wins over a spin: it must always be cancelled by the bounce,
						-- otherwise it drives the player back into an immune NPC forever.
						local attack=P.pound or (P.wild and P.vy>0 and P.y+P.h-box.y<10)
						if stomp or attack then e.byStomp=true end

						if attack then
							if proofMode==2 or (P.pound and proofMode==0 and d.stomp=="hurt") then
								hurt(prop(e,"damage"),e)
							elseif proofMode==0 and d.stomp~="hurt" and d.invincible~=1 then
								if not P.pound and e.hp then e.hp=max(1,e.hp-1) end
								e.byStomp=true
								kill(e,P,P.pound and "ground_pound" or "spin")
							end

							if G.state=="play" then
								P.pound,P.jumpHold,P.vy,P.y=nil,0,-phys.bounce,box.y-P.h-1
								e.grace=0.25
							end

							-- If the twirl touched an entity without damaging
							-- either side, play the miss sound immediately.
							if P.wild and P.twirlSound
								and P.twirlSound.kind=="twirl"
								and not P.twirlSound.entityHit
								and not P.twirlSound.playerHit then
								M.finishTwirlSounds()
							end

							stomp=nil
						end

						if stomp==nil then
						elseif e.shelled and not e.kicked then
							e.kicked,e.grace,e.combo=true,0.25,0
							e.vx=(P.x<e.x and 1 or -1)*(d.kick_speed or 180)
							C.sfx("kick",e)
							if stomp then P.vy=-phys.bounce end

						elseif stomp then
							P.y=e.y-P.h
							M.bounce()

							if d.stomp=="collapse" then
								e.down=prop(e,"revive") or 5
								chain(P,e)
								C.sfx("stomp",e)

							elseif d.stomp_into and R.npcs[d.stomp_into] then
								e.d,e.p=R.npcs[d.stomp_into],{}
								e.vx=-(tonumber(e.d.speed) or 0)
								e.vy,e.grace=0,0.3
								chain(P,e)
								C.sfx("stomp",e)

							elseif d.stomp=="anger" then
								M_anger(e)
								chain(P,e)
								C.sfx("stomp",e)

							elseif d.stomp=="shell" then
								e.shelled,e.kicked,e.vx,e.p.path,e.grace=true,false,0,nil,0.2
								chain(P,e)
								C.sfx("stomp",e)

							else
								kill(e,P,"stomp")
							end

						elseif not (e.grace and e.grace>0) then
							hurt(prop(e,"damage"),e)
						end
					end
									if twirlContact then
					local damaged=
						twirlOldHP~=e.hp
						or (not twirlOldDead and e.dead)
						or twirlOldFuse~=e.fuse

					M.twirlEntityContact(e,damaged)
				end
				end

				if e.grace then e.grace=e.grace-dt end
				if e.y>S.h*T or (not e.p.path and not e.origin and S.auto==0 and not S.free and e.x<S.camx-64) then
					e.dead=true
				end
			end
		end
	end

	It.collide()
	Wd.logic(S.ents)
	springContacts(dt)
	attach()

	for i=#S.ents,1,-1 do
		if S.ents[i].dead then table.remove(S.ents,i) end
	end
end

local function updatePhysicsTiles(dt)
	local tiles=S.physicsTiles or {}

	for i=#tiles,1,-1 do
		local q=tiles[i]

		if q.dead then
			table.remove(tiles,i)
		else
			q.t=q.t+dt
			local oldX,oldY=q.x,q.y
			local impact=math.max(math.abs(q.vx),math.abs(q.vy))
			local liquid=physicsLiquidAt(q.x+q.w/2,q.y+q.h/2)

			if not liquid then
				for _,pt in ipairs({
					{q.x+2,q.y+2},
					{q.x+q.w-2,q.y+2},
					{q.x+2,q.y+q.h-2},
					{q.x+q.w-2,q.y+q.h-2}
				}) do
					liquid=physicsLiquidAt(pt[1],pt[2])
					if liquid then break end
				end
			end

			if liquid and liquid:find("lava") and q.lavaDestroy==1 then
				q.dead=true
				fx(q.particle,q.x,q.y)
				R.playNPC(q.sound)
			else
				local gravity=q.gravity
				if liquid and (liquid=="water" or liquid=="poison") then
					gravity=gravity*max(0,1-q.buoyancy)
					q.vx=q.vx*max(0,1-q.waterDrag*dt)
				end

				q.vy=min(q.vy+gravity*dt,q.maxFall)
				local beforeY=q.vy
				move(q,dt)

				if q.hitx then q.vx=-q.vx*(q.bounce or 0) end

				if q.ground then
					q.vx=q.vx*max(0,1-q.friction*dt)
					if abs(q.vx)<3 then q.vx=0 end

					if beforeY>q.minImpact then
						fx(q.particle,q.x+q.w/2,q.y+q.h-2)
						R.playNPC(q.sound)
						if q.bounce>0.01 then
							q.vy=-beforeY*q.bounce
							q.ground=false
						end
					end
				end

				local function struck(obj)
					local horizontal=q.x<obj.x+obj.w and obj.x<q.x+q.w
					local overlapNow=overlap(q,obj)
					local crossed=horizontal and oldY+q.h<=obj.y+5 and q.y+q.h>=obj.y
					return overlapNow or crossed
				end

				if impact>=q.minImpact and q.killPlayer==1 and struck(P) then
					die(q)
				elseif impact>=q.minImpact and struck(P) and not q.hitSet[P] then
					q.hitSet[P]=true
					hurt(tonumber(prop(q,"damage")) or 1,q)
				end

				for _,o in ipairs(S.ents) do
					if not q.dead and not o.dead and o.d and o.d.kind=="enemy" and not q.hitSet[o] and struck(o) then
						q.hitSet[o]=true
						if impact>=q.minImpact and q.killNPCs==1 then
							if prop(o,"ai")=="flop" then
								flopHit(o,"physics",q)
							else
								o.byStomp=true
								o.inv=0
								o.hp=nil
								kill(o,q)
							end
						end
					end
				end

				if q.life>0 and q.t>=q.life then q.dead=true end
				if q.y>S.h*T+T*4 then q.dead=true end
			end
		end
	end
end

function G.update(dt)
	view()
	if G.state~="play" then
		stopAllAmbient()
	end
	if S then
		local ease=math.min(1,dt/math.max(0.01,S.cameraEase or 0.8))
		S.zoom=(S.zoom or 1)+((S.zoomTarget or 1)-(S.zoom or 1))*ease
		S.angle=(S.angle or 0)+((S.angleTarget or 0)-(S.angle or 0))*ease
	end

	if G.state=="play" then
		Parts.update(S.fx,dt,function(tx,ty) return blocks(tx,ty) end)

		-- Objects and tiles that give off particles.
		for _,e in ipairs(S.ents) do
			local name=prop(e,"emit") or (e.d.kind=="emitter" and prop(e,"effect"))
			if name and not e.off and not e.dead and e.x<S.camx+G.vw+32 and e.x+e.w>S.camx-32 then
				Parts.emit(S.fx,e,name,prop(e,"emit_rate") or prop(e,"rate"),dt,e.x,e.y,e.w,e.h)
			end
		end

		S.tileClock=(S.tileClock or 0)+dt
		if S.tileClock>=0.25 then
			S.tileClock=S.tileClock-0.25
			for ty=floor(S.camy/T),floor(S.camy/T)+15 do
				for tx=floor(S.camx/T),floor((S.camx+G.vw)/T) do
					local t=tileAt(tx,ty)
					if t and t.emit and love.math.random()<(t.emit_rate or 1)*0.25 then
						fx(t.emit,tx*T,ty*T)
					end
				end
			end
		end

		if not P.goal and not G.worldMode then time=time-dt*cfg.game.timer_rate end
		noteT=noteT-dt
		S.solids={}

		for _,e in ipairs(S.ents) do
			if e.solidBody and not e.dead and not e.off then S.solids[#S.solids+1]=e end
		end
		for _,q in ipairs(S.physicsTiles or {}) do
			if not q.dead then S.solids[#S.solids+1]=q end
		end

		F.shakeUpdate(dt)
		for _,sec in ipairs(secs) do
			if sec.swap then
				sec.swap.t=sec.swap.t-dt
				if sec.swap.t<=0 then
					emit(sec.swap.by,"expired")
					unswap(sec)
				end
			end
		end

		if time<=0 and not P.goal and G.state=="play" then die() end

		local sequenceBusy=sequences(dt)
		if G.worldMode then
			if G.state=="play" and not sequenceBusy then
				Wd.update(dt)
				if G.worldMode and G.state=="play" then updateEnts(dt); R.setZone(S.soundfx) end
			end
		elseif sequenceBusy then
			if G.state=="play" then syncPlayerState(dt) end
		elseif G.state=="play" then
			updatePlayer(dt)
			if G.state=="play" then
				updateEnts(dt)
				updatePhysicsTiles(dt)
				M.finishTwirlSounds()
				R.setZone(S.soundfx)
			end
		end

		for k,d in pairs(S.donuts) do
			d.t=d.t-dt
			if d.t<=0 and S.tiles[k] then
				S.tiles[k]=nil
				table.insert(S.fx,{
					raw=R.tiles[d.id],
					d={gravity=500},
					x=d.x,y=d.y,
					vx=0,vy=0,
					life=1.5,max=1.5,ph=0
				})
			elseif d.t<=-4 then
				S.tiles[k]=d.id
				S.donuts[k]=nil
			end
		end

		for k,v in pairs(S.bumps) do
			if v>dt then
				S.bumps[k]=v-dt
			else
				S.bumps[k]=nil
				S.bumpAnim[k]=nil
			end
		end

	elseif G.state=="dead" or G.state=="clear" then
		syncPlayerState(dt)
		local d=G.state=="dead" and P.dying
		if d then
			d.t=d.t+dt
			if d.t>0.45 then
	d.vy=d.vy+C.v("death_gravity",750)*dt
	d.y=d.y+d.vy*dt
end
		end

		wait=wait-dt
		if wait>0 then return end

		if G.state=="clear" then
			check=nil
			local n=G.goto_ or L.next
			if G.ctx then
				G.returnWorld(true)
			elseif G.test then
				G.state="edit"
			elseif n~="" then
				G.carry=P.mount
				G.start(tostring(n),P.form)
			else
				G.state="win"
			end
		elseif G.ctx and G.lives>0 then
			G.returnWorld(false)
		elseif G.test then
			G.state="edit"
		elseif G.lives>0 then
			G.start(G.name)
		else
			G.state="over"
		end
	end
end

function G.key(key)
	if not P or G.state~="play" then return end
	if G.worldMode then Wd.key(key,cfg.keys); return end
	local twirlKey=O.custom.twirl and cfg.keys.twirl or (rules.twirl_key or cfg.keys.twirl)
	if P.hold and rules.grab_jump==0 and key==cfg.keys.jump then return end
	if G.state~="play" or (P.auto and not G.autoKey) or P.warp or P.goal then return end

	if key==cfg.keys.reserve and G.reserve then
		local id=G.reserve
		local d=R.npcs[id]

		if d then
			local x=max(S.camx+8,min(S.camx+G.vw-24,P.x+P.w/2-8))
			local itemProps={
				reserve_spawn=1,
				ai="reserve_drop",
				reserve_drop_gravity=tonumber(rules.reserve_drop_gravity) or 900,
				reserve_drop_max_fall=tonumber(rules.reserve_drop_max_fall) or 180
			}

			local item=make(id,x,S.camy-24,itemProps)
			if item then
				item.awake=true
				item.vx=0
				item.vy=tonumber(rules.reserve_drop_speed) or 35
				item.ground=false
				item.reserveOriginalAI=d.ai
				table.insert(S.ents,item)
				G.reserve=nil
				C.sfx("reserve")
			end
		else
			G.reserve=nil
		end

	elseif key==twirlKey and (P.mount or (rules.twirl==1 and not P.wet)) then
		M.spinKey()
	elseif key==cfg.keys.jump and P.sand then
		P.vy,P.ground=-P.sand.jump,false
		C.sfx("jump")
	elseif key==cfg.keys.jump then
		M.jumpKey()
	elseif key==cfg.keys.down then
		M.downKey()
	elseif key==cfg.keys.run and M.runKey() then
		return
	elseif key==cfg.keys.run and P.f.shoot then
		local n=0
		for _,e in ipairs(S.ents) do
			if e.d.kind=="shot" then n=n+1 end
		end

		local s=n<2 and make(P.f.shoot,P.x+P.w/2,P.y+6)
		if s then
			s.vx,s.awake=P.face*(s.d.speed or 180),true
			table.insert(S.ents,s)
			C.sfx("fire")
		end
	end
end

function G.draw()
	view()
	local g=love.graphics
	local s=min(g.getWidth()/G.vw,g.getHeight()/240)
	local ox,oy=(g.getWidth()-G.vw*s)/2,(g.getHeight()-240*s)/2
	g.translate(ox,oy)
	g.scale(s)
	g.setColor(1,1,1)

	if G.state=="title" or G.state=="over" or G.state=="win" then
		local msg={title="title",over="GAME OVER",win="CONGRATS! YOU HAVE COMPLETED THE GAME!"}
		msg.title="SUPER MARIO BROTHERS: PLATUM"
		g.printf(
			msg[G.state].."\n\n"..O.get("global_start")..": play\n"
				..O.get("global_editor")..": editor\n"
				..O.get("global_options")..": options\n\nScore "..G.score,
			0,70,G.vw,"center"
		)
		return
	end

	local k=max(1,min(6,math.ceil(s-0.01)))
	if not cv or G.cvw~=G.vw or G.cvk~=k then
		cv,G.cvw,G.cvk=g.newCanvas(G.vw*k,240*k),G.vw,k
		cv:setFilter("linear","linear")
	end

	g.origin()
	g.setCanvas(cv)
	local shx,shy=F.shakeOffset()
	local camx,camy=S.camx+shx,S.camy+shy

g.push()
g.scale(k)
R.background(S.bg,camx,camy,G.vw,240,1,0,k,S.w*T,S.h*T)
R.drawBackgroundFront(S.bg,camx,camy,G.vw,240,now,S.w*T,S.h*T)
g.push()
g.translate(-floor(camx),-floor(camy))
	local now=love.timer.getTime()

	local function extra(from,to)
		for n=from,to do
			for key,id in pairs(S.layers[n] or {}) do
				local t,x,y=R.tiles[id],key%65536*T,floor(key/65536)*T
				if t and x>camx-T and x<camx+G.vw and y>camy-T and y<camy+240 then
					g.setColor(1,1,1)
					R.draw(t,x,y,now)
				end
			end
		end
	end

	local function layer(liquid)
		for ty=floor(camy/T),floor(camy/T)+16 do
			for tx=floor(camx/T),floor(camx/T)+floor(G.vw/T)+1 do
				local t=tileAt(tx,ty)
				if t and (t.liquid==1)==liquid and t.hidden~=1 then
					local key=V.key(tx,ty)
					local info=S.bumpAnim[key]
					local b=S.bumps[key]
					local y=ty*T

					if info and b then
						y=y-math.sin(b/info.duration*math.pi)*info.height
					end

					local above=liquid and tileAt(tx,ty-1)
					if not (liquid and F.water(t,tx*T,y,not (above and above.liquid==1),now)) then
						if t.rot then
							g.draw(t.img,t.quads[1],tx*T+8,y+8,math.rad(t.rot),1,1,8,8)
						else
							R.draw(t,tx*T,y,now)
						end
					end
				end
			end
		end
	end

	local function listedSprite(list,index,fallback,t)
		if list then
			local selected,last
			local count=0
			for token in tostring(list):gmatch("[^,%s]+") do
				count=count+1
				last=token
				if count==index then
					selected=token
					break
				end
			end

			selected=selected or last
			if selected then
				local id,frame=selected:match("^([%w_%-]+)@(%d+)$")
				id=id or selected
				local sprite=R.npcs[id]

				if sprite then
					local frameTime=t
					if frame then
						local f=max(1,min(#sprite.quads,tonumber(frame) or 1))
						frameTime=(f-1)/(sprite.fps or 6)
					end
					return sprite,frameTime
				end
			end
		end
		return fallback,t
	end

	-- Draw a chain using tile sprite segments rather than circles or lines.
	local function drawSpriteChain(tileId,x1,y1,x2,y2,spacing,scale)
		local tile=R.tiles[tostring(tileId or "")]
			or R.tiles[tostring(C.v("chain_tile","cave:vine"))]

		if not tile or not tile.img or not tile.quads then return end

		local dx,dy=x2-x1,y2-y1
		local length=math.sqrt(dx*dx+dy*dy)
		local step=max(2,tonumber(spacing) or 8)
		local size=tonumber(scale) or 0.5
		local count=max(1,floor(length/step))

		local angle
		if math.atan2 then
			angle=math.atan2(dy,dx)
		else
			angle=math.atan(dy/(dx==0 and 0.0001 or dx))
			if dx<0 then angle=angle+math.pi end
		end

		for i=0,count do
			local p=i/count
			local x=x1+dx*p
			local y=y1+dy*p
			g.draw(
				tile.img,
				tile.quads[1],
				x,y,
				angle,
				size,size,
				tile.fw/2,tile.fh/2
			)
		end
	end

	local function drawHangingChain(e)
		if not e.hx or not e.hy then return end
		if tonumber(prop(e,"hang"))~=1 and prop(e,"ai")~="swing" then return end

		local x1=e.hx+(tonumber(prop(e,"hang_x")) or 0)*T+e.w/2
		local y1=e.hy+(tonumber(prop(e,"hang_y")) or 0)*T+e.h/2
		local x2=e.x+e.w/2
		local y2=e.y+e.h/2

		drawSpriteChain(
			prop(e,"chain_tile"),
			x1,y1,x2,y2,
			prop(e,"chain_spacing") or 8,
			prop(e,"chain_scale") or 0.5
		)
	end

	local function drawLeashPost(e)
		if prop(e,"ai")~="leash" or not e.post or e.free then return end

		local postX=e.post
		local postY=e.postY or (e.ay+e.h)
		local chainX=e.x+e.w/2
		local chainY=e.y+e.h/2

		drawSpriteChain(
			prop(e,"chain_tile"),
			postX,postY,
			chainX,chainY,
			prop(e,"chain_spacing") or 8,
			prop(e,"chain_scale") or 0.5
		)

		-- Reuse the existing platform sprite for the post.
		local postId=tostring(prop(e,"post_sprite") or C.v("leash_post_sprite","platform"))
		local postSprite=R.npcs[postId]

		if postSprite then
			local scale=tonumber(prop(e,"post_scale")) or 0.7
			g.draw(
				postSprite.img,
				postSprite.quads[1],
				postX,postY,
				math.pi/2,
				scale,scale,
				postSprite.fw/2,postSprite.fh/2
			)
		end
	end

	local function npcs(plants)
		for _,e in ipairs(S.ents) do
			local d=e.d

			if d.action=="goal" and not plants then
				local px,lit=e.x+e.w/2,e.lit or 0
				local style=prop(e,"style") or "flag"

				if style=="flag" then
					g.setColor(0.35,0.25,0.2)
					g.rectangle("fill",px-1,e.y,2,e.h)
					R.color(prop(e,"color") or "230,115,76",1)
					g.rectangle("fill",px+1,e.y+e.h-12-lit*(e.h-28),14,9)

				elseif style=="gate" then
					R.color(prop(e,"color") or "230,115,76",1)
					g.rectangle("fill",e.x-8,e.y,3,e.h)
					g.rectangle("fill",e.x+e.w+5,e.y,3,e.h)
					g.rectangle("fill",e.x-8,e.y,e.w+16,4)
				end

				if style~="instant" then
					g.setColor(1,0.85,0.35,0.15+lit*0.35)
					g.circle("fill",px,e.y+6,7+lit*9)
					g.setColor(1,1,1)
					R.draw(d,e.x,e.y-2)
				end

			elseif d.ai=="plant" then
				if plants and not e.off and not e.hidden then
					-- Only the part that has left the pipe is drawn, rotated to face its direction.
					local vis=floor(e.ext*(prop(e,"length") or 22))
					local frame=d.quads[math.floor(e.t*0+now*(d.fps or 4))%#d.quads+1]
					local qx,qy=frame:getViewport()
					e.quad=e.quad or g.newQuad(0,0,d.fw,d.fh,d.img:getDimensions())
					e.quad:setViewport(qx,qy,d.fw,max(1,min(d.fh,vis/e.size)))
					local rot=({up=0,down=math.pi,left=-math.pi/2,right=math.pi/2})[e.dir]
					g.draw(d.img,e.quad,floor(e.ax),floor(e.ay),rot,e.size,e.size,d.fw/2,min(d.fh,vis/e.size))
				end

			elseif d.kind~="trigger" and d.kind~="start" and d.kind~="light" and d.kind~="emitter"
				and d.kind:sub(1,4)~="map_" and d.kind~="relay"
				and not e.off and (prop(e,"ai")=="plant")==plants then

				-- Render sprite chains and leash posts separately from the NPC body.
				drawHangingChain(e)
				drawLeashPost(e)

				local x,y=e.x+(e.w-d.fw)/2,e.y+e.h-d.fh

				if e.shelled and d.shell then
					if prop(e,"shell_tint") then R.color(prop(e,"shell_tint"),1) end
					local shellH=d.shell:getHeight()
					local shellOffset=tonumber(prop(e,"shell_y_offset")) or 0
					g.draw(d.shell,floor(x),floor(e.y+e.h-shellH+shellOffset))
					g.setColor(1,1,1,1)

				elseif e.tile then
					R.draw(e.tile,e.x,e.y,e.t)

				elseif e.orbs then
					for _,o in ipairs(e.orbs) do
						R.draw(d,o.x-4,o.y-4,e.t)
					end

				else
					x,y=e.x+(e.w-d.fw*e.size)/2,e.y+e.h-d.fh*e.size
					g.setColor(1,1,1,(e.hiding or (e.inv and e.inv%0.2>0.1)) and 0.5 or 1)

					if e.fuse and e.fuse%(e.fuse<1 and 0.12 or 0.3)<(e.fuse<1 and 0.06 or 0.15) then
						g.setColor(1,0.35,0.3)
					end

					if e.line then
						g.setColor(1,1,1,0.6)
						g.line(e.x+e.w/2,e.line-4,e.x+e.w/2,e.y+2)
						g.setColor(1,1,1)
					end

					if e.angry then R.color(prop(e,"angry_tint"),1) end

					if d.stacked==1 then
						local list=e.angry and prop(e,"angry_stack_sprites") or nil
						list=list or prop(e,"stack_sprites")
						for i=1,(e.hp or 1)-1 do
							local sprite,frameTime=listedSprite(list,i,d,e.t)
							local sx=e.x+(e.w-sprite.fw*e.size)/2
							local sy=e.y+e.h-sprite.fh*e.size-i*12*e.size
							R.draw(sprite,sx,sy,frameTime,false,e.size)
						end
					end

					if e.trail then
						local list=e.angry and prop(e,"angry_segment_sprites") or nil
						list=list or prop(e,"segment_sprites")

						for i=tonumber(prop(e,"segments")) or 4,1,-1 do
							local q=e.trail[i*14]
							if q then
								local sprite,frameTime=listedSprite(list,i,d,e.t+i*0.1)
								local drawSize=e.size*0.8
								local sx=q[1]+(e.w-sprite.fw*drawSize)/2
								local sy=q[2]+e.h-sprite.fh*drawSize+2
								R.draw(sprite,sx,sy,frameTime,e.vx>0,drawSize)
							end
						end
					end

					if prop(e,"ai")=="flop" then
						if not e.invisible then
							local spriteState=e.state=="falling" and "jump" or (e.state or "idle")
							local sprite=(d.stateSprites and d.stateSprites[spriteState]) or d
							local sx=e.x+(e.w-sprite.fw*e.size)/2
							local sy=e.y+e.h-sprite.fh*e.size
							R.draw(sprite,sx,sy,e.stateClock or 0,(e.face or 1)<0,e.size)
						end

					elseif prop(e,"ai")=="swoop" then
						if not e.invisible then
							local spriteState=e.state or "perch"
							local sprite=(d.stateSprites and d.stateSprites[spriteState]) or d
							local sx=e.x+(e.w-sprite.fw*e.size)/2
							local sy=e.y+e.h-sprite.fh*e.size
							R.draw(sprite,sx,sy,e.stateClock or 0,(e.face or 1)<0,e.size)
						end

					elseif e.down then
						R.draw(d,x,y+d.fh*e.size*0.6,0,false,e.size,0.4)

					elseif d.rotates==1 and not e.invisible then
						e.rot=(e.rot or 0)+(e.x-(e.lx or e.x))/max(4,e.w/2)
						e.lx=e.x
						g.draw(
							d.img,
							d.quads[1],
							x+d.fw*e.size/2,
							y+d.fh*e.size/2,
							e.rot,
							e.size,e.size,
							d.fw/2,d.fh/2
						)

					elseif not e.invisible then
						local squash=prop(e,"ai")=="spring" and (e.springScale or 1) or 1
						R.draw(d,x,y,e.t,(e.face or e.vx)>0,e.size,squash)
					end

					g.setColor(1,1,1)
				end
			end
		end
	end

	npcs(true)

	local function player()
		local graphics=love.graphics
		local f=P.f
		local state=playerState()
		local sprite,sequence,fps,sx,sy,ox,oy,rotation,originX,originY,tint,alpha=
			playerSprite(f,state)

		local frame=sequence[floor((P.stateTime or 0)*fps)%#sequence+1]
		local q=sprite.quads[frame+1] or sprite.quads[1]
		local fw,fh=sprite.fw,sprite.fh
local face=P.face or 1

local death=P.dying
local drawX=G.state=="dead" and death and death.x or P.x
local drawY=G.state=="dead" and death and death.y or P.y
local lift=(P.mount and G.state~="dead") and 7 or 0

local cx,feet

if G.state=="dead" then
	cx=floor(drawX+originX*face*sx-ox)
	feet=floor(drawY+originY*sy-oy)
else
	cx=floor(drawX+P.w/2)
	feet=floor(drawY+P.h)-lift
end
		local face=P.face

		if P.spin>0 or P.flip>0 or (P.twirl or 0)>0 then
			face=floor(love.timer.getTime()*24)%2==0 and 1 or -1
		end

		local red,green,blue=tostring(tint or "255,255,255"):match("(%d+)%D+(%d+)%D+(%d+)")
		red,green,blue=tonumber(red) or 255,tonumber(green) or 255,tonumber(blue) or 255

		if P.mount then M.draw(g) end

		if P.inv%0.2<0.1 then
			if P.star>0 then
				graphics.setColor(love.math.random(),1,love.math.random(),alpha)
			else
				graphics.setColor(red/255,green/255,blue/255,alpha)
			end

			graphics.draw(
				sprite.img,q,
				cx+ox,feet+oy,
				rotation,
				face*sx,sy,
				originX,originY
			)
		end

		if P.spin>0 then
			graphics.setColor(1,1,1,0.7)
			graphics.ellipse("line",cx,P.y+P.h-8,16,5)
		end

		graphics.setColor(1,1,1)
		local behind=P.behind

		if behind then
			R.draw(
				behind.d,
				behind.x+(behind.w-behind.d.fw*behind.size)/2,
				behind.y+behind.h-behind.d.fh*behind.size,
				behind.t,false,behind.size
			)
		end
	end

	extra(-3,-1)

if P.warp and P.warp.style~="door" then
	if G.state~="dead" and not G.worldMode then player() end
	layer(false)
	npcs(false)
else
	layer(false)
	npcs(false)
	if G.state~="dead" and not G.worldMode then player() end
end
	Wd.draw(now)

	for _,line in ipairs(S.slopeLines or {}) do
		if tonumber(line.visible)==nil or tonumber(line.visible)~=0 then
			local cr,cg,cb=tostring(line.color or "255,190,72"):match("(%d+)%D+(%d+)%D+(%d+)")
			local alpha=tonumber(line.alpha) or 1
			if tonumber(line.enabled)==0 or tonumber(line.solid)==0 then alpha=alpha*0.35 end
			g.setColor((tonumber(cr) or 255)/255,(tonumber(cg) or 190)/255,(tonumber(cb) or 72)/255,alpha)
			g.setLineWidth(max(1,min(6,tonumber(line.thickness) or 2)))
			g.line(line.x1,line.y1,line.x2,line.y2)
		end
	end

	g.setLineWidth(1)
	g.setColor(1,1,1)
	layer(true)

	for _,e in ipairs(S.ents) do
		if e.d.action=="quicksand" and not e.off then
			g.setColor(0.85,0.68,0.35,0.7)
			g.rectangle("fill",e.x,e.y,e.w,e.h)
		elseif e.d.action=="body" and not e.off then
			Waves.draw(
				g,e,prop(e,"liquid"),S.camx,G.vw,
				R.tiles[prop(e,"tile") or ""],
				prop(e,"color"),
				tonumber(prop(e,"alpha"))
			)
		elseif e.frozen then
			g.setColor(0.6,0.85,1,0.55)
			g.rectangle("fill",e.x-2,e.y-2,e.w+4,e.h+4)
			g.setColor(0.9,0.97,1)
			g.rectangle("line",e.x-2,e.y-2,e.w+4,e.h+4)
		end
	end

	g.setColor(1,1,1)
	extra(1,3)

	for _,q in ipairs(S.physicsTiles or {}) do
		if not q.dead then
			if q.cells then
				for _,cell in ipairs(q.cells) do
					local tile=R.tiles[cell.id]
					if tile then R.draw(tile,q.x+cell.dx,q.y+cell.dy,now) end
				end
			else
				local tile=R.tiles[q.id]
				if tile then R.draw(tile,q.x,q.y,now) end
			end
		end
	end

	for _,wall in ipairs(S.walls) do
		if wall.alpha<0.99 then
			holeShader(
				P.x+P.w/2-floor(camx),
				P.y+P.h/2-floor(camy),
				(tonumber(rules.secret_radius) or 44)*min(1,(1-wall.alpha)/0.92),
				k
			)
		end

		for _,key in ipairs(wall.keys) do
			local t=R.tiles[S.front[key]]
			if t then
				g.setColor(1,1,1)
				g.draw(t.img,t.quads[1],key%65536*T,floor(key/65536)*T)
			end
		end
		g.setShader()
	end

	g.setColor(1,1,1)

	for _,e in ipairs(S.ents) do
		if e.d.action=="tide" and not e.off then
			if prop(e,"type")=="lava" then
				g.setColor(0.95,0.35,0.1,0.85)
			else
				g.setColor(0.2,0.45,0.9,0.5)
			end
			g.rectangle("fill",e.x,floor(e.y),e.w,e.h)
			g.setColor(1,1,1,0.7)
			g.rectangle("fill",e.x,floor(e.y),e.w,2)
			g.setColor(1,1,1)
		end
	end

	if S.frontParallax and S.frontParallax~="" and S.frontParallax~="none" then
		R.drawParallax(S.frontParallax,camx,camy,G.vw,240,now)
	end

	Parts.draw(S.fx)

	for _,e in ipairs(S.ents) do
		if e.d.action=="weather" and not e.off then
			F.weatherDraw(e,function(k) return prop(e,k) end,blocks)
		end
	end

	-- Foreground background layers are drawn before the lighting pass so
	-- they receive the same darkness and light falloff as the gameplay scene.
R.drawBackgroundFront(
	S.bg,
	camx,camy,
	G.vw,240,
	now,
	S.w*T,S.h*T
)

	local lights,env={},nil
	for _,e in ipairs(S.ents) do
		if not e.off and e.d.kind=="light" then
			local get=function(k) return prop(e,k) end
			if e.d.environment==1 then
				env=get
			else
				lights[#lights+1]={x=e.x+e.w/2,y=e.y+e.h/2,get=get}
			end
		end
	end

	-- Particle lights contribute when the scene already has an active lighting pass.
	-- A particle-only flash must not darken otherwise unlit sections.
	if env or #lights>0 then
		local solid=function(tx,ty)
			local t=tileAt(max(0,min(S.w-1,tx)),ty)
			return t~=nil and t.hidden~=1 and (t.block_light==1 or t.solid==1 and t.block_light~=0)
		end

		Light.tiles(lights,camx,camy,G.vw,240,tileAt)

		for _,e in ipairs(S.ents) do
			if not e.off and not e.hidden and e.d.kind~="light" then
				Light.emitter(lights,e.x+e.w/2,e.y+e.h/2,function(k) return prop(e,k) end)
			end
		end

		local n=0
		for _,q in ipairs(S.fx) do
			if q.d.light_radius and n<12 then
				n=n+1
				Light.emitter(lights,q.x,q.y,function(k)
					if k=="brightness" then
						return (tonumber(q.d.light_brightness) or 0.85)*min(1,(q.life/q.max)*4)
					end
					return q.d[k]
				end)
			end
		end

		Light.apply(Light.render(lights,env,camx,camy,G.vw,240,solid,{x=P.x+P.w/2,y=P.y+P.h/2}))
	end

	-- Draw the death sprite over the tiles and NPCs.
	if G.state=="dead" then
		g.setShader()
		player()
	end

	g.setColor(1,1,1)
	g.pop()
	g.pop()
	g.setCanvas()

	local z=S.zoom or 1
	g.setScissor(ox,oy,G.vw*s,240*s)
	postFx(S.post)

	if z<1 or (S.angle or 0)~=0 then
		-- Zoomed-out or tilted cameras show the sky colour, not black bars.
		local b=R.backgrounds[S.bg] or {}
		R.color(b.color or "0,0,0",1)
		g.rectangle("fill",ox,oy,G.vw*s,240*s)
		g.setColor(1,1,1)
	end

	if cv then
		g.draw(cv,ox+G.vw*s/2,oy+120*s,S.angle or 0,s*z/k,s*z/k,G.vw*k/2,120*k)
	end

	g.setShader()
	g.setScissor()
	g.translate(ox,oy)
	g.scale(s)

	if P.goal and P.goal.fade then
		g.setColor(0,0,0,P.goal.fade)
		g.rectangle("fill",0,0,G.vw,240)
		g.setColor(1,1,1)
	end

	if P.f.fly==1 then
		g.setColor(0,0,0,0.5)
		g.rectangle("fill",6,34,52,7)
		g.setColor(P.flight>0 and 0.3 or 1,0.85,0.2)
		g.rectangle("fill",7,35,50*(P.flight>0 and 1 or P.meter),5)
		g.setColor(1,1,1)
	end

	if P.mount and P.mount.ability then
		g.print(P.mount.ability,6,42)
	end

	if G.worldMode then
		Wd.hud()
	else
		g.print(("SCORE %06d  COIN %02d  x%d  TIME %d"):format(G.score,G.coins,G.lives,max(0,floor(time))),6,4)
	end
	g.printf(noteT>0 and note or G.worldMode and Wd.title() or L.name,0,18,G.vw,"center")
end

AI.bind({
	G=G,
	P=function() return P end,
	S=function() return S end,
	prop=prop,
	move=move,
	blocks=blocks,
	tileAt=tileAt,
	bump=bump,
	kill=kill,
	hurt=hurt,
	fx=fx,
	make=make,
	explode=explode,
	emit=emit,
	phys=function() return phys end,
	canSwim=canSwim,
	wet=wet,
	inWater=inWater,
	liquidAt=function(x,y)
		local t=tileAt(floor(x/T),floor(y/T))
		return t and t.liquid==1
	end,
	play=R.playNPC,sfx=C.sfx,
	flopHit=flopHit,
	shake=F.shake
})

M.bind({
	G=G,
	P=function() return P end,
	S=function() return S end,
	rules=function() return rules end,
	phys=function() return phys end,
	make=make,
	fx=fx,
	stateFx=stateFx,
	tileAt=tileAt,
	blocks=blocks,
	bump=bump,
	kill=kill,
	coin=coin,
	setForm=setForm,
	bounce=function() M.bounce() end,
	emit=emit,
	collect=collect,
	held=function(a) return down(cfg.keys[a]) end,
	solidPound=solidPound,
	wet=wet,
	twirlHeld=function()
		return down(O.custom.twirl and cfg.keys.twirl or (rules.twirl_key or cfg.keys.twirl))
	end,
	note=function(t)
		note,noteT=t,4
	end
})

It.bind({
	P=function() return P end,S=function() return S end,G=G,rules=function() return rules end,
	prop=prop,move=move,overlap=overlap,kill=kill,bump=bump,blocks=blocks,fx=fx,emit=emit,hurt=hurt,
	powHit=powHit,pickup=function(e) pickup(e) end,bounce=function() M.bounce() end,
	held=function(a) return down(cfg.keys[a]) end
})
Wd.bind({
	P=function() return P end,S=function() return S end,G=G,prop=prop,overlap=overlap,emit=emit,recolor=recolor,
	tileAt=tileAt,held=function(a) return down(cfg.keys[a]) end,note=function(t) note,noteT=t,4 end,
	sec=function() return P.section end,goLevel=function(l,c) G.goLevel(l,c) end
})

return G