-- SMBX 1.3 rules. Numbers live in assets/settings/smbx.txt in original units
-- (px per frame, 32px blocks); this module converts and applies them.
local R=require("src.res")
local M={}
local D={physics_model="smbx",fps=65,walk_speed=3,run_speed=6,walk_accel=0.1,run_accel=0.05,skid=0.18,friction=0.07,
	stop_speed=0.18,overspeed_decel=0.1,gravity=0.4,max_fall=12,jump_velocity=5.7,jump_frames=20,spin_frames_less=6,
	jump_speed_bonus=0.2,npc_jump_frames=22,water_speed_scale=0.5,npc_gravity=0.26,npc_max_fall=8,npc_walk_speed=1.2,
	shell_speed=7.1,shell_throw_up=11,shell_up_forward=7,throw_x=5,throw_y=6,throw_up=10,throw_up_forward_x=3,
	throw_up_forward_y=8,can_hurt_wait=30,pluck_frames=12,ice_block_time=0,shell_wake=0,npc_face_player=1,
	npc_turn_on_touch=1,npc_respawn=1,npc_respawn_frames=180,turn_ais="walk,goomba,koopa,hop,chase,paragoomba,hopfly"}
local data={}
function M.load()
	local p="assets/settings/smbx.txt"
	data=love.filesystem.getInfo(p) and R.parse(p) or {}
end
function M.v(k)
	local v=data[k]
	if v==nil or v=="" then return D[k] end
	return v
end
local function n(k) return tonumber(M.v(k)) or D[k] end
M.n=n
-- conversions to this game's pixels per second (16px tiles = half scale)
function M.spd(k) return n(k)*0.5*n("fps") end
function M.acc(k) return n(k)*0.5*n("fps")^2 end
function M.time(k) return n(k)/n("fps") end
function M.on() return M.v("physics_model")=="smbx" end

function M.apply(phys,rules)
	if not M.on() then return end
	phys.walk_speed,phys.run_speed=M.spd("walk_speed"),M.spd("run_speed")
	phys.gravity,phys.gravity_held,phys.max_fall=M.acc("gravity"),M.acc("gravity"),M.spd("max_fall")
	phys.jump,phys.bounce=M.spd("jump_velocity"),M.spd("jump_velocity")
	rules.jump_hold=M.time("jump_frames")
	rules.spin_jump_hold=(n("jump_frames")-n("spin_frames_less"))/n("fps")
	rules.jump_speed_bonus=n("jump_speed_bonus")
end

-- One step of SMBX's horizontal player movement (UpdatePlayer in modPlayer.bas).
-- o: dir, run, ground, wet, ducking, grip, slide, scale
function M.horizontal(vx,o,dt)
	local unit=0.5*n("fps")
	local f=dt*n("fps")
	local x=vx/unit
	local sv=(o.scale or 1)*(o.wet and n("water_speed_scale") or 1)
	local walk,run=n("walk_speed")*sv,n("run_speed")*sv
	local d=o.dir
	if d~=0 and not (o.ducking and o.ground) then
		if o.run or x*d<walk then
			local a=x*d<walk and n("walk_accel") or n("run_accel")
			x=x+d*a*sv*(o.grip or 1)*f
			if x*d<0 then x=x+d*n("skid")*(o.slide or 1)*f end
		end
	else
		if o.ground or o.wet then
			local drop=n("friction")*sv*(o.slide or 1)*f
			x=x>0 and math.max(0,x-drop) or math.min(0,x+drop)
		end
		if math.abs(x)<n("stop_speed")*(o.slide or 1) then x=0 end
	end
	x=math.max(-16,math.min(16,x))
	local s=x<0 and -1 or 1
	local a=math.abs(x)
	if o.run then a=math.min(a,run)
	elseif a>n("walk_speed")+n("overspeed_decel")*sv then a=a-n("overspeed_decel")*f
	elseif a>walk then a=walk end
	return s*a*unit
end
return M
