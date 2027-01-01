local R=require("src.res")
local V={}
V.mode="level" -- "level" or "world": which folder and defaults are used
local STR_KEYS={name=true,next=true,music=true,bg=true,rules=true,front_parallax=true}
local function conv(k,v)
	if STR_KEYS[k] then return tostring(v) end
	local num=tonumber(v)
	return num~=nil and num or v
end
local function levelsDir()
	local world=V.mode=="world"
	local def=world and "assets/worlds" or "assets/levels"
	local d=tostring(R.path(world and "worlds_dir" or "levels_dir",def) or def):gsub("\\","/"):gsub("/+$","")
	if d=="" then d=def end
	return d
end
V.dir=levelsDir
local function path(n) return levelsDir().."/"..tostring(n)..".txt" end
local function levelDefaults()
	local top={name="New level",next="",rules="default",time=400,start=1,sx=2,sy=11}
	local secDef={music="Overworld",bg="bg_overworld",width=60,height=15,autoscroll=0,autoscroll_y=0,free=0,front_parallax=""}
	local p=V.mode=="world" and R.path("world_defaults","assets/settings/world_map.txt") or R.path("level_defaults","assets/settings/level.txt")
	if love.filesystem.getInfo(p) then
		local ok,doc=pcall(R.parse,p)
		if ok and type(doc)=="table" then
			local sec
			for _,s in ipairs(doc.sections or {}) do if s.id=="section" then sec=s; break end end
			local function apply(t,src,keys)
				if not src then return end
				for _,k in ipairs(keys) do
					local v=src[k]
					if v~=nil and (v~="" or k=="next" or k=="front_parallax") then t[k]=conv(k,v) end
				end
			end
			apply(top,doc,{"name","next","rules","time","start","sx","sy"})
			apply(secDef,sec,{"music","bg","width","height","autoscroll","autoscroll_y","free","front_parallax"})
		end
	end
	return top,secDef
end
V.levelDefaults=levelDefaults
-- Editor palettes: map objects only in world mode, enemies and items only in level mode.
function V.visible(d)
	if not d or not d.kind then return true end
	if d.mode=="both" then return true end
	if V.mode=="world" then return d.mode=="world" or d.kind=="trigger" or d.kind=="light" or d.kind=="emitter" end
	return d.mode~="world"
end
function V.key(x,y) return y*65536+x end
function V.section()
	local _,d=levelDefaults()
	local s={tiles={},front={},layers={},ents={},slopeLines={}}
	for k,v in pairs(d) do s[k]=v end
	return s
end
function V.parse(text)
	local top=levelDefaults()
	local L={name=top.name,next=top.next,rules=top.rules,time=top.time,start=top.start,sx=top.sx,sy=top.sy,sections={}}
	local S
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		local x,y,id,rest=line:match("^[tnf] ([%d%.]+) ([%d%.]+) (%S+) ?(.*)$")
		local qx1,qy1,qx2,qy2,qrest=line:match("^q ([%-%d%.]+) ([%-%d%.]+) ([%-%d%.]+) ([%-%d%.]+) ?(.*)$")
		local k,v=line:match("^([%w_]+)=(.*)$")
		local n,lx,ly,lid=line:match("^L (%-?%d+) (%d+) (%d+) (%S+)")
		if n and S then
			n=tonumber(n)
			S.layers[n]=S.layers[n] or {}
			S.layers[n][V.key(lx,ly)]=lid
		end
		if line=="[section]" then S=V.section(); table.insert(L.sections,S)
		elseif x and line:sub(1,1)=="t" and S then S.tiles[V.key(x,y)]=id
		elseif x and line:sub(1,1)=="f" and S then S.front[V.key(x,y)]=id
		elseif x and S then
			local e={x=tonumber(x),y=tonumber(y),id=id,p={}}
			for a,b in rest:gmatch("([%w_]+)=([^;]*)") do e.p[a]=b end
			table.insert(S.ents,e)
		elseif qx1 and S then
			local x1,y1,x2,y2=tonumber(qx1),tonumber(qy1),tonumber(qx2),tonumber(qy2)
			-- Ignore malformed or zero-length collision records rather than
			-- inserting NaN/nil coordinates that can break the editor or runtime.
			if x1 and y1 and x2 and y2 and (math.abs(x2-x1)>0.001 or math.abs(y2-y1)>0.001) then
				local lineData={x1=x1,y1=y1,x2=x2,y2=y2,props={}}
				for a,b in (qrest or ""):gmatch("([%w_]+)=([^;]*)") do lineData.props[a]=b end
				S.slopeLines=S.slopeLines or {}; table.insert(S.slopeLines,lineData)
			end
		elseif k then
			local t=S or L
			t[k]=conv(k,v)
		end
	end
	if not L.sections[1] then L.sections[1]=V.section() end
	return L
end
function V.text(L)
	local o={}
	local function fields(t,list)
		for k in list:gmatch("[%w_]+") do
			local v=t[k]
			if v~=nil and not (k=="front_parallax" and v=="") then o[#o+1]=k.."="..tostring(v) end
		end
	end
	fields(L,"name next rules time start sx sy")
	for _,S in ipairs(L.sections) do
		o[#o+1]="[section]"
		fields(S,"music bg width height autoscroll autoscroll_y free front_parallax")
		local keys={}
		for key in pairs(S.tiles) do keys[#keys+1]=key end
		table.sort(keys)
		for _,key in ipairs(keys) do o[#o+1]=("t %d %d %s"):format(key%65536,math.floor(key/65536),S.tiles[key]) end
		local front={}
		for key in pairs(S.front) do front[#front+1]=key end
		table.sort(front)
		for _,key in ipairs(front) do o[#o+1]=("f %d %d %s"):format(key%65536,math.floor(key/65536),S.front[key]) end
		for n=-3,3 do
			local lk={}
			for key in pairs(S.layers[n] or {}) do lk[#lk+1]=key end
			table.sort(lk)
			for _,key in ipairs(lk) do o[#o+1]=("L %d %d %d %s"):format(n,key%65536,math.floor(key/65536),S.layers[n][key]) end
		end
		for _,e in ipairs(S.ents) do
			local p={}
			for k,v in pairs(e.p) do if v~="" then p[#p+1]=k.."="..v end end
			o[#o+1]=("n %s %s %s %s"):format(e.x,e.y,e.id,table.concat(p,";"))
		end
		for _,lineData in ipairs(S.slopeLines or {}) do
			local p={}
			for k,v in pairs(lineData.props or {}) do if v~="" and v~=nil then p[#p+1]=k.."="..tostring(v) end end
			table.sort(p)
			o[#o+1]=("q %.3f %.3f %.3f %.3f %s"):format(lineData.x1,lineData.y1,lineData.x2,lineData.y2,table.concat(p,";"))
		end
	end
	return table.concat(o,"\n")
end
function V.load(n)
	return V.parse(love.filesystem.getInfo(path(n)) and love.filesystem.read(path(n)) or "")
end
function V.save(L,n)
	local dir=levelsDir()
	local f=io.open(love.filesystem.getSource().."/"..path(n),"w")
	if f then f:write(V.text(L)); f:close()
	else pcall(love.filesystem.createDirectory,dir); love.filesystem.write(path(n),V.text(L)) end
end
function V.exists(n) return love.filesystem.getInfo(path(n))~=nil end
-- numbered levels first, in numeric order
function V.list()
	local o={}
	local dir=levelsDir()
	if love.filesystem.getInfo(dir) then
		for _,f in ipairs(love.filesystem.getDirectoryItems(dir)) do
			local n=f:match("^(.+)%.txt$")
			if n then o[#o+1]=n end
		end
	end
	table.sort(o,function(a,b)
		local x,y=tonumber(a),tonumber(b)
		if x and y then return x<y end
		if x or y then return x~=nil end
		return a<b
	end)
	return o
end
function V.delete(n)
	os.remove(love.filesystem.getSource().."/"..path(n))
	love.filesystem.remove(path(n))
	return not V.exists(n)
end
return V
