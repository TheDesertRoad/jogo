-- Enemy and object behaviours. Each function moves one entity; contact rules stay in game.lua.
-- All numbers come from the NPC TXT and can be overridden per placed object.
local A={}
local C=require("src.cfg")
local W
local T=16
local floor,min,max,abs,sin,cos=math.floor,math.min,math.max,math.abs,math.sin,math.cos

function A.bind(api)
	W=api
end

local function n(e,k,d)
	return tonumber(W.prop(e,k)) or d
end

local function toward(e)
	local P=W.P()
	return (P.x+P.w/2)>(e.x+e.w/2) and 1 or -1
end

local function dist(e)
	local P=W.P()
	return abs(P.x-e.x),abs(P.y-e.y)
end

local function fall(e,dt)
	e.vy=min(e.vy+n(e,"fall_gravity",C.v("npc_gravity",900))*dt,n(e,"max_fall",C.v("npc_max_fall",260)))
	W.move(e,dt)
end

local function walk(e,dt,turnEdge)
	local vx=e.vx
	fall(e,dt)
	e.vx=vx
	if e.hitx then e.vx=-vx end
	if turnEdge and e.ground and not e.onEnt and not e.slope
		and not W.blocks(floor((e.x+(e.vx>0 and e.w or 0))/T),floor((e.y+e.h+1)/T),0,e.y+e.h) then
		e.vx=-e.vx
	end
end

local function spawn(id,x,y)
	local s=W.make(id,x,y)
	if s then
		s.awake=true
		table.insert(W.S().ents,s)
	end
	return s
end

local function shoot(e,id,vx,vy)
	local s=spawn(id,e.x+e.w/2-4,e.y+2)
	if s then
		s.vx,s.vy=vx,vy
		W.sfx("shoot",e)
	end
	return s
end

local function addTrail(e,count)
	e.trail=e.trail or {}
	table.insert(e.trail,1,{e.x,e.y})
	while #e.trail>count*14 do
		table.remove(e.trail)
	end
	return e.trail
end

function A.orbit(e,dt)
	e.cx,e.cy=e.cx or e.x,e.cy or e.y
	local a,r=e.t*n(e,"spin",2),n(e,"radius",0)
	e.x,e.y=e.cx+cos(a)*r,e.cy+sin(a)*r
end

function A.ambush(e,dt)
	local dx,dy=dist(e)
	if not e.woke then
		e.y=e.base
		if dx<n(e,"range",56) and dy<64 then
			e.woke=true
			e.vx=toward(e)*n(e,"speed",40)
		end
		return
	end
	walk(e,dt)
	if e.ground then
		e.vy=-n(e,"jump",200)
		e.vx=toward(e)*n(e,"speed",40)
	end
end

function A.burst(e,dt)
	e.clock=(e.clock or 0)+dt
	if e.clock>n(e,"every",1.4) then
		e.clock=0
		e.vx,e.vy=toward(e)*n(e,"speed",60),(W.P().y<e.y and -1 or -0.2)*n(e,"jump",90)
	end
	e.vx,e.vy=e.vx*(1-dt*1.5),min(30,e.vy+80*dt)
	if not W.wet(e.x+e.w/2,e.y+e.h/2) then
		fall(e,dt)
		return
	end
	local x,y=e.x+e.vx*dt,e.y+e.vy*dt
	if W.canSwim(e,x,e.y) then e.x=x else e.vx=-e.vx end
	if W.canSwim(e,e.x,y) then e.y=y else e.vy=0 end
end

function A.pursue(e,dt)
	local P=W.P()
	if not W.wet(e.x+e.w/2,e.y+e.h/2) then
		fall(e,dt)
		return
	end
	local dx,dy=P.x-e.x,P.y-e.y
	local d=max(1,math.sqrt(dx*dx+dy*dy))
	local v=n(e,"speed",35)*(d<n(e,"range",140) and 1 or 0.3)
	local x,y=e.x+dx/d*v*dt,e.y+dy/d*v*dt
	e.vx,e.vy=dx>0 and v or -v,0
	if W.canSwim(e,x,e.y) then e.x=x end
	if W.canSwim(e,e.x,y) then e.y=y end
end

function A.chase(e,dt)
	local dx,dy=dist(e)
	local speed=n(e,"speed",25)
	local target
	if dx<n(e,"range",90) and dy<n(e,"notice_height",48) then
		target=toward(e)*n(e,"charge",speed*2.2)
	else
		target=(e.vx>=0 and 1 or -1)*speed
	end
	-- Acceleration and turn damping make pursuers less jittery on tile edges.
	local accel=n(e,"accel",speed*5)
	e.vx=e.vx+(target-e.vx)*min(1,accel*dt/max(1,speed))
	walk(e,dt)
	if e.hitx and W.prop(e,"breaks")==1 then
		W.bump(floor((e.x+(e.vx>0 and -2 or e.w+2))/T),floor((e.y+e.h/2)/T))
	end
end

function A.flee(e,dt)
	local dx=dist(e)
	if dx<n(e,"range",80) then
		e.vx=-toward(e)*n(e,"speed",70)
		walk(e,dt)
		if e.ground and e.hitx then e.vy=-n(e,"jump",250) end
	else
		e.vx=0
		fall(e,dt)
	end
end

function A.thrower(e,dt)
	e.home=e.home or e.x
	e.clock=(e.clock or 0)+dt
	e.hopClock=(e.hopClock or 0)+dt
	local pace=sin(e.t*n(e,"pace_rate",1.3))*n(e,"speed",24)
	e.vx=pace
	fall(e,dt)

	-- Preserve the original occasional jump and Sledge Bro landing quake.
	if e.ground and e.hopClock>n(e,"hop_every",3) then
		e.hopClock=0
		e.vy=-n(e,"jump",220)
		e.air=true
	end

	if e.ground and e.air and e.vy==0 then
		e.air=false
		if W.prop(e,"quake")==1 then
			W.shake(n(e,"quake_shake",5),n(e,"quake_frequency",25),n(e,"quake_time",0.4))
			if W.P().ground then W.P().vy=-n(e,"quake_bump",90) end
		end
	end

	local id=tostring(W.prop(e,"shoot") or "mallet")
	local dir=toward(e)
	local vx=dir*n(e,"throw_x",80)
	local vy=-n(e,"throw_y",190)

	-- Fire the first projectile immediately, space the rest, then pause.
	-- Default values preserve one-shot throwers elsewhere in the game.
	if (e.volleyLeft or 0)>0 then
		e.volleyClock=(e.volleyClock or 0)+dt
		if e.volleyClock>=n(e,"volley_gap",0.28) then
			e.volleyClock=0
			shoot(e,id,vx,vy)
			e.volleyLeft=e.volleyLeft-1
			if e.volleyLeft<=0 then
				e.volleyLeft=0
				e.pauseClock=n(e,"volley_pause",0.9)
				e.clock=0
			end
		end
	elseif (e.pauseClock or 0)>0 then
		e.pauseClock=max(0,e.pauseClock-dt)
	else
		if e.clock>=n(e,"every",2) and dist(e)<n(e,"throw_range",180) then
			e.clock=0
			local count=max(1,floor(n(e,"volley",1)))
			shoot(e,id,vx,vy)
			e.volleyLeft=count-1
			e.volleyClock=0
			if e.volleyLeft<=0 then
				e.pauseClock=n(e,"volley_pause",0.9)
			end
		end
	end
	e.face=dir
end

function A.missile(e,dt)
	if W.prop(e,"boomerang")==1 then
		e.originX=e.originX or (e.x+e.w/2)
		e.originY=e.originY or (e.y+e.h/2)
		e.first=e.first or (e.vx>0 and 1 or -1)
		if not e.returning then
			e.vx=e.vx-e.first*n(e,"turn_accel",110)*dt
			if e.vx*e.first<=0 then e.returning=true end
		end
		if e.returning then
			local dx=e.originX-(e.x+e.w/2)
			local dy=e.originY-(e.y+e.h/2)
			local targetX=(dx>=0 and 1 or -1)*n(e,"return_speed",160)
			local targetY=max(-70,min(70,dy*2))
			e.vx=e.vx+(targetX-e.vx)*min(1,dt*8)
			e.vy=e.vy+(targetY-e.vy)*min(1,dt*5)
			if abs(dx)<8 and abs(dy)<8 then e.dead=true end
		end
		e.x=e.x+e.vx*dt
		e.y=e.y+e.vy*dt
	elseif W.prop(e,"bounce")==1 then
		local wasFalling=e.vy>0
		e.vy=e.vy+n(e,"gravity",0)*dt
		W.move(e,dt)
		if e.hitx and W.prop(e,"hits_walls")==1 then
			e.dead=true
			for _,pn in ipairs(C.particles("destroy_wall",e)) do W.fx(pn,e.x,e.y) end
		elseif e.hitx then
			e.vx=-e.vx
		end
		if e.ground and wasFalling then
			e.bounces=(e.bounces or 0)+1
			if e.bounces>n(e,"max_bounces",4) then
				e.dead=true
			else
				e.vy=-n(e,"bounce_speed",140)
				e.ground=false
			end
		end
	else
		e.vy=e.vy+n(e,"gravity",0)*dt
		e.x,e.y=e.x+e.vx*dt,e.y+e.vy*dt
		if W.prop(e,"hits_walls")==1 and W.blocks(floor((e.x+e.w/2)/T),floor((e.y+e.h/2)/T)) then
			e.dead=true
			for _,pn in ipairs(C.particles("destroy_wall",e)) do W.fx(pn,e.x,e.y) end
		end
	end
	local S=W.S()
	if e.t>n(e,"life",4) or e.y>S.h*T or e.x<S.camx-48 or e.x>S.camx+W.G.vw+48 then
		e.dead=true
	end
end

function A.homing(e,dt)
	local P=W.P()
	local speed=n(e,"speed",50)
	local dx,dy=P.x-e.x,P.y-e.y
	local d=max(1,math.sqrt(dx*dx+dy*dy))
	e.vx,e.vy=e.vx+(dx/d*speed-e.vx)*dt*1.5,e.vy+(dy/d*speed-e.vy)*dt*1.5
	e.x,e.y=e.x+e.vx*dt,e.y+e.vy*dt
	if e.t>n(e,"life",6) then
		e.dead=true
		if W.prop(e,"radius") then
			e.dead=false
			W.explode(e)
		end
	end
end

-- Chain Chomp-style leash jaw.
-- The post is the fixed anchor. The jaw winds up, charges, and returns
-- while remaining inside the post's chain radius.
function A.leash(e,dt)
	local P=W.P()

	e.ax=e.ax or e.x
	e.ay=e.ay or e.y
	local chainLength=n(e,"chain_length",76)
	local postWidth=n(e,"post_width",16)

	if not e.post then
		e.post=e.ax+e.w/2-chainLength*0.5
		e.postY=e.ay+e.h
		e.homeX=e.ax
	end

	-- A ground pound must hit the post from above to free the jaw.
	if not e.free and e.post and P.pound and P.vy>0 then
		local postLeft=e.post-postWidth/2
		local postRight=e.post+postWidth/2
		local previousFeet=P.prevFeet or (P.y+P.h)
		local hitFromAbove=previousFeet<=e.postY+7 and P.y+P.h>=e.postY-2
		local hitSide=P.x+P.w>postLeft and P.x<postRight

		if hitFromAbove and hitSide then
			e.free=true
			e.post=nil
			e.state="free"
			e.vx=-toward(e)*n(e,"free_speed",85)
			e.vy=-n(e,"free_jump",155)
			e.clock=0
			W.sfx("pounded",e)
			for _,pn in ipairs(C.particles("pounded",e)) do W.fx(pn,e.x+e.w/2,e.y+e.h) end
			W.emit(e,"pounded")
			return
		end
	end

	-- Once freed, it becomes an ordinary pursuing enemy.
	if e.free then
		e.state="free"
		e.face=toward(e)
		local dx,dy=dist(e)
		local speed=n(e,"free_speed",85)

		if dx<n(e,"notice_range",150) and dy<n(e,"notice_height",80) then
			e.vx=toward(e)*speed
		else
			e.vx=(e.vx>=0 and 1 or -1)*speed*0.55
		end

		e.jumpClock=(e.jumpClock or 0)+dt
		if e.ground and e.jumpClock>=n(e,"free_jump_every",1.1) then
			e.jumpClock=0
			e.vy=-n(e,"free_jump",155)
		end

		fall(e,dt)
		return
	end

	local minX=e.post+postWidth/2
	local maxX=e.post+chainLength
	local center=e.x+e.w/2
	local dx,dy=dist(e)
	e.face=toward(e)

	e.state=e.state or "idle"
	e.clock=(e.clock or 0)+dt

	if e.state=="idle" then
		e.vx=0
		fall(e,dt)

		if dx<n(e,"notice_range",150) and dy<n(e,"notice_height",80) then
			e.state="windup"
			e.clock=0
			e.vx=0
		end

	elseif e.state=="windup" then
		e.vx=0
		fall(e,dt)

		if e.clock>=n(e,"windup_time",0.22) then
			e.state="charge"
			e.clock=0
			e.chargeDir=toward(e)
			e.vx=e.chargeDir*n(e,"charge_speed",185)
			e.vy=-n(e,"charge_lift",25)
			e.ground=false
		end

	elseif e.state=="charge" then
		e.vx=e.chargeDir*n(e,"charge_speed",185)
		fall(e,dt)

		center=e.x+e.w/2
		local reachedLimit=(e.chargeDir<0 and center<=minX) or (e.chargeDir>0 and center>=maxX)

		if reachedLimit or e.hitx or e.clock>=n(e,"charge_time",0.65) then
			e.state="return"
			e.clock=0
			e.vx=0
		end

	elseif e.state=="return" then
		local target=e.homeX
		local delta=target-e.x
		local speed=n(e,"return_speed",140)

		if abs(delta)<=max(2,speed*dt) then
			e.x=target
			e.vx=0
			e.state="cooldown"
			e.clock=0
		else
			e.vx=(delta>0 and 1 or -1)*speed
			fall(e,dt)
		end

	elseif e.state=="cooldown" then
		e.vx=0
		fall(e,dt)

		if e.clock>=n(e,"cooldown",0.8) then
			e.state="idle"
			e.clock=0
		end

	else
		e.state="idle"
		e.clock=0
	end

	-- Never allow the jaw to move beyond the post's chain range.
	center=e.x+e.w/2
	if center<minX then
		e.x=minX-e.w/2
		if e.vx<0 then e.vx=0 end
	elseif center>maxX then
		e.x=maxX-e.w/2
		if e.vx>0 then e.vx=0 end
	end
end

function A.lunge(e,dt)
	e.ax=e.ax or e.x
	local dx,dy=dist(e)
	e.clock=(e.clock or 0)+dt
	if not e.go and e.clock>n(e,"every",2) and dx<n(e,"range",80) and dy<28 then
		e.go,e.clock,e.vx=true,0,toward(e)*n(e,"speed",120)
	end
	if e.go then
		e.x=e.x+e.vx*dt
		if abs(e.x-e.ax)>n(e,"range",80)*0.6 then
			e.vx=(e.ax-e.x)>0 and n(e,"back_speed",40) or -n(e,"back_speed",40)
			e.back=true
		end
		if e.back and abs(e.x-e.ax)<2 then
			e.go,e.back,e.x,e.clock=false,false,e.ax,0
		end
	end
end

function A.climb(e,dt)
	e.vy=e.vy==0 and -n(e,"speed",24) or e.vy
	local ny=e.y+e.vy*dt
	local t=W.tileAt(floor((e.x+e.w/2)/T),floor((e.vy<0 and ny or ny+e.h)/T))
	if not t or t.climb~=1 then
		e.vy=-e.vy
	else
		e.y=ny
	end
end

function A.crawl(e,dt)
	local speed=n(e,"speed",24)
	if not e.dir4 then
		e.dir4,e.cw=2,1
		e.x,e.y=floor(e.x/T)*T+1,floor((e.y+e.h-1)/T)*T+T-e.h
	end
	local D={{0,-1},{1,0},{0,1},{-1,0}}
	local function solid(x,y)
		return W.blocks(floor(x/T),floor(y/T))
	end
	local d=D[e.dir4]
	local down=D[e.dir4%4+1]
	local cx,cy=e.x+e.w/2,e.y+e.h/2
	local half=e.w/2

	if solid(cx+d[1]*(half+1),cy+d[2]*(half+1)) then
		e.dir4=(e.dir4+2)%4+1
	elseif not solid(cx+down[1]*(half+2)-d[1]*half,cy+down[2]*(half+2)-d[2]*half) then
		e.dir4=e.dir4%4+1
		local q=D[e.dir4]
		e.x,e.y=e.x+q[1]*3,e.y+q[2]*3
	else
		e.x,e.y=e.x+d[1]*speed*dt,e.y+d[2]*speed*dt
	end
end

function A.thread(e,dt)
	e.top=e.top or e.base
	local dx=dist(e)
	local goal=dx<n(e,"range",40) and e.top+n(e,"length",64) or e.top
	e.y=e.y+max(-30*dt,min(90*dt,goal-e.y))
	e.line=e.top
end

function A.dive(e,dt)
	local dx,dy=dist(e)
	if not e.go then
		e.y=e.base
		if dx<n(e,"range",64) then
			e.go=true
			e.vx,e.vy=toward(e)*n(e,"speed",60),n(e,"drop_speed",120)
		end
		return
	end
	e.vy=max(-n(e,"rise_speed",40),e.vy-n(e,"rise_accel",110)*dt)
	e.x,e.y=e.x+e.vx*dt,e.y+e.vy*dt
end

function A.cloud(e,dt)
	local P,S=W.P(),W.S()
	local tx=P.x+sin(e.t*n(e,"sway_rate",1.2))*n(e,"sway",40)
	e.x=e.x+max(-n(e,"speed",70),min(n(e,"speed",70),(tx-e.x)*2))*dt
	e.y=e.y+(S.camy+n(e,"height",40)-e.y)*min(1,dt*2)
	e.vx=toward(e)
	e.clock=(e.clock or 0)+dt
	if e.clock>n(e,"every",2.5) then
		e.clock=0
		local s=spawn(tostring(W.prop(e,"shoot") or "spike_egg"),e.x+e.w/2-6,e.y+e.h)
		if s then s.vy=20 end
	end
end

function A.egg(e,dt)
	fall(e,dt)
	if e.ground then
		e.dead=true
		local s=spawn(tostring(W.prop(e,"into") or "burr"),e.x,e.y)
		if s then s.vx=toward(e)*n(s,"speed",22) end
	end
end

function A.skate(e,dt)
	local cx=e.x+e.w/2
	if W.wet(cx,e.y+e.h+2) then
		for _=1,4 do
			if W.wet(cx,e.y+e.h-1) then e.y=e.y-1 end
		end
		e.vy=0
		local x=e.x+e.vx*dt
		local lead=x+(e.vx>0 and e.w or 0)
		if W.blocks(floor(lead/T),floor((e.y+e.h/2)/T)) or not W.wet(lead,e.y+e.h+2) then
			e.vx=-e.vx
		else
			e.x=x
		end
	else
		walk(e,dt)
	end
	e.clock=(e.clock or 0)+dt
	if e.clock>n(e,"every",3) then
		e.clock=0
		shoot(e,tostring(W.prop(e,"shoot") or "snowball"),0,n(e,"shot_speed",110))
	end
end

-- Stationary Whomp behaviour.
-- It waits, notices the player, performs a non-physical jump state,
-- falls forward, stays down, and recovers.
local function flopOverlaps(a,b)
	return a.x<b.x+b.w and b.x<a.x+a.w
		and a.y<b.y+b.h and b.y<a.y+a.h
end

local function flopHasToken(list,wanted)
	for token in tostring(list or ""):gmatch("[^,%s]+") do
		if token==wanted then return true end
	end
	return false
end

local function flopState(e,state,resetDamage)
	if e.state~=state then
		e.state=state
		e.stateClock=0
		if resetDamage then e.damageLatch=false end
	end
end

local function flopResize(e,w,h)
	e.w,e.h=max(1,w),max(1,h)
	e.x=e.flopCenterX-e.w/2
	e.y=e.flopBottom-e.h
end

local function flopDamage(e,state,P,dt)
	local w=n(e,state.."_damage_w",0)
	local h=n(e,state.."_damage_h",0)

	if w<=0 or h<=0 then return end

	e.damageClock=(e.damageClock or 0)-dt

	-- Do not ignore the player simply because they are standing
	-- on the Whomp's one-way platform.
	if e.damageClock>0
		or P.inv>0
		or P.star>0
		or (P.f and P.f.mega==1) then
		return
	end

	local box={
		x=e.x+n(e,state.."_damage_x",0),
		y=e.y+n(e,state.."_damage_y",0),
		w=w,
		h=h
	}

	if flopOverlaps(P,box) then
		W.hurt(n(e,"damage",1),e)
		e.damageClock=max(0,n(e,"damage_cooldown",0.45))
	end
end

function A.flop(e,dt)
	local P=W.P()

	-- Save the original placement once. All resizing remains anchored
	-- to the same horizontal center and bottom position.
	if not e.flopInitialized then
		e.flopInitialized=true
		e.flopCenterX=e.x+e.w/2
		e.flopBottom=e.y+e.h
		e.flopIdleW=n(e,"idle_hitbox_w",e.w)
		e.flopIdleH=n(e,"idle_hitbox_h",e.h)
		e.flopNearW=n(e,"near_hitbox_w",e.flopIdleW)
		e.flopNearH=n(e,"near_hitbox_h",e.flopIdleH)
		e.flopJumpW=n(e,"jump_hitbox_w",e.flopIdleW)
		e.flopJumpH=n(e,"jump_hitbox_h",e.flopIdleH)
		e.flopGroundW=n(e,"ground_hitbox_w",e.flopIdleW*1.6)
		e.flopGroundH=n(e,"ground_hitbox_h",max(8,e.flopIdleH*0.4))
		e.flopRecoverW=n(e,"recover_hitbox_w",e.flopIdleW)
		e.flopRecoverH=n(e,"recover_hitbox_h",e.flopIdleH)
		e.hp=e.hp or n(e,"hp",3)
		e.state="idle"
		e.stateClock=0
		e.damageLatch=false
		flopResize(e,e.flopIdleW,e.flopIdleH)
	end

	-- The Whomp never walks or performs a real jump.
	e.vx,e.vy=0,0

	local dx=(P.x+P.w/2)-(e.x+e.w/2)
	local dy=(P.y+P.h/2)-(e.y+e.h/2)
	e.face=dx>=0 and 1 or -1

	local near=abs(dx)<=n(e,"notice_range",112)
		and abs(dy)<=n(e,"notice_height",80)

	if e.state=="idle" then
		flopResize(e,e.flopIdleW,e.flopIdleH)
		if near then
			flopState(e,"near",true)
		end

	elseif e.state=="near" then
		flopResize(e,e.flopNearW,e.flopNearH)
		e.stateClock=e.stateClock+dt
		if e.stateClock>=max(0.01,n(e,"near_time",0.28)) then
			flopState(e,"jump",false)
		end

	elseif e.state=="jump" then
		-- This is only an animation/state. There is no vertical velocity
		-- and the Whomp does not physically leave the ground.
		flopResize(e,e.flopJumpW,e.flopJumpH)
		e.stateClock=e.stateClock+dt
		if e.stateClock>=max(0.01,n(e,"jump_time",0.16)) then
			flopState(e,"falling",true)
		end

	elseif e.state=="falling" then
		e.stateClock=e.stateClock+dt
		local p=min(1,e.stateClock/max(0.01,n(e,"fall_time",0.18)))
		local smooth=p*p*(3-2*p)
		local w=e.flopJumpW+(e.flopGroundW-e.flopJumpW)*smooth
		local h=e.flopJumpH+(e.flopGroundH-e.flopJumpH)*smooth
		flopResize(e,w,h)

		if p>=1 then
			flopResize(e,e.flopGroundW,e.flopGroundH)
			flopState(e,"ground",false)
			W.shake(n(e,"impact_shake",4),25,n(e,"impact_shake_time",0.25))
			W.sfx("impact",e,nil,W.prop(e,"impact_sound"))
			for _,pn in ipairs(C.particles("impact",e,nil,W.prop(e,"impact_particle"))) do W.fx(pn,e.x+e.w/2,e.y+e.h-3) end
		end

	elseif e.state=="ground" then
		flopResize(e,e.flopGroundW,e.flopGroundH)
		e.stateClock=e.stateClock+dt
		if e.stateClock>=max(0.01,n(e,"ground_time",1.4)) then
			flopState(e,"recover",false)
		end

	elseif e.state=="recover" then
		e.stateClock=e.stateClock+dt
		local p=min(1,e.stateClock/max(0.01,n(e,"recover_time",0.4)))
		local smooth=p*p*(3-2*p)
		local w=e.flopGroundW+(e.flopRecoverW-e.flopGroundW)*smooth
		local h=e.flopGroundH+(e.flopRecoverH-e.flopGroundH)*smooth
		flopResize(e,w,h)

		if p>=1 then
			flopResize(e,e.flopRecoverW,e.flopRecoverH)
			flopState(e,"idle",true)
		end

	else
		flopState(e,"idle",true)
		flopResize(e,e.flopIdleW,e.flopIdleH)
	end

	-- Damage is only enabled for the states listed in the TXT definition.
	if flopHasToken(W.prop(e,"damage_states") or "falling,ground",e.state) then
		flopDamage(e,e.state,P,dt)
	end

	-- Optional powerful contact attacks can be enabled in flop_attacks.
	-- They are intentionally disabled by default; ordinary stomps, twirls,
	-- fireballs and iceballs never reach this handler.
	if e.state=="ground" and flopOverlaps(P,e) then
		if P.star>0 and flopHasToken(W.prop(e,"flop_attacks"),"star") then
			W.flopHit(e,"star")
		elseif P.f.mega==1 and flopHasToken(W.prop(e,"flop_attacks"),"mega") then
			W.flopHit(e,"mega")
		elseif P.shell and P.sliding and flopHasToken(W.prop(e,"flop_attacks"),"shell") then
			W.flopHit(e,"shell")
		end
	end
end

function A.wiggle(e,dt)
	walk(e,dt,true)
	local count=max(1,floor(n(e,"segments",4)))
	addTrail(e,count)
	local P=W.P()
	for i=1,count do
		local q=e.trail[i*14]
		if q and P.x<q[1]+e.w-3 and q[1]+3<P.x+P.w and P.y<q[2]+e.h and q[2]+3<P.y+P.h then
			if P.star>0 or P.f.mega==1 or P.shell and P.sliding then
				W.kill(e,P)
			elseif e.d.stomp=="anger" and P.vy>0 and P.y+P.h-q[2]<9 then
				M_anger(e)
				P.vy=-W.phys().bounce
			elseif not (e.grace and e.grace>0) then
				W.hurt(n(e,"damage",1),e)
			end
		end
	end
end

function A.hopfly(e,dt)
	walk(e,dt)
	if e.ground then
		e.hops=((e.hops or 0)+1)%4
		e.vy=-(e.hops==0 and n(e,"jump",240) or 90)
	end
end

----------------------------------------------------------------
-- New Super Mario Bros. DS behaviour profiles: pass 1
----------------------------------------------------------------

function A.goomba(e,dt)
	walk(e,dt,false)
	local period=max(0.2,n(e,"beat_period",0.5))
	e.beatT=(e.beatT or 0)+dt
	local phase=floor(e.beatT/period)
	if e.ground and phase~=(e.beatPhase or -1) then
		e.beatPhase=phase
		e.vy=-n(e,"beat_hop",42)
	end
end

function A.koopa(e,dt)
	local red=n(e,"edge_turn",0)==1 or tostring(W.prop(e,"shell_color") or "")=="red"
	if e.shelled then
		if e.kicked then
			e.vy=math.min((e.vy or 0)+900*dt,300)
			local old=e.vx
			W.move(e,dt)
			if e.hitx then
				e.vx=-old
				e.face=e.vx>=0 and 1 or -1
			end
			if e.ground then e.vy=0 end
		else
			e.vx=0
		end
		return
	end
	walk(e,dt,red)
end

----------------------------------------------------------------
-- Koopaling-style boss
-- Patrols, jumps toward the player, and fires aimed projectiles.
----------------------------------------------------------------

function A.koopaling(e,dt)
	local P=W.P()
	local dir=toward(e)
	e.face=dir

	e.koopInitialHP=e.koopInitialHP or n(e,"hp",5)
	local currentHP=e.hp or e.koopInitialHP
	local lostHP=max(0,e.koopInitialHP-currentHP)

	-- The boss becomes more aggressive as its health decreases.
	local phaseSpeed=1+lostHP*n(e,"phase_speed_gain",0.12)
	local speed=n(e,"speed",38)*phaseSpeed

	e.koopJumpClock=(e.koopJumpClock or 0)+dt
	e.koopShotClock=(e.koopShotClock or 0)+dt

	e.vx=dir*speed
	walk(e,dt,true)

	-- Jump periodically, aiming toward the player's current position.
	if e.ground and e.koopJumpClock>=n(e,"jump_every",1.8) then
		e.koopJumpClock=0
		e.vy=-n(e,"jump",210)*min(1,phaseSpeed)
		e.vx=dir*speed*n(e,"jump_speed_scale",1.25)
		e.ground=false
	end

	-- Fire an aimed projectile.
	if e.koopShotClock>=n(e,"shoot_every",2.2) then
		e.koopShotClock=0
		local dx=(P.x+P.w/2)-(e.x+e.w/2)
		local dy=(P.y+P.h/2)-(e.y+e.h/2)
		local distance=max(1,math.sqrt(dx*dx+dy*dy))
		local shotSpeed=n(e,"shot_speed",125)

		shoot(
			e,
			tostring(W.prop(e,"shoot") or "boss_bolt"),
			dx/distance*shotSpeed,
			dy/distance*shotSpeed
		)
	end
end

----------------------------------------------------------------
-- Boom Boom
-- Alternates between an armored patrol, a jump attack,
-- and a vulnerable landing/stunned state.
----------------------------------------------------------------

function A.boom_boom(e,dt)
	local P=W.P()
	e.boomState=e.boomState or "guard"
	e.boomClock=(e.boomClock or 0)+dt

	local dir=toward(e)
	e.face=dir

	if e.boomState=="guard" then
		-- Armored: ordinary attacks cannot reduce its HP.
		e.inv=999
		e.vx=dir*n(e,"speed",32)
		walk(e,dt,true)

		if e.ground and e.boomClock>=n(e,"guard_time",1.5) then
			e.boomState="windup"
			e.boomClock=0
			e.vx=0
		end

	elseif e.boomState=="windup" then
		e.inv=999
		e.vx=0
		fall(e,dt)

		if e.boomClock>=n(e,"windup_time",0.35) then
			e.boomState="leap"
			e.boomClock=0
			e.vy=-n(e,"jump",260)
			e.vx=dir*n(e,"charge_speed",105)
			e.ground=false
		end

	elseif e.boomState=="leap" then
		e.inv=999
		local oldVx=e.vx
		fall(e,dt)

		if e.hitx then
			e.vx=-oldVx
			e.face=e.vx>=0 and 1 or -1
		end

		if e.ground then
			e.boomState="stunned"
			e.boomClock=0
			e.vx=0
			e.inv=0
			W.shake(n(e,"impact_shake",4),25,n(e,"impact_shake_time",0.3))
			for _,pn in ipairs(C.particles("impact",e,nil,W.prop(e,"impact_particle"))) do W.fx(pn,e.x+e.w/2,e.y+e.h-3) end
			W.sfx("impact",e,nil,W.prop(e,"impact_sound"))
		end

	elseif e.boomState=="stunned" then
		-- Vulnerable: stomp attacks can damage it.
		-- Do not erase the short invulnerability timer set by kill().
		if not e.inv or e.inv<=0 then e.inv=0 end
		e.vx=0
		fall(e,dt)

		if e.boomClock>=n(e,"stunned_time",1.15) then
			e.boomState="guard"
			e.boomClock=0
			e.inv=999
			e.vx=toward(e)*n(e,"speed",32)
		end

	else
		e.boomState="guard"
		e.boomClock=0
		e.inv=999
	end
end

----------------------------------------------------------------
-- Reserve item drop
-- The stored item falls into the level before becoming collectible.
----------------------------------------------------------------

function A.reserve_drop(e,dt)
	e.vx=0
	e.vy=min(
		(e.vy or 0)+n(e,"reserve_drop_gravity",900)*dt,
		n(e,"reserve_drop_max_fall",180)
	)
	W.move(e,dt)

	if e.ground then
		e.vy=0
		e.vx=0
		-- Restore the item's original AI after it lands.
		e.p.ai=e.reserveOriginalAI
		e.reserveOriginalAI=nil
		e.reserveDropped=true
	end
end

function A.paragoomba(e,dt)
	walk(e,dt)
	if e.ground then
		e.vy=-n(e,"jump",220)
		e.vx=(e.vx>=0 and 1 or -1)*n(e,"speed",28)
	end
end

local function ghostHit(e,P)
	if not (P.star>0 or P.f.mega==1 or P.shell and P.sliding) then return false end
	if P.x+P.w>e.x and P.x<e.x+e.w and P.y+P.h>e.y and P.y<e.y+e.h then
		W.kill(e,P)
		return true
	end
	return false
end

function A.boo(e,dt)
	local P=W.P()
	if ghostHit(e,P) then return end
	local side=(e.x+e.w/2)-(P.x+P.w/2)
	local facing=(side==0) or (side>0 and P.face>0) or (side<0 and P.face<0)
	e.hiding=facing
	if facing then
		e.vx=0
		return
	end
	local speed=n(e,"speed",28)
	local dx=P.x+P.w/2-(e.x+e.w/2)
	local dy=P.y+P.h/2-(e.y+e.h/2)
	local d=max(1,math.sqrt(dx*dx+dy*dy))
	e.x=e.x+dx/d*speed*dt
	e.y=e.y+dy/d*speed*dt
	e.vx=dx>=0 and 1 or -1
end

function A.balloonboo(e,dt)
	local P=W.P()
	if ghostHit(e,P) then return end

	local side=(e.x+e.w/2)-(P.x+P.w/2)
	local facing=(side==0) or (side>0 and P.face>0) or (side<0 and P.face<0)

	e.baseSize=e.baseSize or e.size or 1
	local target=facing and n(e,"inflate_size",2) or e.baseSize
	local old=e.size or 1
	local nextSize=old+(target-old)*min(1,dt*n(e,"inflate_rate",2.5))
	local change=nextSize-old

	if abs(change)>0.0001 then
		local cx,feet=e.x+e.w/2,e.y+e.h
		e.size=nextSize
		e.w=(e.d.w or 14)*nextSize
		e.h=(e.d.h or 14)*nextSize
		e.x,e.y=cx-e.w/2,feet-e.h

		-- Emit particles only while the Boo is actively changing size.
		local interval=max(0.04,n(e,"breath_interval",0.12))
		e.breathClock=(e.breathClock or 0)+dt

		if e.breathClock>=interval then
			e.breathClock=e.breathClock-interval
			local towardPlayer=(P.x+P.w/2>e.x+e.w/2) and 1 or -1
			local px=e.x+e.w/2+towardPlayer*e.w*0.38
			local py=e.y+e.h*0.4

			if change>0 then
				-- Inhale: particles are pulled toward the Boo.
				for _,pn in ipairs(C.particles("inhale",e)) do W.fx(pn,px,py,-towardPlayer*n(e,"inhale_speed",32),0) end
			else
				-- Exhale: particles are blown away from the Boo.
				for _,pn in ipairs(C.particles("exhale",e)) do W.fx(pn,px,py,towardPlayer*n(e,"exhale_speed",42),-8) end
			end
		end
	else
		e.breathClock=0
	end

	e.hiding=facing
	if facing then
		e.vx=0
		return
	end

	local speed=n(e,"speed",34)
	local dx=P.x+P.w/2-(e.x+e.w/2)
	local dy=P.y+P.h/2-(e.y+e.h/2)
	local d=max(1,math.sqrt(dx*dx+dy*dy))
	e.x=e.x+dx/d*speed*dt
	e.y=e.y+dy/d*speed*dt
	e.vx=dx>=0 and 1 or -1
end

function A.coin_drop(e,dt)
	e.dropAge=(e.dropAge or 0)+dt
	e.vx=e.vx*(1-min(1,dt*5))
	fall(e,dt)
	if e.ground then
		e.vy=0
		if abs(e.vx)<3 then e.vx=0 end
	end
	if e.dropAge>n(e,"life",12) then e.dead=true end
end

function A.moneybag(e,dt)
	local dx,dy=dist(e)
	local hp=e.hp or 0

	-- Each non-final hit releases one coin. The final hit awards one coin
	-- and the configured 1-Up through game.lua's existing kill() handler.
	if e.seenHP==nil then
		e.seenHP=hp
	elseif hp<e.seenHP then
		e.revealed=true
		e.tile=nil
		local drops=max(0,floor(e.seenHP-hp))*max(0,floor(n(e,"hit_coins",1)))
		for i=1,drops do
			local s=spawn(tostring(W.prop(e,"drop") or C.v("coin_npc","coin")),e.x+(e.w-16)/2,e.y+(e.h-16)/2)
			if s then
				s.p.ai="coin_drop"
				s.vx=(i%2==0 and 1 or -1)*n(e,"coin_speed",48)
				s.vy=-n(e,"coin_pop",130)
			end
		end
		e.seenHP=hp
	else
		e.seenHP=hp
	end

	-- Use the coin NPC's own render data without inserting a collectible.
	-- The Moneybag keeps its enemy collision and health while disguised.
	if not e.revealed then
		if not e.disguise then
			local coin=W.make(tostring(W.prop(e,"drop") or C.v("coin_npc","coin")),e.x,e.y)
			e.disguise=coin and coin.d or nil
		end
		if e.disguise then e.tile=e.disguise end
		if dx>n(e,"reveal_range",40) or dy>64 then
			e.vx,e.vy=0,0
			return
		end
		e.revealed=true
		e.tile=nil
		e.fleeDir=-toward(e)
		e.hopClock=0
		e.vy=-n(e,"jump",260)*0.65
	end

	e.tile=nil
	e.fleeDir=e.fleeDir or -toward(e)
	if e.hitx then e.fleeDir=-e.fleeDir end
	e.vx=e.fleeDir*n(e,"speed",75)
	fall(e,dt)

	if e.ground then
		e.hopClock=(e.hopClock or 0)+dt
		if e.hopClock>=n(e,"hop_every",0.55) then
			e.hopClock=0
			e.vy=-n(e,"jump",260)
		end
	end
	e.face=e.fleeDir
end

function A.splunkin(e,dt)
	local initial=e.initialHP or e.hp or 2
	e.initialHP=initial
	local speed=n(e,"speed",22)
	if e.hp and e.hp<initial then speed=speed*n(e,"angry_multiplier",1.8) end
	local dx,dy=dist(e)
	if dx<n(e,"range",80) and dy<40 then
		e.vx=toward(e)*max(speed,n(e,"charge",speed*1.5))
	else
		e.vx=(e.vx>=0 and 1 or -1)*speed
	end
	walk(e,dt)
end

----------------------------------------------------------------
-- New Super Mario Bros. DS behaviour profiles: pass 2
----------------------------------------------------------------

-- Broozers charge at the player with poor braking.
-- Their existing breaks property asks the collision code to bump obstacles.
function A.broozer(e,dt)
	local P=W.P()
	local dx,dy=dist(e)
	local speed=n(e,"charge_speed",125)
	local range=n(e,"range",150)

	if not e.charging then
		e.vx=(e.vx or 0)*max(0,1-dt*2)
		if dx<range and dy<48 then
			e.windup=(e.windup or 0)+dt
			if e.windup>=n(e,"windup_time",0.25) then
				e.charging=true
				e.windup=0
				e.charge_dir=toward(e)
				e.vx=e.charge_dir*speed
			end
		else
			e.windup=0
			e.vx=0
		end
	else
		e.vx=e.charge_dir*speed
		local oldx=e.x
		walk(e,dt,false)
		if e.hitx then
			W.bump(floor((oldx+(e.charge_dir>0 and e.w+1 or -1))/T),floor((e.y+e.h/2)/T),false,true)
		end
		e.charge_time=(e.charge_time or 0)+dt
		if e.charge_time>n(e,"charge_duration",1.4) then
			e.charging=false
			e.charge_time=0
			e.vx=e.charge_dir*speed*0.55
		end
	end
	e.face=e.charge_dir or toward(e)
end

-- Swoops wait at their original ceiling height, dive at a nearby player,
-- then fly back to their perch instead of remaining on the floor.
local function flitterState(e,state,soundProperty)
	if e.state==state then return end

	e.state=state
	e.stateClock=0

	local key=soundProperty or ("sound_"..state)
	local sound=W.prop(e,key)
	if sound==nil or sound=="" then sound=W.prop(e,"sound_"..state) end
	if sound==nil or sound=="" then
		sound=C.ev("sound_"..state,C.ev(key,"none"))
	end
	if sound and sound~="" and sound~="none" then
		W.play(tostring(sound))
	end

	W.emit(e,state)
end

function A.swoop(e,dt)
	-- The perch is the original placed position.
	e.perchX=e.perchX or e.x
	e.perchY=e.perchY or e.base or e.y

	local dx,dy=dist(e)
	local speed=n(e,"speed",90)

	e.stateClock=(e.stateClock or 0)+dt
	e.face=e.face or -1

	if not e.state or e.state=="perch" then
		e.x,e.y=e.perchX,e.perchY
		e.vx,e.vy=0,0

		if dx<n(e,"range",64) and dy<n(e,"notice_height",120) then
			e.dive_time=0
			e.face=toward(e)
			e.vx=e.face*speed
			e.vy=n(e,"dive_speed",95)
			flitterState(e,"dive","sound_fly")
		end

	elseif e.state=="dive" then
		e.dive_time=(e.dive_time or 0)+dt

		-- Deliberately bypasses move(): the flitter flies through walls.
		e.x=e.x+e.vx*dt
		e.y=e.y+e.vy*dt
		e.vy=e.vy+n(e,"gravity",150)*dt

		local P=W.P()
		local passedPlayer=P.y+P.h+12<e.y

		if passedPlayer or e.dive_time>=n(e,"dive_duration",1.2) then
			e.vx,e.vy=0,0
			flitterState(e,"return","sound_return")
		end

	elseif e.state=="return" then
		-- Return directly to the original perch, also passing through walls.
		local vx=e.perchX-e.x
		local vy=e.perchY-e.y
		local distance=max(1,math.sqrt(vx*vx+vy*vy))
		local step=n(e,"return_speed",speed)*dt

		e.face=vx>=0 and 1 or -1

		if distance<=step then
			e.x,e.y=e.perchX,e.perchY
			e.vx,e.vy=0,0
			e.dive_time=nil
			flitterState(e,"perch","sound_hang")
		else
			e.x=e.x+vx/distance*step
			e.y=e.y+vy/distance*step
		end
	end
end

-- Fire Snakes hop along the ground and keep turning toward the player.
-- Their fire-themed damage and stomp resistance remain controlled by the NPC data.
function A.fire_snake(e,dt)
	local P=W.P()
	local dx,dy=dist(e)
	local speed=n(e,"speed",38)
	e.vx=toward(e)*speed

	if e.ground then
		e.hop_clock=(e.hop_clock or 0)+dt
		if e.hop_clock>=n(e,"hop_every",0.65) then
			e.hop_clock=0
			e.vy=-n(e,"jump",155)
		end
	end

	walk(e,dt,false)
	if e.hitx and e.ground then e.vy=-n(e,"jump",155) end
	if dy>64 and dx<48 then e.vx=(e.vx>=0 and 1 or -1)*speed*0.65 end

	local count=max(1,floor(n(e,"segments",5)))
	addTrail(e,count)

	for i=1,count do
		local q=e.trail[i*14]
		if q and P.x<q[1]+e.w-3 and q[1]+3<P.x+P.w and P.y<q[2]+e.h and q[2]+3<P.y+P.h then
			if P.star>0 or P.f.mega==1 or P.shell and P.sliding then
				W.kill(e,P)
			elseif not (e.grace and e.grace>0) then
				W.hurt(n(e,"damage",1),e)
			end
		end
	end
end

function A.pokey(e,dt)
	local speed=n(e,"speed",16)
	if e.vx==0 then e.vx=speed end
	-- walk() already reverses speed on wall contact and at edges.
	-- A second reversal here cancelled wall turns.
	walk(e,dt,true)
end

----------------------------------------------------------------
-- Lifts, hazards and gadgets
----------------------------------------------------------------

-- Pendulum: hang=1 spike balls and ai=swing lifts. The placed spot is the hook.
function A.swing(e,dt)
	if not e.hx then e.hx,e.hy,e.clock=e.x,e.y,0 end
	e.clock=e.clock+dt
	local len=n(e,"length",48)
	local rate=n(e,"speed",1.8)
	if rate>6 then rate=1.8 end
	local a=math.rad(n(e,"angle",60))*sin(e.clock*rate)
	e.x=e.hx+n(e,"hang_x",0)*T+sin(a)*len
	e.y=e.hy+n(e,"hang_y",0)*T+cos(a)*len
	e.base=e.y
end

-- A spring has three visual phases. Collision and launch handling are in game.lua.
function A.spring(e,dt)
	e.springState=e.springState or "idle"
	e.springClock=(e.springClock or 0)+dt

	local idleScale=1
	local pressedScale=n(e,"pressed_scale",0.62)
	local extendedScale=n(e,"extended_scale",1.2)
	local retractTime=max(0.01,n(e,"retract_time",0.18))
	local jumpTime=max(0.01,n(e,"jump_time",0.14))

	if e.springState=="idle" then
		e.springScale=idleScale

	elseif e.springState=="jump" then
		local p=min(1,e.springClock/jumpTime)
		e.springScale=pressedScale+(extendedScale-pressedScale)*sin(p*math.pi/2)

		if p>=1 then
			e.springState="retract"
			e.springClock=0
		end

	elseif e.springState=="retract" then
		local p=min(1,e.springClock/retractTime)
		e.springScale=extendedScale+(idleScale-extendedScale)*p

		if p>=1 then
			e.springState="idle"
			e.springClock=0
			e.springScale=idleScale
			e.springCooldown=0
		end

	else
		e.springState="idle"
		e.springClock=0
		e.springScale=idleScale
	end

	e.springScale=e.springScale or idleScale
end

function A.rotate(e,dt)
	e.cx,e.cy,e.clock=e.cx or e.x,e.cy or e.y,(e.clock or 0)+dt
	local a,r=e.clock*n(e,"speed",1.2),n(e,"radius",40)
	e.x,e.y=e.cx+cos(a)*r,e.cy+sin(a)*r
end

function A.drift(e,dt)
	e.clock=(e.clock or 0)+dt
	e.press=max(0,min(4,(e.press or 0)+(e.ridden and dt*20 or -dt*20)))
	e.y=e.base+sin(e.clock*1.5)*n(e,"wave",6)+e.press
end

function A.sink(e,dt)
	if e.ridden then
		e.y=min(e.base+n(e,"length",48),e.y+n(e,"sink_speed",28)*dt)
	else
		e.y=max(e.base,e.y-n(e,"rise_speed",20)*dt)
	end
end

function A.falling(e,dt)
	local S=W.S()
	e.homeY,e.fullW=e.homeY or e.y,e.fullW or e.w

	if e.gone then
		e.gone=e.gone-dt
		if e.gone<=0 then
			e.gone,e.invisible,e.wait,e.dropping,e.vy,e.w,e.y=nil,nil,nil,nil,0,e.fullW,e.homeY
		end
		return
	end

	if e.ridden or e.wait then e.wait=(e.wait or 0)+dt end
	if e.wait and e.wait>=n(e,"delay",0.5) then e.dropping=true end

	if e.dropping then
		e.vy=min(e.vy+n(e,"fall_gravity",500)*dt,n(e,"max_fall",200))
		e.y=e.y+e.vy*dt
		if e.y>e.homeY+200 or e.y>S.h*T-e.h then
			local r=n(e,"respawn",0)
			if r>0 then
				e.gone,e.invisible,e.w,e.y=r,true,0,e.homeY
			else
				e.dead=true
			end
		end
	end
end

-- Rolling spike ball: keeps going, speeds up downhill, bounces off walls.
function A.roll(e,dt)
	local speed=n(e,"speed",40)
	e.dirR=e.dirR or (e.vx>0 and 1 or -1)
	local slope=type(e.ground)=="table" and tonumber(e.ground.slope) or 0
	if slope~=0 then
		e.dirR=-slope
		e.boost=min(n(e,"max_boost",120),(e.boost or 0)+n(e,"boost_accel",200)*dt)
	else
		e.boost=max(0,(e.boost or 0)-n(e,"boost_decay",60)*dt)
	end
	e.vx=e.dirR*(speed+(e.boost or 0))
	fall(e,dt)
	if e.hitx then
		e.dirR=-e.dirR
		e.boost=0
		W.sfx("impact",e)
	end
end

function A.burner(e,dt)
	e.clock=(e.clock or 0)+dt
	local on,off=n(e,"on_time",1.5),n(e,"off_time",2)
	e.lit=e.clock%(on+off)>=off
	if not e.lit then return end

	e.puff=(e.puff or 0)+dt
	if e.puff>=n(e,"puff_every",0.06) then
		e.puff=0
		for _,pn in ipairs(C.particles("burn",e)) do W.fx(pn,e.x+e.w/2-3,e.y-4,0,-90) end
	end

	local P=W.P()
	local h=n(e,"height",32)
	if P.x<e.x+e.w-2 and e.x+2<P.x+P.w and P.y<e.y and e.y-h<P.y+P.h then
		W.hurt(n(e,"damage",1),e)
	end
end

function A.launcher(e,dt)
	local P=W.P()
	e.cool=max(0,(e.cool or 0)-dt)

	if e.cool==0 and P.x<e.x+e.w and e.x<P.x+P.w and P.y<e.y+e.h+2 and e.y<P.y+P.h then
		e.hold=(e.hold or 0)+dt
		P.vx,P.vy=0,0
		P.x,P.y=e.x+(e.w-P.w)/2,e.y-P.h+4

		if e.hold>=n(e,"delay",0.7) then
			local a,v=math.rad(n(e,"angle",-60)),n(e,"power",420)
			P.vx,P.vy,P.ground=cos(a)*v,sin(a)*v,false
			P.lock,P.lockvx,P.jumpHold,P.pound=n(e,"control_lock",0.6),P.vx,0,nil
			e.hold,e.cool=0,n(e,"cooldown",1)
			W.sfx("launch",e,"fire")
			W.shake(n(e,"shake",3),30,n(e,"shake_time",0.2))
		end
	else
		e.hold=0
	end
end

-- SMBX-style kicked shells: remain mobile after a wall impact and let
-- red shells turn at ledges while green shells can fall away.
function A.shell(e,dt)
	local gravity=n(e,"gravity",C.v("npc_gravity",900))
	if not e.kicked then
		e.vx=0
		e.vy=min((e.vy or 0)+gravity*dt,n(e,"max_fall",260))
		W.move(e,dt)
		return
	end
	local speed=n(e,"kick_speed",n(e,"shell_speed",170))
	if abs(e.vx)<speed*0.6 then e.vx=(e.vx<0 and -1 or 1)*speed end
	e.vy=min((e.vy or 0)+gravity*dt,n(e,"max_fall",260))
	local before=e.vx
	W.move(e,dt)
	if e.hitx then
		e.vx=-before*n(e,"shell_wall_bounce",0.85)
		W.emit(e,"bounce")
	end
	if e.ground then
		local red=tostring(e.d.id or ""):lower():find("red",1,true)~=nil or n(e,"edge_turn",0)==1
		local dir=e.vx>=0 and 1 or -1
		local tx=floor((e.x+(dir>0 and e.w or -1))/T)
		local ty=floor((e.y+e.h+2)/T)
		if red and not W.blocks(tx,ty,0,e.y+e.h) then e.vx=-before end
	end
end

-- Vegetables are reusable thrown props: they settle instead of disappearing
-- on first ground contact and can be picked up again before their TXT lifetime.
function A.vegetable(e,dt)
	e.vy=e.vy or 0
	if e.landed then
		e.landTime=(e.landTime or 0)+dt
		e.vx=e.vx*(1-min(1,n(e,"vegetable_friction",7)*dt))
		if abs(e.vx)<5 then e.vx=0 end
		if e.landTime>n(e,"vegetable_life",12) then e.dead=true end
		return
	end
	if not e.ground then
		e.vy=min(e.vy+n(e,"gravity",900)*dt,n(e,"max_fall",260))
		W.move(e,dt)
	else
		e.vx=e.vx*(1-min(1,n(e,"vegetable_friction",8)*dt))
		if abs(e.vx)<4 then e.vx=0 end
	end
end

return A