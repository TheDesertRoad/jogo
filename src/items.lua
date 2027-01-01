-- Carrying, throwing, shells, ice blocks, plucked vegetables and the generic
-- SMBX NPC rules (turn on contact, face the player, respawn off screen).
local Sm=require("src.smbx")
local C=require("src.cfg")
local V=require("src.level")
local I={}
local W
local T=16
local floor,min,max,abs,sin=math.floor,math.min,math.max,math.abs,math.sin
function I.bind(api) W=api end

local function g(e,dt) e.vy=min((e.vy or 0)+Sm.acc("npc_gravity")*dt,Sm.spd("npc_max_fall")) end
local function setting(e,k,d)
	local v=W.prop(e,k)
	if v==nil or v=="" then return d end
	return v
end
local function shellSpeed(e) return tonumber(setting(e,"kick_speed")) or Sm.spd("shell_speed") end
local function particles(e,event)
	for _,pn in ipairs(C.particles(event,e)) do W.fx(pn,e.x,e.y) end
end
local function clearIce(e)
	e.frozen,e.iceSlide,e.shakeX,e.solidBody=nil,nil,nil,nil
end
local function release(e) e.thrown,e.kicked,e.iceSlide=false,false,nil end
local function shatter(e)
	clearIce(e)
	particles(e,"break")
	e.hp,e.inv=nil,0
	W.kill(e,W.P(),"projectile")
end
function I.freeze(e,t)
	local set=Sm.n("ice_block_time")
	e.frozen=set==0 and math.huge or set>0 and set or t
	e.solidBody,e.thrown,e.kicked=true,false,false
end
function I.thaw(e)
	clearIce(e)
	e.vx=e.vx0 or e.vx
end

-- Enemies hit by a moving or held object.
local function strike(e)
	for _,o in ipairs(W.S().ents) do
		if o~=e and o~=W.P().hold and not e.dead and not o.dead and not o.hidden and o.awake and not o.off
			and o.d.kind=="enemy" and W.overlap(e,o) then
			local both=o.shelled and o.kicked
			if o.frozen then clearIce(o) end
			o.inv=0
			W.kill(o,e)
			if e==W.P().hold then
				W.P().hold=nil
				e.dead=true
				particles(e,"destroy")
				return
			end
			local how=e.shelled and "continue" or e.frozen and "continue" or tostring(setting(e,"on_hit_self","die"))
			if both and e.shelled then W.kill(e,o) end
			if how=="die" then
				e.dead=true
				particles(e,"destroy")
			elseif how=="bounce" then
				e.vx,e.vy=-e.vx*0.35,-Sm.spd("throw_y")*0.6
				return
			end
		end
	end
end

local function throw(e)
	local P=W.P()
	local up,down=W.held("up"),W.held("down")
	local side=W.held("left") or W.held("right")
	P.hold=nil
	-- never release inside a wall
	if W.blocks(floor((e.x+(P.face>0 and e.w-1 or 0))/T),floor((e.y+e.h/2)/T)) then e.x=P.x+(P.w-e.w)/2 end
	e.grace,e.awake,e.ground,e.onEnt,e.sideEnt,e.headEnt=Sm.time("can_hurt_wait"),true,false,nil,nil,nil
	local ice=e.frozen~=nil
	local shell=e.shelled or ice
	if down and not up then
		e.x=P.face>0 and P.x+P.w+0.1 or P.x-e.w-0.1
		if W.blocks(floor((e.x+e.w/2)/T),floor((e.y+e.h/2)/T)) then e.x=P.x+(P.w-e.w)/2 end
		e.vx,e.vy=0,0
		e.thrown,e.kicked=false,false
		if ice then e.solidBody=true end
		return
	end
	if up then
		if shell then e.vx,e.vy=side and P.face*shellSpeed(e) or 0,-Sm.spd(side and "shell_up_forward" or "shell_throw_up")
		elseif side then e.vx,e.vy=P.face*Sm.spd("throw_up_forward_x"),-Sm.spd("throw_up_forward_y")
		else e.vx,e.vy=0,-Sm.spd("throw_up") end
	elseif shell then
		e.vx,e.vy=P.face*shellSpeed(e),0
	else
		e.vx,e.vy=P.face*(tonumber(setting(e,"throw_speed")) or Sm.spd("throw_x")),
			-(tonumber(setting(e,"throw_lift")) or Sm.spd("throw_y"))
	end
	if ice then e.iceSlide=true
	elseif e.shelled then e.kicked,e.thrown,e.combo=true,false,0
	else e.thrown=true end
	C.sfx(shell and "kick" or "throw",e)
end

local function held(e,dt)
	local P=W.P()
	if e.frozen and e.frozen~=math.huge then
		e.frozen=e.frozen-dt
		if e.frozen<=0 then I.thaw(e); P.hold=nil; return end
	end
	e.solidBody=nil
	if P.duck or setting(e,"hold","front")=="head" then
		e.x,e.y=P.x+(P.w-e.w)/2,P.y-e.h+2
	else
		e.x=P.face>0 and P.x+P.w*0.55 or P.x+P.w*0.45-e.w
		e.y=P.y+P.h-e.h-max(1,floor(P.h*0.18))
	end
	e.vx=P.face*max(1,abs(e.vx or 1))
	if not W.held("run") then throw(e) else strike(e) end
end

local function grab(e)
	local P=W.P()
	if W.rules().grab~=1 or P.hold or P.mount or not W.held("run") then return false end
	release(e)
	W.pickup(e)
	return true
end

local function stomping(e)
	local P=W.P()
	return not P.wet and P.vy>0 and P.y+P.h-e.y<9
end

local function shell(e,dt)
	local P=W.P()
	if e.grace then e.grace=e.grace-dt end
	g(e,dt)
	local old=e.vx
	if not e.kicked and e.ground then e.vx=0 end
	W.move(e,dt)
	if e.hitx then
		e.vx=-old
		if e.kicked then
			W.bump(floor((old>0 and e.x+e.w+2 or e.x-2)/T),floor((e.y+e.h/2)/T))
			if e.sideEnt then W.powHit(e.sideEnt) end
			C.sfx("collide",e,"none")
		end
	end
	if e.thrown and e.ground then e.thrown=false end
	if e.kicked or e.thrown or (e.vy or 0)<0 then strike(e) end
	if e.dead then return end
	local wake=Sm.n("shell_wake")
	if wake>0 and not e.kicked then
		e.wake=(e.wake or 0)+dt
		if e.wake>=wake then
			e.shelled,e.wake=nil,nil
			e.vx=(P.x>e.x and 1 or -1)*Sm.spd("npc_walk_speed")
			return
		end
	else e.wake=nil end
	if not W.overlap(P,e) then return end
	W.emit(e,"touched")
	local stomp=stomping(e)
	if P.star>0 or P.pound then
		W.kill(e,P)
	elseif stomp and P.wild then
		W.kill(e,P,"spin")
		W.bounce()
	elseif stomp then
		P.y=e.y-P.h
		if e.kicked then
			e.kicked,e.vx=false,0
			C.sfx("stomp",e)
		else
			e.kicked,e.combo=true,0
			e.vx=(P.x+P.w/2<e.x+e.w/2 and 1 or -1)*shellSpeed(e)
			C.sfx("kick",e)
		end
		e.grace=Sm.time("can_hurt_wait")
		W.bounce()
	elseif not e.kicked then
		if e.grace and e.grace>0 then return end
		if not grab(e) then
			e.kicked,e.combo,e.grace=true,0,Sm.time("can_hurt_wait")
			e.vx=(P.x+P.w/2<e.x+e.w/2 and 1 or -1)*shellSpeed(e)
			C.sfx("kick",e)
		end
	elseif not (e.grace and e.grace>0) then
		W.hurt(W.prop(e,"damage"),e)
	end
end

local function float(e,dt)
	for _,w in ipairs(W.S().water or {}) do
		if not w.off and tostring(W.prop(w,"liquid") or "water")=="water" and W.overlap(e,w) then
			e.y=e.y+(w.y-e.h/2-e.y)*min(1,dt*(tonumber(W.prop(e,"freeze_float_speed")) or 2.5))
			e.vy=0
			return true
		end
	end
end

local function ice(e,dt)
	local P=W.P()
	if e.grace then e.grace=e.grace-dt end
	if e.frozen~=math.huge then
		e.frozen=e.frozen-dt
		if e.frozen<=(tonumber(W.prop(e,"freeze_shake_time")) or 0.45) then
			e.shakeX=e.shakeX or e.x
			e.x=e.shakeX+sin(e.frozen*42)*(tonumber(W.prop(e,"freeze_shake")) or 1.5)
		end
		if e.frozen<=0 then I.thaw(e); return end
	end
	if e.iceSlide then
		e.solidBody=nil
		g(e,dt)
		W.move(e,dt)
		if e.hitx then
			W.bump(floor((e.vx>0 and e.x+e.w+2 or e.x-2)/T),floor((e.y+e.h/2)/T))
			return shatter(e)
		end
		strike(e)
		if W.overlap(P,e) and (P.pound or P.wild or stomping(e)) then
			if P.pound or P.wild then shatter(e) end
			W.bounce()
		end
		return
	end
	e.solidBody=true
	if not float(e,dt) then g(e,dt) end
	local vx=e.vx
	e.vx=0
	W.move(e,dt)
	e.vx=vx
	local near=P.x<e.x+e.w+2 and P.x+P.w>e.x-2 and P.y<e.y+e.h+2 and P.y+P.h>e.y-2
	if not near then return end
	local top=P.y+P.h<=e.y+4
	if (P.pound or (P.wild and top)) then
		shatter(e)
		W.bounce()
	elseif (not top or W.held("down")) and (not e.grace or e.grace<=0) then
		grab(e)
	end
end

local function thrown(e,dt)
	local P=W.P()
	if e.grace then e.grace=e.grace-dt end
	g(e,dt)
	local old=e.vx
	W.move(e,dt)
	if e.hitx then e.vx=-old*0.5 end
	if e.headEnt or e.sideEnt or e.onEnt then W.powHit(e.headEnt or e.sideEnt or e.onEnt) end
	strike(e)
	if e.dead then return end
	if e.ground then
		if tostring(setting(e,"on_land","rest"))=="break" then
			e.dead=true
			particles(e,"destroy")
			C.sfx("impact",e)
		else
			e.thrown,e.vx=false,0
			if e.d.kind=="enemy" then e.vx=(old>0 and 1 or -1)*(tonumber(W.prop(e,"speed")) or 0) end
			C.sfx("land",e,"none")
		end
	elseif W.overlap(P,e) and (not e.grace or e.grace<=0) and not grab(e) and e.d.kind=="enemy" then
		W.hurt(W.prop(e,"damage"),e)
	end
end

-- Carryable props at rest (barrels, vegetables): they fall and can be picked up.
local function prop(e,dt)
	local P=W.P()
	g(e,dt)
	e.vx=0
	W.move(e,dt)
	if e.grace then e.grace=e.grace-dt end
	if W.overlap(P,e) and (not e.grace or e.grace<=0) then
		W.emit(e,"touched")
		grab(e)
	end
end

-- A vegetable or herb in the ground: stand on it, then hold Down and press Run.
local function buried(e,dt)
	local P=W.P()
	g(e,dt)
	e.vx=0
	W.move(e,dt)
	local on=P.ground and not P.hold and P.x<e.x+e.w and P.x+P.w>e.x and abs(P.y+P.h-(e.y+e.h))<6
	if on and W.held("down") and (W.held("run") or e.pluck) then
		if not e.pluck then C.sfx("pluck",e,"grab") end
		e.pluck=(e.pluck or 0)+dt
		P.vx=0
		if e.pluck>=Sm.time("pluck_frames") then
			e.pluck=nil
			W.emit(e,"plucked")
			W.pickup(e)
		end
	else e.pluck=nil end
end

-- returns true when this module owns the entity this frame
function I.update(e,dt)
	local P=W.P()
	if e==P.hold then held(e,dt); return true end
	if e.d.ai=="keg" or e.d.kind=="trigger" then return false end
	if not (e.frozen or e.shelled or e.thrown or e.d.ai=="buried" or (e.d.grabbable==1 and e.d.kind=="prop")) then return false end
	if not e.awake then return true end
	e.t=e.t+dt
	if e.inv then e.inv=e.inv-dt end
	if e.frozen then ice(e,dt)
	elseif e.shelled then shell(e,dt)
	elseif e.thrown then thrown(e,dt)
	elseif e.d.ai=="buried" then buried(e,dt)
	else prop(e,dt) end
	if not e.dead and (e.y>W.S().h*T or ((e.kicked or e.iceSlide or e.thrown) and (e.x<W.S().camx-96 or e.x>W.S().camx+W.G.vw+96))) then
		e.dead=true
	end
	return true
end

---------------------------------------------------------------- generic NPC rules
function I.snapshot(secs)
	for _,s in ipairs(secs) do
		for _,e in ipairs(s.ents) do
			if e.d.kind=="enemy" and not e.p.path then
				local copy={}
				for k,v in pairs(e) do copy[k]=v end
				e.origin=copy
			end
		end
	end
end

local function visible(x,w,margin)
	local S=W.S()
	return x+w>S.camx-margin and x<S.camx+W.G.vw+margin
end

-- Returns true while the enemy is asleep. SMBX puts an NPC back where it was
-- placed after it has been off screen for a while.
function I.activate(e,dt)
	if e.d.kind~="enemy" then return false end
	local respawn=Sm.n("npc_respawn")==1 and e.origin
	if not e.awake then
		if respawn and not visible(e.x,e.w,16) then return true end
		return false
	end
	if not e.faced then
		e.faced=true
		if Sm.n("npc_face_player")==1 and not e.p.direction and e.vx and e.vx~=0 then
			e.vx=(W.P().x>e.x and 1 or -1)*abs(e.vx)
		elseif e.p.direction then
			e.vx=(e.p.direction=="right" and 1 or -1)*abs(e.vx or 0)
		end
	end
	if not respawn or e.kicked or e==W.P().hold then return false end
	if visible(e.x,e.w,64) then e.away=0; return false end
	e.away=(e.away or 0)+dt
	if e.away>=Sm.time("npc_respawn_frames") and not visible(e.origin.x,e.origin.w,16) then
		local o=e.origin
		for k in pairs(e) do e[k]=nil end
		for k,v in pairs(o) do e[k]=v end
		e.origin,e.awake=o,nil
		return true
	end
	return false
end

-- Walking enemies turn around when they bump into each other.
function I.collide()
	if Sm.n("npc_turn_on_touch")~=1 then return end
	local ais=","..tostring(Sm.v("turn_ais"))..","
	local list={}
	for _,e in ipairs(W.S().ents) do
		if e.awake and not e.dead and not e.off and e.d.kind=="enemy" and not e.shelled and not e.thrown and not e.frozen
			and ais:find(","..tostring(W.prop(e,"ai") or "walk")..",",1,true) then list[#list+1]=e end
	end
	for i=1,#list do
		for j=i+1,#list do
			local a,b=list[i],list[j]
			if W.overlap(a,b) then
				local left,right=a,b
				if b.x<a.x then left,right=b,a end
				left.vx,right.vx=-abs(left.vx or 0),abs(right.vx or 0)
			end
		end
	end
end
return I
