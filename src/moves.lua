-- Extra player moves: ground pound, wall and triple jumps, leaf flight and tail,
-- giant / tiny / shell forms and the rideable mount. Tuned in assets/gameplay/*.txt.
-- The ordinary jump, SMBX-style spin jump, run-up flight and power-up attacks
-- use the same fixed-step physics as src/game.lua.
local R,V,F=require("src.res"),require("src.level"),require("src.fx")
local C=require("src.cfg")
local M={}
local W -- functions shared with game.lua
local T=16
local floor,min,max,abs=math.floor,math.min,math.max,math.abs

local DEFAULT={
	ground_pound=1,ground_pound_underwater=0,pound_speed=330,pound_hover=0.18,
	wall_jump=1,wall_jump_underwater=0,wall_slide_speed=50,wall_jump_x=150,wall_jump_y=245,
	triple_jump=1,triple_jump_underwater=0,triple_window=0.2,triple_min_speed=60,jump2=1.12,jump3=1.28,
	coyote_time=0.09,jump_buffer=0.12,jump_speed_bonus=0.2,
	jump_hold=0.333333,spin_jump_hold=0.233333,spin_duration=0.417,
	run_meter_time=0.583333,fly_time=5.333333,spin_fly_time=2.5,fly_flap=135,fly_lift=1800,
			leaf_glide_speed=48,
	leaf_glide_drag=0.9,
	swim_exit_speed=185,
	swim_exit_margin=30,
	swim_exit_boost=35,
	fire_cooldown=0.5,
		twirl_hit_sound="enemy_stomp",
	twirl_miss_sound="tap",
	twirl_player_hit_sound="shell_hit"

}

function M.bind(api) W=api end
local function opt(k) return tonumber(W.rules()[k]) or DEFAULT[k] end
M.opt=opt
local function can(k,P) return opt(k)==1 and (not P.wet or opt(k.."_underwater")==1) end

function M.reset(P)
	P.coyote,P.buffer,P.land,P.stage,P.meter,P.flight=0,0,0,0,0,0
	P.jumpHold,P.jumpVelocity,P.jumpHoldKey=0,nil,nil
	P.spinJump=false
	P.fireCD=0
		P.twirlSound=nil
end

-- Mount settings: the mount's NPC text can be overridden by mount_<name>
-- in the gameplay rules file.
local function mopt(P,k,d)
	return tonumber(W.rules()["mount_"..k] or P.mount.d[k]) or d
end

-------------------------------------------------------------- rewards
local function give(what)
	local k,v=tostring(what):match("^([%a_]+)[=:]?(.*)$")
	local P,G=W.P(),W.G
	if k=="life" then G.lives=G.lives+(tonumber(v) or 1); C.sfx("life")
	elseif k=="coins" then for _=1,min(999,tonumber(v) or 1) do W.coin() end
	elseif k=="score" then G.score=G.score+(tonumber(v) or 1000)
	elseif k=="star" then P.star=tonumber(v) or 8; R.song(C.song("star"))
	elseif k=="form" then W.setForm(v)
	elseif k=="ability" and P.mount then P.mount.ability,P.mount.charges=v,3; P.mount.time=mopt(P,"ability_time",12)
	elseif k=="spawn" then
		local e=W.make(v,P.x,P.y-24)
		if e then e.awake=true; table.insert(W.S().ents,e) end
	end
end

-- [eat_reward_x], [kill_reward_x] and [collect_reward_x] sections.
function M.count(kind,id)
	local G=W.G
	G.counts=G.counts or {}
	for _,s in ipairs(W.rules().sections or {}) do
		if s.id:match("^"..kind.."_reward") and (s.entity=="any" or s.entity==id) then
			G.counts[s.id]=(G.counts[s.id] or 0)+1
			if G.counts[s.id]>=(tonumber(s.count) or 1) then
				if s.repeats~=0 then G.counts[s.id]=0 else G.counts[s.id]=-1e9 end
				give(s.give); R.play(s.sound or C.ev("sound_reward","power"))
				if s.message then W.note(tostring(s.message)) end
			end
		end
	end
end

---------------------------------------------------------------- jumping
local function startJumpHold(P,phys,key,duration,scale)
	P.jumpVelocity=-(phys.jump+abs(P.vx)*opt("jump_speed_bonus"))*(scale or 1)
	P.jumpHold=duration
	P.jumpHoldKey=key
	P.vy=P.jumpVelocity
end

-- Bounce off a stomped NPC. Holding jump keeps rising for 22 frames, as in SMBX.
function M.bounce()
	local P,phys=W.P(),W.phys()
	P.vy,P.ground,P.pound=-phys.bounce,false,nil
	local key=W.held("jump") and "jump" or W.twirlHeld() and "twirl"
	if key then
		P.jumpVelocity,P.jumpHold,P.jumpHoldKey=-phys.bounce,require("src.smbx").time("npc_jump_frames"),key
	else P.jumpHold=0 end
end

local function jump(P,phys)
	local stage=1
	if can("triple_jump",P) and P.land>0 and abs(P.vx)>=opt("triple_min_speed") and P.stage<3 and not P.mount then
		stage=P.stage+1
	end
	P.stage,P.land=stage,0
	local k=stage==3 and opt("jump3") or stage==2 and opt("jump2") or 1
	k=k*(P.f.jump_scale or 1)*(P.mount and mopt(P,"jump",1.1) or 1)
	P.climbing,P.sliding,P.coyote,P.buffer,P.ground=false,false,0,0,false
	startJumpHold(P,phys,"jump",opt("jump_hold"),k)
		P.spinJump=false
	P.wild,P.twirl=false,0
	P.twirlSound=nil
	if stage==3 then P.flip=0.5 end
	W.stateFx("jump")
end

-- SMBX's spin jump is an alternate jump from the floor, not a second
-- mid-air boost. Its held-jump window is six frames shorter than a normal jump.
function M.spinKey()
	local P,phys=W.P(),W.phys()
	if P.mount then M.dismount(true); P.vy=P.vy*1.2; return true end
	if P.wet or P.pound or P.hold then return false end
	if not (P.ground or P.climbing or P.coyote>0) then return false end
	P.climbing,P.sliding,P.coyote,P.buffer,P.ground=false,false,0,0,false
	P.stage,P.land=0,0
	startJumpHold(P,phys,"twirl",opt("spin_jump_hold"))
	P.spinJump=true
	P.twirl=opt("spin_duration")
	P.twirlSound={
		kind="twirl",
		entityHit=false,
		playerHit=false
	}
	P.twirled,P.wild=true,true
	if P.f.fly==1 and P.meter>=1 then P.flight=opt("spin_fly_time"); P.meter=0 end
	W.stateFx("twirl")
	return true
end

local function nearWaterSurface(P)
	local S=W.S()
	local px=P.x+P.w/2

	-- Check configured water-body surfaces first.
	for _,volume in ipairs(S.water or {}) do
		if not volume.off
			and px>=volume.x
			and px<volume.x+volume.w
			and P.y+P.h>volume.y
			and P.y<volume.y+volume.h then

			if P.y<=volume.y+opt("swim_exit_margin") then
				return true
			end
		end
	end

	-- Tile-based water: the player's head must be close to air.
	return not W.wet(px,P.y-2)
end

function M.jumpKey()
	local P,phys=W.P(),W.phys()

	if P.pound then return end

	if P.mount and W.held("down") and P.ground then
		M.dismount(true)
		return
	end

	if P.wet and W.held("up") and nearWaterSurface(P) then
		-- Strong upward swimming exit.
		P.wet,P.inwater=false,false
		P.ground=false
		P.jumpHold=0
		P.pound=nil

		local dir=(W.held("right") and 1 or 0)
			-(W.held("left") and 1 or 0)

		P.vy=-opt("swim_exit_speed")

		if dir~=0 then
			P.face=dir
			P.vx=P.vx+dir*opt("swim_exit_boost")
		end

		W.stateFx("water_exit")

	elseif P.wet then
		-- Normal underwater swimming stroke.
		if P.ground or P.climbing then
			P.ground=false
		end

		P.jumpHold=0
		P.vy=-phys.swim_stroke
		W.stateFx("swim")

	elseif P.flight>0 and not P.ground then
		P.vy=max(
			-(phys.jump*0.5),
			P.vy-opt("fly_flap")
		)

		W.stateFx("fly")

	elseif P.f.fly==1 and P.meter>=1 and P.ground then
		jump(P,phys)
		P.flight=opt("fly_time")

	elseif P.ground or P.climbing or P.coyote>0 then
		jump(P,phys)

	elseif P.wall and can("wall_jump",P) then
		P.vy,P.lock,P.lockvx=
			-opt("wall_jump_y"),
			0.18,
			-P.wall*opt("wall_jump_x")

		P.vx,P.face,P.wall,P.stage=
			P.lockvx,
			-P.wall,
			nil,
			0

		P.jumpHold=0
		P.jumpHoldKey=nil
		P.buffer=0
		P.wallJump=0.24

		W.stateFx("wall_jump")

	elseif P.f.fly==1 then
		P.vy=max(
			-(phys.jump*0.5),
			P.vy-opt("fly_flap")
		)

		P.buffer=opt("jump_buffer")
		W.stateFx("fly")

	elseif P.mount and P.mount.ability=="wings" then
		P.vy=-opt("fly_flap")
		W.stateFx("fly")

	else
		P.buffer=opt("jump_buffer")
	end
end

function M.downKey()
	local P=W.P()
	if P.mount and P.mount.mouth and P.ground then M.swallow(); return end
	if P.ground or P.climbing or P.pound or P.hold or not can("ground_pound",P) then return end
	if P.mount and mopt(P,"pound",1)~=1 then return end
	P.pound,P.flight={t=opt("pound_hover")},0
P.wild,P.twirl=false,0
P.jumpHold=0
W.stateFx("ground_pound")
end

------------------------------------------------------------- the mount
function M.mount(e)
	local P=W.P()
	e.dead=true
	P.mount={d=e.d,p=e.p,time=0,flutter=0}
	P.pound,P.flight=nil,0
	P.jumpHold=0
	C.sfx("mount",e); W.emit(e,"touched")
end

function M.dismount(leap,run)
	local P=W.P()
	local m=P.mount
	if not m then return end
	P.mount=nil
	local e=W.make(m.d.id,P.x,P.y+P.h-14,m.p)
	if e then
		e.awake,e.grace,e.flee,e.vx=true,0.8,run,run and -P.face*120 or 0
		table.insert(W.S().ents,e)
	end
	if leap then P.vy,P.ground=-W.phys().jump*0.9,false; C.sfx("jump") end
end

local function edible(o)
	local d=o.d
	if o.shelled then return true end
	local ai=o.p.ai or d.ai
	if ai=="bolt" or ai=="missile" or ai=="homing" or ai=="roll" or ai=="keg" or ai=="swing" or ai=="rod" then return false end
	if d.edible==0 or o.hidden or o.hp and o.hp>1 then return false end
	return d.edible==1 or d.kind=="enemy" and d.invincible~=1 and d.ai~="boss"
end

function M.runKey()
	local P=W.P()
	local m=P.mount
	if m then
		if m.mouth then
			-- Spit a held enemy or shell back out as a projectile.
			local o=m.mouth; m.mouth=nil
			o.frozen,o.solidBody,o.iceSlide=nil,nil,nil
			o.dead,o.thrown,o.awake,o.grace=false,true,true,0.4
			o.ax,o.ay,o.hx,o.hy,o.post=nil,nil,nil,nil,nil
			o.x,o.y,o.vx,o.vy=P.x+(P.face>0 and P.w or -o.w),P.y+P.h-o.h-6,P.face*230,-60
			if o.shelled then o.thrown,o.kicked,o.vx,o.vy,o.combo=false,true,P.face*(o.d.kick_speed or 170),0,0 end
			table.insert(W.S().ents,o); C.sfx("spit",m)
		elseif m.ability=="fire" and m.charges>0 then
			m.charges=m.charges-1
			for i=-1,1 do
				local s=W.make(tostring(m.d.fire_shot or C.v("mount_fire_shot","ember")),P.x+P.w/2,P.y+P.h-10)
				if s then s.vx,s.vy,s.awake=P.face*(s.d.speed or 180),i*80,true; table.insert(W.S().ents,s) end
			end
			C.sfx("mount_fire",m)
			if m.charges==0 then m.ability=nil end
		elseif not m.tongue then m.tongue={t=0,up=W.held("up")}; C.sfx("tongue",m) end
		return true
	end
if P.f.tail==1 and P.spin<=0 then
	P.spin=0.417
	P.twirlSound={
		kind="tail",
		entityHit=false,
		playerHit=false
	}
P.actionState,P.actionTimer="tail_attack",0.417
W.stateFx("tail_attack")
		local tx=floor((P.face>0 and P.x+P.w+8 or P.x-8)/T)
		W.bump(tx,floor((P.y+P.h-6)/T))
	end
	-- Fire and ice forms fire while Run is held. M.pre applies SMBX's
	-- cooldown and two-projectile limit; consume the key press here so the
	-- old one-shot game.lua handler does not create a duplicate projectile.
	if P.f.shoot then return true end
end

function M.swallow()
	local P=W.P()
	local m=P.mount
	local o=m.mouth
	m.mouth=nil
	C.sfx("swallow",o); for _,pn in ipairs(C.particles("swallow",o)) do W.fx(pn,P.x,P.y) end
	W.G.score=W.G.score+(o.d.score or 100)
	W.emit(o,"eaten"); W.emit(o,"killed")
	local a=o.d.ability
	if a=="star" then give("star") elseif a then give("ability="..a) end
	if o.d.gives then give(o.d.gives) end
	M.count("eat",o.d.id)
end

---------------------------------------------------------------- update
-- Called before collision. It may override velocity and start held attacks.
function M.pre(dt)
	local P,phys,S=W.P(),W.phys(),W.S()
	local dir=(W.held("right") and 1 or 0)-(W.held("left") and 1 or 0)
	P.spin=max(0,(P.spin or 0)-dt); P.flip=max(0,(P.flip or 0)-dt)
	if P.twirlSound then
	P.twirlSound.touchingNow={}
	P.twirlSound.playerHitNow=false
end
	P.actionTimer=max(0,(P.actionTimer or 0)-dt)
P.wallJump=max(0,(P.wallJump or 0)-dt)

if P.actionTimer<=0 then
	P.actionState=nil
end
	if P.ground then P.coyote=opt("coyote_time") else P.coyote=max(0,P.coyote-dt) end
	P.land=max(0,P.land-(P.ground and dt or 0))
	P.buffer=max(0,P.buffer-dt)
	if P.lock and P.lock>0 then P.lock=P.lock-dt; P.vx=P.lockvx end

	-- SMBX's jump-height control: while the relevant button remains held,
	-- the initial upward velocity is sustained for 20 frames (14 for spin).
	if P.jumpHold and P.jumpHold>0 then
		local held=P.jumpHoldKey=="twirl"
			and W.twirlHeld()
			or P.jumpHoldKey=="jump" and W.held("jump")
		if held then
			P.vy=(P.jumpVelocity or -phys.jump)+(phys.gravity or 900)*dt
			P.jumpHold=max(0,P.jumpHold-dt)
		else
			P.jumpHold=0
		end
	end

	if P.pound then
		P.vx=0
		if P.wet and opt("ground_pound_underwater")~=1 then P.pound=nil
		elseif P.pound.t>0 then P.pound.t=P.pound.t-dt; P.vy=0
		else P.vy=opt("pound_speed") end
		return
	end

	-- Fire / ice projectiles behave like SMBX's held Run attack: cooldown,
	-- projectile cap, and the player's current horizontal momentum are kept.
	P.fireCD=max(0,(P.fireCD or 0)-dt)
	if P.f.shoot and W.held("run") and P.fireCD<=0 and not P.wet and not P.hold
		and not P.sliding and not P.mount and not P.climbing then
		local active=0
		for _,e in ipairs(S.ents) do
			if not e.dead and e.d.kind=="shot" then active=active+1 end
		end
		if active<2 then
			local shot=W.make(P.f.shoot,P.x+(P.face>0 and P.w or -8),P.y+6)
			if shot then
				shot.vx=P.face*(shot.d.speed or 180)+P.vx/3.5
				shot.vy=0
				shot.awake=true
table.insert(S.ents,shot)
P.actionState,P.actionTimer="attack",0.25
W.stateFx("attack")
			end
		end
		P.fireCD=opt("fire_cooldown")
	end

	-- Wall slide and wall jump are project-specific moves; retain them.
	P.wall=nil
	if not P.ground and not P.wet and dir~=0 and P.vy>0 and not P.climbing and can("wall_jump",P) and not P.mount then
		local tx=floor((P.x+(dir>0 and P.w+1 or -1))/T)
		if tx>=0 and tx<S.w and W.blocks(tx,floor((P.y+4)/T)) and W.blocks(tx,floor((P.y+P.h-2)/T)) then
			P.wall,P.vy=dir,min(P.vy,opt("wall_slide_speed"))
		end
	end

	-- SMB3 leaf-style run-up, flight and controlled gliding.
	if P.f.fly==1 then
		if P.ground then
			if abs(P.vx)>=phys.run_speed then
				P.meter=min(1,P.meter+dt/opt("run_meter_time"))
			else
				P.meter=max(0,P.meter-dt*(18/35))
			end
		end

		P.leafGliding=false

		if P.flight>0 then
			P.flight=P.flight-dt

			if P.flight<=0 then
				P.flight=0
				P.meter=0

			elseif not P.ground and P.vy>0 and W.held("down") then
				-- Holding Down while descending produces a controlled,
				-- slow leaf glide.
				P.leafGliding=true

				P.vy=min(
					P.vy,
					opt("leaf_glide_speed")
				)

				P.vx=P.vx*(1-min(1,dt*opt("leaf_glide_drag")))

			elseif not P.ground and W.held("jump") and P.vy>-(phys.jump*0.5) then
				-- Jump continues to provide a small amount of upward lift.
				P.vy=max(
					-(phys.jump*0.5),
					P.vy-opt("fly_lift")*dt
				)
			end
		end
	else
		P.meter=0
		P.flight=0
		P.leafGliding=false
	end

	-- Mount flutter, mount abilities and shell sliding remain game-specific.
	local m=P.mount
	if m and mopt(P,"flutter",1)==1 then
		if P.ground then m.flutter=mopt(P,"flutter_time",0.6)
		elseif W.held("jump") and P.vy>0 and m.flutter>0 then m.flutter=m.flutter-dt; P.vy=-30 end
	end
	if m and m.ability=="speed" then P.vx=max(-230,min(230,P.vx*(1+dt*2))) end
	if P.f.shellslide==1 then
		if not P.shell and P.ground and W.held("down") and abs(P.vx)>=phys.run_speed*0.85 then P.shell=P.vx>0 and 1 or -1 end
		if P.shell then
			if not W.held("down") then P.shell=nil else P.vx,P.face=P.shell*200,P.shell end
		end
	else
		P.shell=nil
	end
end

local function hitEnemies(x,y,w,h,by,moveAttack)
	local P=W.P()

	local tailAttack=by==P
		and P.twirlSound
		and P.twirlSound.kind=="tail"
		and (P.spin or 0)>0

	for _,o in ipairs(W.S().ents) do
		local touching=not o.dead and not o.hidden and o.awake
			and o.d.kind=="enemy"
			and o.x<x+w and x<o.x+o.w
			and o.y<y+h and y<o.y+h

		if touching then
			local immunity=tonumber(
				(o.p and o.p.twirl_pound) or o.d.twirl_pound
			) or 0

			local oldHP,oldDead,oldFuse=o.hp,o.dead,o.fuse

			local canDamage=o.d.invincible~=1
				and not (moveAttack and immunity>0)

			if canDamage then
				W.kill(o,by)
			end

			if tailAttack then
				local damaged=
					oldHP~=o.hp
					or (not oldDead and o.dead)
					or oldFuse~=o.fuse

				M.twirlEntityContact(o,damaged)
			end
		end
	end
end
-- Called after player collision.
function M.post(dt)
	local P,S=W.P(),W.S()
	if P.shell and P.hitx then
		P.shell=-P.shell
		W.bump(floor((P.shell>0 and P.x-2 or P.x+P.w+2)/T),floor((P.y+P.h-8)/T))
	end
	if P.shell then hitEnemies(P.x-2,P.y,P.w+4,P.h,P) end
	if P.spin>0 then hitEnemies(P.x-12,P.y+P.h-16,P.w+24,16,P) end
	if P.f.waterrun==1 and P.vy>=0 and abs(P.vx)>W.phys().walk_speed then
		local ty=floor((P.y+P.h+1)/T)
		local t,a=W.tileAt(floor((P.x+P.w/2)/T),ty),W.tileAt(floor((P.x+P.w/2)/T),ty-1)
		if t and t.liquid==1 and not (a and a.liquid==1) and P.y+P.h<=ty*T+5 then
			P.y,P.vy,P.ground,P.wet,P.inwater=ty*T-P.h,0,true,false,false
		end
	end
	if P.f.mega==1 then
		-- Giant characters break nearby breakable tiles.
		for ty=floor(P.y/T),floor((P.y+P.h-1)/T) do
			for tx=floor((P.x-5)/T),floor((P.x+P.w+5)/T) do
				local key=V.key(tx,ty)
				local t=W.tileAt(tx,ty)

				if t and t.breakable==1 and not S.loot[key] then
					S.tiles[key]=nil

					for _,pn in ipairs(C.particles("break",t,nil,t.particle)) do W.fx(pn,tx*T+4,ty*T) end

					C.sfx("break",t)
				end
			end
		end

		-- Contact with enemies is lethal while giant.
		hitEnemies(P.x-4,P.y,P.w+8,P.h+2,P)
	end
	if P.formTime then
		P.formTime=P.formTime-dt
		if P.formTime<=0 then P.formTime=nil; W.setForm(tostring(P.f.after or "big")); P.inv=1.5 end
	end
	if P.ground then
		if not P.was then
			if P.f.mega==1 then
				F.shake(
					tonumber(W.rules().mega_landing_shake) or 3,
					24,
					0.2
				)

				for _,pn in ipairs(C.particles("mega_landing")) do W.fx(pn,P.x+P.w/2,P.y+P.h-2) end
			end

			P.land=opt("triple_window")
			P.spinJump=false
			P.jumpHold=0
			if P.stage>=3 then P.stage=0 end
			if P.mount and P.mount.ability=="quake" and not P.pound then
				F.shake(4,25,0.3); hitEnemies(S.camx,P.y+P.h-20,W.G.vw,22,P)
			end
			if P.buffer>0 then jump(P,W.phys()) end
		elseif P.land<=0 then P.stage=0 end
if P.pound then
	P.pound=nil
	P.actionState,P.actionTimer="ground_pound_impact",0.28
	W.stateFx("ground_pound_impact")

	if P.onEnt then
		W.solidPound(P.onEnt)
		P.vy,P.ground=-W.phys().jump*0.7,false
	else
		local ty=floor((P.y+P.h+2)/T)
		for tx=floor((P.x+1)/T),floor((P.x+P.w-1)/T) do
			W.bump(tx,ty,true)
		end
	end

	hitEnemies(P.x-14,P.y+P.h-12,P.w+28,14,P,true)
end
	end
	P.was=P.ground and true or false

	local m=P.mount
	if m and m.ability and m.ability~="fire" then
		m.time=m.time-dt
		if m.time<=0 then m.ability=nil end
	end
	if m and m.mouth then
		m.held=(m.held or 8)-dt
		if m.held<=0 then M.swallow() end
	end
	if m and m.tongue then
		local q=m.tongue
		q.t=q.t+dt
		local reach=mopt(P,"tongue",40)*math.sin(min(1,q.t/0.3)*math.pi)
		q.x,q.y=P.x+P.w/2+P.face*(P.w/2+reach),P.y+P.h-10
		if q.up then q.x,q.y=P.x+P.w/2+P.face*4,P.y+P.h-10-reach end
		for _,o in ipairs(S.ents) do
			if not m.mouth and not o.dead and o.awake and (o.d.kind=="item" or o.d.kind=="enemy" and edible(o))
				and o.x<q.x+4 and q.x-4<o.x+o.w and o.y<q.y+6 and q.y-6<o.y+o.h then
				o.dead=true
				if o.d.kind=="item" then W.collect(o)
				else
					m.mouth,m.held=o,mopt(P,"hold_time",8)
					if (o.p.ai or o.d.ai)=="plant" or (o.p.ai or o.d.ai)=="leash" then M.swallow() end
				end
				break
			end
		end
		if q.t>=0.3 then m.tongue=nil end
	end
end

local function playTwirlSound(P,key)
	local current=W.rules() or {}
	local defaults=R.gameplay and R.gameplay.default or {}

	local sound=current[key]
	if sound==nil then sound=defaults[key] end
	if sound==nil then sound=DEFAULT[key] end

	if sound and tostring(sound)~="" and tostring(sound)~="none" then
		R.play(tostring(sound))
	end
end

function M.twirlEntityContact(e,damaged)
	local P=W.P()
	local attack=P and P.twirlSound
	if not attack then return end

	attack.touchingNow=attack.touchingNow or {}

	local alreadyTouching=attack.touching and attack.touching[e]

	if not alreadyTouching and not attack.playerHitNow then
		local key=damaged and "twirl_hit_sound" or "twirl_miss_sound"
		playTwirlSound(P,key)
	end

	attack.touchingNow[e]=true

	if damaged then
		attack.entityHit=true
	end
end

function M.twirlPlayerDamage()
	local P=W.P()
	local attack=P and P.twirlSound
	if not attack then return end

	attack.playerHit=true
	attack.playerHitNow=true

	playTwirlSound(P,"twirl_player_hit_sound")
end

function M.finishTwirlSounds()
	local P=W.P()
	local attack=P and P.twirlSound
	if not attack then return end

	attack.touching=attack.touchingNow or {}
	attack.touchingNow={}

	local done=
		(attack.kind=="tail" and (P.spin or 0)<=0)
		or (attack.kind=="twirl" and (not P.wild or P.ground or P.wet))

	if done then
		P.twirlSound=nil
	end
end

function M.draw(g)
	local P=W.P()
	local m=P.mount
	if not m then return end
	local d=m.d
	local x,y=P.x+P.w/2,P.y+P.h
	local frame=d.quads[floor(P.anim/10)%#d.quads+1]
	if m.tongue and m.tongue.x then
		g.setColor(0.95,0.4,0.55); g.setLineWidth(3)
		g.line(x+P.face*6,m.tongue.y,m.tongue.x,m.tongue.y)
		g.circle("fill",m.tongue.x,m.tongue.y,3); g.setLineWidth(1)
	end
	g.setColor(1,1,1)
	g.draw(d.img,frame,floor(x),floor(y),0,P.face,1,d.fw/2,d.fh)
	if m.mouth then g.setColor(1,1,1); g.circle("fill",x+P.face*10,y-11,3) end
end

return M
