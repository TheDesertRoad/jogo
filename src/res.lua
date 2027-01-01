local Music=require("src.music")
local R={vol={music=1,sfx=1},tiles={},tileList={},npcs={},npcList={},sfx={},music={},images={},weather={},parallax={},postprocessing={},reloadListeners={},lighting={}}

function R.onReload(fn)
	if type(fn)=="function" then R.reloadListeners[#R.reloadListeners+1]=fn end
end

-- Master TXT paths live in [files] of assets/config.txt; F5 reloads them.
function R.path(key,default)
	if not R.paths then
		R.paths={}
		local p="assets/config.txt"
		if love.filesystem.getInfo(p) then
			local ok,cfg=pcall(R.parse,p)
			if ok and type(cfg)=="table" then
				for _,sec in ipairs(cfg.sections or {}) do
					if sec.id=="files" then
						for k,v in pairs(sec) do
							if k~="id" and v~=nil and tostring(v)~="" then
								R.paths[k]=tostring(v):gsub("\\","/")
							end
						end
					end
				end
			end
		end
	end
	local v=R.paths[key]
	if v~=nil and v~="" then return v end
	return default
end

function R.parse(path)
	local root={}
	local cur=root
	for raw in love.filesystem.lines(path) do
		local line=raw:gsub("\r","")
		local name=line:match("^%[(.+)%]$")
		if name then
			cur={id=name}
			root.sections=root.sections or {}
			table.insert(root.sections,cur)
		else
			local k,v=line:match("^([%w_]+)=(.*)$")
			if k then cur[k]=tonumber(v) or v end
		end
	end
	return root
end

function R.image(path)
	if not R.images[path] then
		local i=love.graphics.newImage(path)
		local w,h=i:getDimensions()
		assert(w>=2 and h>=2 and w<=2048 and h<=2048,path.." must be 2x2 to 2048x2048")
		R.images[path]=i
	end
	return R.images[path]
end

local function files(dir,ext)
	local out={}
	local ok,items=pcall(love.filesystem.getDirectoryItems,dir)
	if not ok or type(items)~="table" then return out end
	for _,f in ipairs(items) do
		local n,e=f:match("^(.+)%.(%w+)$")
		if n and ext[e:lower()] then out[#out+1]={n,dir.."/"..f} end
	end
	table.sort(out,function(a,b) return a[1]<b[1] end)
	return out
end

R.files=files

-- A frame is a rectangle in an atlas; extra animation frames sit to its right.
local function frames(d,img,w,h)
	d.img,d.quads=img,{}
	for i=0,(d.frames or 1)-1 do
		d.quads[i+1]=love.graphics.newQuad((d.x or 0)+i*w,d.y or 0,w,h,img:getDimensions())
	end
	d.fw,d.fh=w,h
end

local function assetPath(folder,name)
	folder=tostring(folder or ""):gsub("\\","/"):gsub("/+$","")
	name=tostring(name or ""):gsub("\\","/")
	if name=="" then return folder end
	if name:match("^assets/") or name:match("^/") then return name end
	if love.filesystem.getInfo(name) then return name end
	if love.filesystem.getInfo(folder.."/"..name) then return folder.."/"..name end
	if love.filesystem.getInfo("assets/"..name) then return "assets/"..name end
	return folder.."/"..name
end
R.assetPath=assetPath

local function flopSprite(d,state)
	local img=d.img
	local imageName=d[state.."_image"]

	-- A missing state image falls back to the original NPC image.
	if imageName and imageName~="" then
		local path=assetPath("assets/npcs",imageName)

		if love.filesystem.getInfo(path) then
			local ok,loaded=pcall(R.image,path)
			if ok and loaded then img=loaded end
		end
	end

	local fw=tonumber(d[state.."_frame_w"]) or d.fw
	local fh=tonumber(d[state.."_frame_h"]) or d.fh
	local x=tonumber(d[state.."_x"])
	local y=tonumber(d[state.."_y"])

	if x==nil then
		x=img==d.img and (tonumber(d.x) or 0) or 0
	end

	if y==nil then
		y=img==d.img and (tonumber(d.y) or 0) or 0
	end

	local iw,ih=img:getDimensions()

	-- Invalid frame dimensions fall back to the original sprite.
	if fw<1 or fh<1 or x<0 or y<0 or x+fw>iw or y+fh>ih then
		img=d.img
		iw,ih=img:getDimensions()
		fw,fh=d.fw,d.fh
		x,y=tonumber(d.x) or 0,tonumber(d.y) or 0
	end

	local available=math.max(1,math.floor((iw-x)/fw))
	local first=math.floor(tonumber(d[state.."_frame"]) or 1)
	first=math.max(1,math.min(available,first))

	local count=math.floor(tonumber(d[state.."_frames"]) or 1)
	count=math.max(1,math.min(count,available-first+1))

	local sprite={
		img=img,
		quads={},
		fw=fw,
		fh=fh,
		fps=tonumber(d[state.."_fps"]) or tonumber(d.fps) or 6
	}

	for i=0,count-1 do
		sprite.quads[i+1]=love.graphics.newQuad(
			x+(first+i-1)*fw,
			y,
			fw,
			fh,
			iw,
			ih
		)
	end

	return sprite
end

-- Draws a TXT-defined foreground parallax stack in world coordinates.
-- scroll_x/scroll_y are camera-follow multipliers: 0 is screen-fixed,
-- 1 moves with the level, and values between them create parallax depth.
function R.drawParallax(name,camx,camy,vw,vh,now)
	local config=R.parallax and R.parallax[tostring(name or "")]
	if not config then return end
	local g=love.graphics
	for _,layer in ipairs(config.sections or {}) do
		if layer.image and layer.image~="" and tostring(layer.enabled or 1)~="0" then
			if not layer.img then
				local ip=assetPath("assets/parallax",layer.image)
				if not love.filesystem.getInfo(ip) then ip=assetPath("assets/backgrounds",layer.image) end
				local ok,im=pcall(R.image,ip)
				if not ok then ok,im=pcall(R.image,assetPath("assets/backgrounds",layer.image)) end
				if ok then layer.img=im end
			end
			local image=layer.img
			if image then
			local iw,ih=image:getDimensions()
			local scale=tonumber(layer.scale) or 1
			local w,h=math.max(1,iw*scale),math.max(1,ih*scale)
			local sx=tonumber(layer.scroll_x) or 0.35
			local sy=tonumber(layer.scroll_y) or 0
			local drift=tonumber(layer.drift) or 0
			local driftY=tonumber(layer.drift_y) or 0
			local anchorX=camx*sx+(tonumber(layer.x) or 0)+now*drift
			local anchorY=camy*sy+(tonumber(layer.y) or 0)+now*driftY
			local repeatX=tonumber(layer.repeat_x or 1)==1
			local repeatY=tonumber(layer.repeat_y or 0)==1
			local startX=repeatX and (anchorX+math.floor((camx-anchorX)/w)*w) or anchorX
			local startY=repeatY and (anchorY+math.floor((camy-anchorY)/h)*h) or anchorY
			local tint=tostring(layer.tint or "255,255,255")
			local alpha=tonumber(layer.alpha) or 1
			local rotation=math.rad(tonumber(layer.rotation) or 0)
			local flipX=tonumber(layer.flip_x)==1
			local x=startX
			R.color(tint,alpha)
			repeat
				local y=startY
				repeat
					g.draw(image,math.floor(x),math.floor(y),rotation,flipX and -scale or scale,scale)
					if not repeatY then break end
					y=y+h
				until y>camy+vh
				if not repeatX then break end
				x=x+w
			until x>camx+vw
			g.setColor(1,1,1,1)
			end
		end
	end
end

-- Foreground layers are authored in the background TXT using [layer] sections
-- with foreground=1. They are drawn over gameplay, not as a separate preset.
-- Foreground layers can be attached to any map edge.
function R.drawBackgroundFront(name,camx,camy,vw,vh,now,mapW,mapH)
	local b=R.backgrounds and R.backgrounds[name]
	if not b then return end

	local g=love.graphics

	for _,l in ipairs(b.sections or {}) do
		if tonumber(l.foreground)==1 and l.image and l.image~="" then
			local img=R.image(assetPath("assets/backgrounds",l.image))
			local iw,ih=img:getDimensions()

			local scale=tonumber(l.scale) or 1
			local w,h=iw*scale,ih*scale

			local sx,sy=tonumber(l.speed) or 1,tonumber(l.speed_y) or 1
			local ox=tonumber(l.offset_x) or 0
			local oy=tonumber(l.offset_y) or 0

			local side=tostring(l.snap or ""):lower()
			if side=="top" then side="up" end
			if side=="bottom" then side="down" end

			-- Preserve the original parallax calculations.
			local x=camx-(
				(camx*sx+(now or 0)*(tonumber(l.drift) or 0))
				%math.max(1,w)
			)

			local y=camy-camy*sy+(tonumber(l.y) or 0)

			-- Snap only the requested coordinate.
			if side=="left" then
				x=ox
			elseif side=="right" and mapW then
				x=mapW-w+ox
			else
				x=x+ox
			end

			if side=="up" then
				y=(tonumber(l.y) or 0)+oy
			elseif side=="down" and mapH then
				y=mapH-h+(tonumber(l.y) or 0)+oy
			else
				y=y+oy
			end

			R.color(l.tint,l.alpha)

			while x<camx+vw do
				g.draw(
					img,
					math.floor(x),
					math.floor(y),
					math.rad(tonumber(l.rotation) or 0),
					scale,
					scale
				)
				x=x+w

				-- Edge-attached foreground images should only draw once.
				if side=="left" or (side=="right" and mapW) then
					break
				end
			end

			g.setColor(1,1,1,1)
		end
	end
end

local audioFormats={ogg=true,mp3=true,wav=true,flac=true}
local ambientFormats={ogg=true,mp3=true,wav=true,flac=true,spc=true,mid=true,midi=true}

function R.load()
	R.paths=nil
	R.tiles,R.tileList,R.npcs,R.npcList,R.images={},{},{},{},{}
	R.materials,R.backgrounds,R.forms,R.states,R.particles,R.waters,R.gameplay={},{},{},{},{},{},{}
	R.weather,R.parallax,R.playerSounds,R.soundAliases,R.postprocessing={},{},{},{},{}
	R.physics,R.water,R.player={},{},{sections={}}
	R.playerSounds={}
	R.death={}
	R.sfx,R.music={},{}
	R.sfxLower,R.musicLower={},{}
	R.sfxByFile,R.sfxStemPath,R.extraSfx,R.missingSfx={},{},{},{}
	R.sfxFiles={}
	R.lighting={}
	local txt={txt=true}
	local valuesPath=R.path("values","assets/settings/values.txt")
	local eventsPath=R.path("events","assets/settings/events.txt")
	R.values=love.filesystem.getInfo(valuesPath) and R.parse(valuesPath) or {}
	R.events=love.filesystem.getInfo(eventsPath) and R.parse(eventsPath) or {}
	local lightingPath=R.path("lighting","assets/lighting.txt")
	if love.filesystem.getInfo(lightingPath) then
		local ok,lt=pcall(R.parse,lightingPath)
		if ok and type(lt)=="table" then R.lighting=lt end
	end

	for _,stream in pairs(R.ambientStreams or {}) do
		stream.source:stop()
	end
	R.ambientStreams={}

	for _,f in ipairs(files("assets/materials",txt)) do
		R.materials[f[1]]=R.parse(f[2])
	end

	for _,f in ipairs(files("assets/backgrounds",txt)) do
		R.backgrounds[f[1]]=R.parse(f[2])
	end

	for _,f in ipairs(files("assets/tilesets",txt)) do
		local set=R.parse(f[2])
		if set.image and set.image~="" then
			local ok,img=pcall(R.image,assetPath("assets/tilesets",set.image))
			if ok and img then
				for _,t in ipairs(set.sections or {}) do
					local size=tonumber(set.tile) or 16
					local timg=img
					if t.image and t.image~="" then
						local tok,tim=pcall(R.image,assetPath("assets/tilesets",t.image))
						if tok and tim then timg=tim end
					end
					t.set,t.id=f[1],f[1]..":"..t.id
					frames(t,timg,tonumber(t.frame_w) or size,tonumber(t.frame_h) or size)
					for k,v in pairs(R.materials[t.material or "nonsolid"] or {}) do
						if t[k]==nil and k~="id" then t[k]=v end
					end
					R.tiles[t.id]=t
					table.insert(R.tileList,t.id)
				end
			else
				print("tileset: "..f[1]..": image not found: "..tostring(set.image))
			end
		end
	end

	for _,f in ipairs(files("assets/parallax",txt)) do
		R.parallax[f[1]]=R.parse(f[2])
	end

	for _,f in ipairs(files("assets/postprocessing",txt)) do
		R.postprocessing[f[1]]=R.parse(f[2])
	end

	for _,f in ipairs(files("assets/weather",txt)) do
		local profile=R.parse(f[2])
		if profile.image and profile.image~="" then
			local imageName=assetPath("assets/weather",profile.image)
			local ok,img=pcall(R.image,imageName)
			if ok then
				local w,h=img:getDimensions()
				local fw,fh=tonumber(profile.frame_w) or w,tonumber(profile.frame_h) or h
				local count=math.max(1,math.floor(tonumber(profile.frames) or 1))
				profile.img,profile.quads=img,{}
				for i=0,count-1 do
					if (i+1)*fw<=w and fh<=h then
						profile.quads[#profile.quads+1]=love.graphics.newQuad(i*fw,0,fw,fh,w,h)
					end
				end
				profile.fw,profile.fh=fw,fh
			end
		end
		R.weather[f[1]]=profile
	end

	local soundConfigPath=R.path("sound_config","assets/sounds/config.txt")
	if love.filesystem.getInfo(soundConfigPath) then
		local soundConfig=R.parse(soundConfigPath)
		for _,sec in ipairs(soundConfig.sections or {}) do
			if sec.id=="aliases" then
				for k,v in pairs(sec) do
					if k~="id" then R.soundAliases[k]=tostring(v) end
				end
			end
		end
	end

	for _,f in ipairs(files("assets/npcs",txt)) do
		local d=R.parse(f[2])
		d.id=f[1]

		local imagePath
		if d.image_path and d.image_path~="" then
			imagePath=assetPath("assets/npcs",d.image_path)
		elseif d.image then
			imagePath=assetPath("assets/npcs",d.image)
		end

		if d.image and (not imagePath or not love.filesystem.getInfo(imagePath)) then
			print("npc: "..d.id..": image not found: "..tostring(d.image))
		elseif d.image and imagePath then
			-- image_path lets an NPC reuse an existing sprite outside assets/npcs.
			local ok,img=pcall(R.image,imagePath)
			if ok and img then
				frames(d,img,tonumber(d.frame_w) or 16,tonumber(d.frame_h) or 16)

				if d.shell_image and d.shell_image~="" then
					local sok,simg=pcall(R.image,assetPath("assets/npcs",d.shell_image))
					if sok then d.shell=simg end
				end

				if d.ai=="flop" then
					d.stateSprites={}
					for _,state in ipairs({"idle","near","jump","ground","recover"}) do
						d.stateSprites[state]=flopSprite(d,state)
					end
				elseif d.ai=="swoop" then
					d.stateSprites={}
					for _,state in ipairs({"perch","dive","return"}) do
						d.stateSprites[state]=flopSprite(d,state)
					end
				end

				R.npcs[d.id]=d
				table.insert(R.npcList,d.id)
			end
		end
	end

	-- Water effects are data-driven per file. default.txt supplies global defaults;
	-- any other file is addressable by a tile's wave_set property.
	for _,f in ipairs(files("assets/water",txt)) do
		R.waters[f[1]]=R.parse(f[2])
	end

	local waterDefaultPath=R.path("water_default","assets/water/default.txt")
	if waterDefaultPath~="assets/water/default.txt" and love.filesystem.getInfo(waterDefaultPath) then
		R.waters.default=R.parse(waterDefaultPath)
	end

	if next(R.waters)==nil and love.filesystem.getInfo("assets/water.txt") then
		R.waters.default=R.parse("assets/water.txt")
	end

	R.water=R.waters.default or (function()
		for _,name in ipairs((function()
			local a={}
			for n in pairs(R.waters) do a[#a+1]=n end
			table.sort(a)
			return a
		end)()) do
			return R.waters[name]
		end
		return {}
	end)()

	for _,f in ipairs(files("assets/particles",txt)) do
		R.particles[f[1]]=R.parse(f[2])
	end

	for _,f in ipairs(files("assets/gameplay",txt)) do
		R.gameplay[f[1]]=R.parse(f[2])
	end

	-- Scan all player definitions in the folder. The master definition comes from
	-- [files] player_master in assets/config.txt; other files may add forms/states.
	local masterPath=R.path("player_master","assets/player/mario.txt"):gsub("\\","/")
	local masterStem=masterPath:match("([^/]+)%.txt$") or "mario"
	R.masterPlayer=masterStem
	local playerFiles=files("assets/player",txt)
	local masterListed=false
	for i,f in ipairs(playerFiles) do
		if f[1]==masterStem then
			if love.filesystem.getInfo(masterPath) then playerFiles[i]={masterStem,masterPath} end
			masterListed=true
			break
		end
	end
	if not masterListed and love.filesystem.getInfo(masterPath) then
		table.insert(playerFiles,{masterStem,masterPath})
	end
	table.sort(playerFiles,function(a,b)
		if a[1]==masterStem then return b[1]~=masterStem
		elseif b[1]==masterStem then return false
		end
		return a[1]<b[1]
	end)

	R.player=nil
	for _,f in ipairs(playerFiles) do
		if f[1]==masterStem and love.filesystem.getInfo(f[2]) then
			R.player=R.parse(f[2])
			break
		end
	end
	if not R.player then
		for _,f in ipairs(playerFiles) do
			if love.filesystem.getInfo(f[2]) then R.player=R.parse(f[2]); break end
		end
	end
	R.player=R.player or {sections={}}

	for _,f in ipairs(playerFiles) do
		local pl=love.filesystem.getInfo(f[2]) and R.parse(f[2]) or nil

		for _,sec in ipairs((pl and pl.sections) or {}) do
			if sec.id:match("^state_") then
				-- Movement and gameplay state effects remain here.
				R.states[sec.id:sub(7)]=sec

			elseif sec.id=="physics" then
				R.physics=sec

			elseif sec.id=="sounds" then
				R.playerSounds=sec

			elseif sec.id=="death" then
				-- Death rendering has its own profile, independent
				-- of the active power-up form and movement states.
				sec.image=sec.image or pl.death_image or pl.image or R.player.image or "player.png"
				R.death=sec

			else
				sec.image=sec.image or pl.image or R.player.image or "player.png"
				R.forms[sec.id]=sec
			end
		end
	end

	for _,f in ipairs(files("assets/sounds",audioFormats)) do
		local ok,src=pcall(love.audio.newSource,f[2],"static")
		if ok and src then
			R.sfx[f[1]]=src
			R.sfxLower[f[1]:lower()]=src
		end
	end
	for _,f in ipairs(files("assets/sounds",ambientFormats)) do
		local filename=f[2]:match("[^/]+$") or f[1]
		local ext=(filename:match("%.([^%.]+)$") or ""):lower()
		local isSynth=Music.extensions[ext] and true or false
		R.sfxByFile[filename:lower()]=f[2]
		R.sfxFiles[#R.sfxFiles+1]=filename
		local stemKey=f[1]:lower()
		local prev=R.sfxStemPath[stemKey]
		local prevSynth=prev and Music.extensions[(prev:match("%.([^%.]+)$") or ""):lower()]
		if not prev or (prevSynth and not isSynth) then
			R.sfxStemPath[stemKey]=f[2]
		end
	end
	table.sort(R.sfxFiles,function(a,b) return a:lower()<b:lower() end)

	-- ogg/mp3 (and wav/flac) keep priority for a plain name; any track can also
	-- be picked by its full file name, e.g. music=cave.spc
	for _,f in ipairs(files("assets/music",audioFormats)) do
		local filename=f[2]:match("[^/]+$") or (f[1]..".ogg")
		R.music[f[1]]=f[2]
		R.music[filename]=f[2]
		R.musicLower[f[1]:lower()]=f[2]
		R.musicLower[filename:lower()]=f[2]
	end
	local synth=files("assets/music",Music.extensions)
	table.sort(synth,function(a,b) return a[2]<b[2] end)
	for _,f in ipairs(synth) do
		local file=f[2]:match("[^/]+$")
		R.music[file]=f[2]
		R.musicLower[file:lower()]=f[2]
		if not R.music[f[1]] then R.music[f[1]]=f[2] end
		if not R.musicLower[f[1]:lower()] then R.musicLower[f[1]:lower()]=f[2] end
	end

	-- assets/music/config.txt (or [files] music_config): [aliases] name=file
	local musicConfigPath=R.path("music_config","assets/music/config.txt")
	if love.filesystem.getInfo(musicConfigPath) then
		for _,sec in ipairs(R.parse(musicConfigPath).sections or {}) do
			if sec.id=="aliases" then
				for k,v in pairs(sec) do
					if k~="id" then
						local sv=tostring(v)
						local p=R.music[sv] or R.musicLower[sv:lower()]
						if not p then
							local cand=assetPath("assets/music",sv)
							if love.filesystem.getInfo(cand) then p=cand end
						end
						if p then R.music[k]=p; R.musicLower[tostring(k):lower()]=p end
					end
				end
			end
		end
	end

	for _,fn in ipairs(R.reloadListeners) do pcall(fn) end

	return {
		tiles=#R.tileList,
		npcs=#R.npcList,
		materials=(function()
			local n=0
			for _ in pairs(R.materials) do n=n+1 end
			return n
		end)(),
		backgrounds=(function()
			local n=0
			for _ in pairs(R.backgrounds) do n=n+1 end
			return n
		end)()
	}
end

function R.color(s,a)
	local r,g,b=tostring(s or "255,255,255"):match("(%d+)%D+(%d+)%D+(%d+)")
	if not r then r,g,b=255,255,255 end
	love.graphics.setColor(r/255,g/255,b/255,a or 1)
end

function R.draw(d,x,y,t,flip,sz,squash)
	sz=sz or 1
	if d.tint or d.alpha then R.color(d.tint,d.alpha) end
	local q=d.quads[math.floor((t or 0)*(d.fps or 6))%#d.quads+1]
	love.graphics.draw(d.img,q,math.floor(x)+(flip and d.fw*sz or 0),math.floor(y),0,flip and -sz or sz,sz*(squash or 1))
	if d.tint or d.alpha then love.graphics.setColor(1,1,1) end
end

-- Each layer scrolls at its own fraction of the camera speed.
-- Background layers with parallax, offsets and map-edge snapping.
function R.background(name,camx,camy,vw,vh,zoom,top,snapTo,mapW,mapH)
	local g,b=love.graphics,R.backgrounds[name] or {}
	local r,gr,bl=tostring(b.color or "0,0,0"):match("(%d+)%D+(%d+)%D+(%d+)")
	if not r then r,gr,bl=0,0,0 end
	g.clear(r/255,gr/255,bl/255)
	g.push()
	g.translate(0,top or 0)
	g.scale(zoom or 1)

	local k=snapTo or zoom or 1
	local function snap(v)
		return math.floor(v*k+0.5)/k
	end

	for _,l in ipairs(b.sections or {}) do
		if l.image and l.image~="" then
		local iok,i=pcall(R.image,assetPath("assets/backgrounds",l.image))
		if iok and i then
		local iw,ih=i:getDimensions()
		local sz=l.scale or 1
		local w,h=math.max(1,math.floor(iw*sz+0.5)),ih*sz

		local ox=tonumber(l.offset_x) or 0
		local oy=tonumber(l.offset_y) or 0

		local side=tostring(l.snap or ""):lower()
		if side=="top" then side="up" end
		if side=="bottom" then side="down" end

		R.color(l.tint,l.alpha)

		-- Original horizontal parallax calculation.
		local x=-snap(
			(camx*(l.speed or 0.5)+love.timer.getTime()*(l.drift or 0))%w
		)

		-- Original vertical parallax calculation.
		local y=snap(
			(l.y or 0)-camy*(l.speed_y or 0)
			+(ih>=240 and math.max(0,vh-240) or 0)
		)

		-- Apply edge snapping without changing camera calculations.
		if side=="left" then
			x=-snap(camx)+ox
		elseif side=="right" and mapW then
			x=snap(mapW-w-camx)+ox
		else
			x=x+ox
		end

		if side=="up" then
			y=snap(-camy)+(tonumber(l.y) or 0)+oy
		elseif side=="down" and mapH then
			y=snap(mapH-h-camy)+(tonumber(l.y) or 0)+oy
		else
			y=y+oy
		end

		R.bottoms=R.bottoms or setmetatable({},{__mode="k"})
		R.bottoms[i]=R.bottoms[i] or g.newQuad(0,ih-1,iw,1,iw,ih)

		while x<vw do
			g.draw(i,x,y,0,w/iw,sz)

			if ih>=240 and y+h<vh then
				g.draw(i,R.bottoms[i],x,y+h,0,w/iw,vh-(y+h))
			end

			x=x+w
		end

		g.setColor(1,1,1)
		end
		end
	end

	g.pop()
end

-- Audio post-processing for trigger_soundfx zones. Filters and effects need
-- OpenAL EFX; without it only volume and pitch change.
function R.tune(src,base,kind)
	local z=R.zone
	local on=z and (z.target=="all" or z.target==(kind or "sfx"))
	src:setVolume(math.max(0,math.min(1,base*(on and z.volume or 1))))
	src:setPitch(on and math.max(0.1,math.min(4,z.pitch)) or 1)
	local key=on and z.key or ""
	R.tuned=R.tuned or setmetatable({},{__mode="k"})
	if (R.tuned[src] or "")==key then return end
	R.tuned[src]=key
	pcall(src.setFilter,src)
	pcall(src.setEffect,src,"zone",false)
	if not on then return end

	local k=math.max(0,math.min(1,z.strength))
	local filter={
		muffle={type="lowpass",volume=1,highgain=1-0.97*k},
		thin={type="highpass",volume=1,lowgain=1-0.97*k},
		radio={type="bandpass",volume=1,lowgain=1-0.9*k,highgain=1-0.9*k}
	}
	local effect={
		echo={type="echo",delay=0.18,feedback=0.6*k},
		reverb={type="reverb",decaytime=0.5+3.5*k},
		distortion={type="distortion",edge=0.6*k,gain=0.5}
	}

	if filter[z.effect] then
		pcall(src.setFilter,src,filter[z.effect])
	elseif effect[z.effect] then
		pcall(love.audio.setEffect,"zone",effect[z.effect])
		pcall(src.setEffect,src,"zone")
	end
end

function R.setZone(z)
	local key=z and table.concat({z.effect,z.strength,z.pitch,z.volume,z.target},"|") or ""
	if key==(R.zoneKey or "") then return end
	R.zoneKey=key
	if z then z.key=key end
	R.zone=z
	if R.source then R.tune(R.source,R.vol.music,"music") end
	for _,s in pairs(R.sfx) do R.tune(s,R.vol.sfx) end
	for _,s in pairs(R.extraSfx or {}) do if s then R.tune(s,R.vol.sfx) end end
end

local function playStreamSound(path)
	local stream,err=Music.open(path)
	if not stream then
		print("sound: "..path..": "..tostring(err))
		return
	end
	R.sfxStreams=R.sfxStreams or {}
	R.tune(stream.source,R.vol.sfx,"sfx")
	stream:play()
	R.sfxStreams[#R.sfxStreams+1]={
		stream=stream,
		stopAt=love.timer.getTime()+(tonumber(R.values and R.values.spc_sound_seconds) or 2.5)
	}
end

local function resolveSoundPath(name)
	name=tostring(name or ""):gsub("\\","/")
	if name=="" then return nil end
	if name:match("^assets/") and love.filesystem.getInfo(name) then return name end
	local inFolder=assetPath("assets/sounds",name)
	if love.filesystem.getInfo(inFolder) then return inFolder end
	local filename=(name:match("[^/]+$") or name):lower()
	if R.sfxByFile and R.sfxByFile[filename] then return R.sfxByFile[filename] end
	if R.sfxStemPath and R.sfxStemPath[name:lower()] then return R.sfxStemPath[name:lower()] end
	local stem=filename:match("^(.+)%.[^%.]+$")
	if stem and R.sfxStemPath and R.sfxStemPath[stem] then return R.sfxStemPath[stem] end
	return nil
end

local function playSound(name)
	name=tostring(name or "")
	if name=="none" or name=="" then return end
	name=name:gsub("\\","/")

	local sound=R.sfx[name] or (R.sfxLower and R.sfxLower[name:lower()])
	if sound then
		sound:stop()
		R.tune(sound,R.vol.sfx)
		sound:play()
		return
	end

	local path=resolveSoundPath(name)
	if path then
		local ext=(path:match("%.([^%.]+)$") or ""):lower()
		if Music.extensions[ext] then
			playStreamSound(path)
			return
		end
		local extra=R.extraSfx and R.extraSfx[path]
		if extra==nil then
			local ok,src=pcall(love.audio.newSource,path,"static")
			extra=(ok and src) and src or false
			if R.extraSfx then R.extraSfx[path]=extra end
		end
		if extra then
			extra:stop()
			R.tune(extra,R.vol.sfx)
			extra:play()
			return
		end
	end

	local stem=name:match("^(.+)%.[^%.]+$")
	if stem then sound=R.sfx[stem] or (R.sfxLower and R.sfxLower[stem:lower()]) end
	if sound then
		sound:stop()
		R.tune(sound,R.vol.sfx)
		sound:play()
	elseif R.missingSfx and not R.missingSfx[name] then
		R.missingSfx[name]=true
		print("sound: not found: "..name)
	end
end

function R.play(n)
	local key=tostring(n or "")
	local mapped=R.playerSounds and R.playerSounds[key]
	if mapped==nil then mapped=R.soundAliases and R.soundAliases[key] end
	playSound(mapped or key)
end

function R.playNPC(n)
	local key=tostring(n or "")
	local mapped=R.soundAliases and R.soundAliases[key]
	playSound(mapped or key)
end

function R.ambientSource(name)
	name=tostring(name or "")
	if name=="" or name=="none" then return end

	-- Preserve the existing sound aliases.
	local mapped=R.soundAliases and R.soundAliases[name]
	if mapped and mapped~="" then name=mapped end

	-- Reuse sounds that were already loaded.
	local cached=R.sfx[name] or (R.sfxLower and R.sfxLower[name:lower()])
	if cached then
		return cached:clone()
	end

	-- Accept a full asset path or a filename inside assets/sounds.
	local path=name
	if not love.filesystem.getInfo(path) then
		path=assetPath("assets/sounds",name)
	end

	-- Match filenames without regard to case, including Wind.spc vs wind.spc.
	if not love.filesystem.getInfo(path) then
		local wanted=name:match("[^/\\]+$")
		wanted=wanted and wanted:lower()
		if R.sfxByFile and wanted and R.sfxByFile[wanted] then
			path=R.sfxByFile[wanted]
		else
			for _,f in ipairs(files("assets/sounds",ambientFormats)) do
				local filename=f[2]:match("[^/]+$")
				if filename and filename:lower()==wanted then
					path=f[2]
					break
				end
			end
		end
	end

	if not love.filesystem.getInfo(path) then
		print("ambient: sound file not found: "..name)
		return
	end

	local ext=path:match("%.([^%.]+)$")
	ext=ext and ext:lower() or ""

	-- SPC and MIDI need the queueable streaming player.
	if Music.extensions[ext] then
		local stream,err=Music.open(path)
		if not stream then
			print("ambient: "..path..": "..tostring(err))
			return
		end
		return stream.source,stream
	end

	local ok,source=pcall(love.audio.newSource,path,"static")
	if not ok then
		print("ambient: "..path..": "..tostring(source))
		return
	end

	return source
end

function R.song(n)
	if R.current==n and (R.source or n==nil) then return end
	if R.source then
		R.source:stop()
		R.source=nil
	end
	R.stream=nil
	R.current=n
	local path=n~=nil and (R.music[n] or (R.musicLower and R.musicLower[tostring(n):lower()])) or nil
	if not path and n~=nil then
		local cand=assetPath("assets/music",tostring(n))
		if love.filesystem.getInfo(cand) then path=cand end
	end
	if not path then R.current=nil; return end
	local ext=(path:match("%.([^%.]+)$") or ""):lower()
	if Music.extensions[ext] then
		local stream,err=Music.open(path)
		if not stream then print("music: "..path..": "..tostring(err)); R.current=nil; return end
		R.stream,R.source=stream,stream.source
		R.tune(R.source,R.vol.music,"music")
		stream:play()
	else
		local ok,src=pcall(love.audio.newSource,path,"stream")
		if not ok or not src then R.current=nil; return end
		R.source=src
		R.source:setLooping(true)
		R.tune(R.source,R.vol.music,"music")
		R.source:play()
	end
end

-- MIDI and SPC are generated on the fly and need feeding every frame
function R.updateMusic()
	if R.stream then
		R.stream:update()
	end

	local now=love.timer.getTime()

	for i=#(R.sfxStreams or {}),1,-1 do
		local item=R.sfxStreams[i]

		if now>=item.stopAt then
			item.stream.source:stop()
			table.remove(R.sfxStreams,i)
		else
			item.stream:update()
		end
	end
end

return R