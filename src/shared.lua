-- Flags shared by every level and world (switches, cleared levels, unlocked paths),
-- saved as plain text in saves/<world>.txt inside the LOVE save folder.
local S={flags={},version=0}
function S.reset() S.flags,S.data={},{}; S.version=S.version+1 end
S.data={}
function S.get(n) return S.flags[tostring(n)]==true end
function S.set(n,v)
	n=tostring(n)
	if v==nil then v=true end
	if S.get(n)~=v then S.flags[n]=v or nil; S.version=S.version+1 end
end
function S.toggle(n) S.set(n,not S.get(n)) end
-- "a,b,!c": every entry must hold
function S.test(expr)
	for t in tostring(expr or ""):gmatch("[^,%s]+") do
		local no,name=t:match("^(!?)(.*)$")
		if S.get(name)==(no=="!") then return false end
	end
	return true
end
local function path(w) return "saves/"..tostring(w)..".txt" end
function S.save(w)
	local o={}
	for k,v in pairs(S.data) do o[#o+1]=k.."="..tostring(v) end
	for k in pairs(S.flags) do o[#o+1]="flag "..k end
	table.sort(o)
	love.filesystem.createDirectory("saves")
	love.filesystem.write(path(w),table.concat(o,"\n"))
end
function S.load(w)
	S.reset()
	if not love.filesystem.getInfo(path(w)) then return false end
	for line in love.filesystem.lines(path(w)) do
		local f=line:match("^flag (.+)$")
		local k,v=line:match("^([%w_]+)=(.*)$")
		if f then S.flags[f]=true elseif k then S.data[k]=tonumber(v) or v end
	end
	return true
end
return S
