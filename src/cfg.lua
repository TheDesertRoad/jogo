-- Mod settings: assets/settings/values.txt (numbers, ids) and events.txt
-- (default sounds, particles, music). Priority: object/NPC or tile
-- sound_<event>= / particle_<event>= > legacy property (ownOverride, such as
-- hit_sound or t.particle) > events.txt > literal fallback.
-- The literal passed by callers is only a safety net for a deleted line.
local R=require("src.res")
local C={}

local function field(owner,key)
	if not owner then return end
	local v
	if owner.d then
		v=owner.p and owner.p[key]
		if v==nil or v=="" then v=owner.d[key] end
	else
		v=owner[key]
	end
	if v~="" then return v end
end

function C.v(key,default)
	local v=R.values and R.values[key]
	if v==nil or v=="" then return default end
	return v
end

function C.ev(key,default)
	local v=R.events and R.events[key]
	if v==nil or v=="" then return default end
	return v
end

function C.sfx(event,owner,default,ownOverride)
	if ownOverride=="" then ownOverride=nil end
	local key="sound_"..event
	local own=field(owner,key)
	local name=tostring(own or ownOverride or C.ev(key,default or event))
	if name=="none" then return end
	-- Owner-defined sounds skip the player's [sounds] aliases.
	if own or ownOverride or owner then R.playNPC(name) else R.play(name) end
end

-- returns a list of particle names (empty for "none")
function C.particles(event,owner,default,ownOverride)
	if ownOverride=="" then ownOverride=nil end
	local key="particle_"..event
	local list={}
	for name in tostring(field(owner,key) or ownOverride or C.ev(key,default or "none")):gmatch("[^,%s]+") do
		if name~="none" then list[#list+1]=name end
	end
	return list
end

function C.song(name) return tostring(C.ev("music_"..name,name)) end

return C
