-- lights, weather, water waves and screen shake (shared by the game and the editor preview)
local R=require("src.res")
local F={shakes={}}
local T=16
local floor,min,max,sin,cos,rad,pi=math.floor,math.min,math.max,math.sin,math.cos,math.rad,math.pi
local function rgb(s,d)
	local r,g,b=tostring(s or d or "255,255,255"):match("(%d+)%D+(%d+)%D+(%d+)")
	if not r then return 1,1,1 end
	return r/255,g/255,b/255
end
F.rgb=rgb

-------------------------------------------------------------------- SHAKE
function F.shake(amp,freq,dur)
	table.insert(F.shakes,{amp=tonumber(amp) or 4,freq=tonumber(freq) or 30,dur=tonumber(dur) or 0.5,t=0})
end
function F.shakeReset() F.shakes={} end
function F.shakeUpdate(dt)
	for i=#F.shakes,1,-1 do
		local s=F.shakes[i]
		s.t=s.t+dt
		if s.t>=s.dur then table.remove(F.shakes,i) end
	end
end
function F.shakeOffset()
	local x,y=0,0
	for _,s in ipairs(F.shakes) do
		local a=s.amp*(1-s.t/s.dur)
		x=x+sin(s.t*s.freq*2*pi)*a*0.6
		y=y+cos(s.t*s.freq*2*pi*1.31)*a
	end
	return floor(x+0.5),floor(y+0.5)
end

------------------------------------------------------------------ WEATHER
local function weatherProfile(get)
	local name=tostring(get("type") or "rain")
	return (R.weather and R.weather[name]) or (R.weather and R.weather.rain) or {}
end
local function option(get,k)
	local v=get(k)
	if v==nil or v=="" then v=weatherProfile(get)[k] end
	return tonumber(v) or v
end
local rnd=love.math.random
-- box: {x,y,w,h} in pixels; st keeps the particles; get(name) reads an option
function F.weather(box,st,get,dt,solid)
	local n=min(600,floor(box.w*box.h/10000*(tonumber(option(get,"density")) or 4)+0.5))
	local p=st.parts
	if not p or #p~=n or st.px~=box.x or st.py~=box.y then
		p={}
		for i=1,n do p[i]={x=box.x+rnd()*box.w,y=box.y+rnd()*box.h,k=0.7+rnd()*0.6,ph=rnd()*6.3} end
		st.parts,st.px,st.py=p,box.x,box.y
	end
	local a=rad(tonumber(option(get,"angle")) or 90)
	local v=tonumber(option(get,"speed")) or 60
	local dx,dy=cos(a)*v,sin(a)*v
	local sway=tonumber(option(get,"sway")) or 0
	local collide=tonumber(get("collide"))==1
	st.wt=(st.wt or 0)+dt
	for _,q in ipairs(p) do
		-- sway pushes sideways relative to the travel direction
		local s=sin(st.wt*2+q.ph)*sway
		q.x=box.x+(q.x+(dx*q.k-sin(a)*s)*dt-box.x)%box.w
		q.y=box.y+(q.y+(dy*q.k+cos(a)*s)*dt-box.y)%box.h
		if collide and solid and solid(floor(q.x/T),floor(q.y/T)) then
			-- restart on the upstream edge of the box
			if math.abs(dy)>=math.abs(dx) then q.y=dy>=0 and box.y or box.y+box.h-1; q.x=box.x+rnd()*box.w
			else q.x=dx>=0 and box.x or box.x+box.w-1; q.y=box.y+rnd()*box.h end
		end
	end
end
function F.weatherDraw(st,get,solid)
	if not st.parts then return end
	local g=love.graphics
	local profile=weatherProfile(get)
	local r,gr,b=rgb(option(get,"color"))
	local size=tonumber(option(get,"size")) or 1
	local len=tonumber(option(get,"length")) or 0
	local a=rad(tonumber(option(get,"angle")) or 90)
	local rotation=rad(tonumber(option(get,"rotation")) or tonumber(profile.rotation) or 0)
	local tile=R.tiles[get("tile") or ""]
	local hide=tonumber(get("collide"))==1
	local sprite=profile.img
	local scale=tonumber(option(get,"sprite_scale")) or 1
	local fps=tonumber(option(get,"fps")) or tonumber(profile.fps) or 6
	local shape=tostring(option(get,"shape") or "auto")
	g.setColor(r,gr,b,tonumber(option(get,"alpha")) or 1)
	g.setLineWidth(size)
	for _,q in ipairs(st.parts) do
		if not (hide and solid and solid(floor(q.x/T),floor(q.y/T))) then
			if sprite and profile.quads and #profile.quads>0 then
				local frame=floor((st.wt or 0)*fps+q.ph*0.15)%#profile.quads+1
				local quad=profile.quads[frame]
				local fw,fh=profile.fw or 8,profile.fh or 8
				g.draw(sprite,quad,q.x,q.y,rotation,scale,scale,fw/2,fh/2)
			elseif tile then
				g.draw(tile.img,tile.quads[1],floor(q.x),floor(q.y),rotation,size/8,size/8,8,8)
			elseif shape=="circle" then
				g.circle("fill",q.x,q.y,max(1,size/2))
			elseif len>0 or shape=="line" then
				g.line(q.x,q.y,q.x-cos(a)*max(1,len)*q.k,q.y-sin(a)*max(1,len)*q.k)
			else
				g.rectangle("fill",floor(q.x),floor(q.y),size,size)
			end
		end
	end
	g.setLineWidth(1)
	g.setColor(1,1,1)
end

------------------------------------------------------------------- WATER
local waterShader,mesh
local function waterSetup()
	if waterShader then return end
	waterShader=love.graphics.newShader([[
		varying vec2 cell;
		#ifdef VERTEX
		extern vec2 origin;
		extern vec2 dir;
		extern number amp;
		extern number wavelength;
		extern number phase;
		extern number pixelated;
		vec4 position(mat4 mvp, vec4 v){
			cell = VertexTexCoord.xy;
			float along = dot(origin+v.xy, dir);
			float w = sin((along-phase)*6.28318/wavelength)*0.75 + sin((along*1.9+phase*0.6)*6.28318/wavelength)*0.25;
			float d = w*amp*(1.0-VertexTexCoord.y);
			if (pixelated > 0.5) d = floor(d+0.5);
			v.y += d;
			return mvp*v;
		}
		#endif
		#ifdef PIXEL
		extern vec4 rect;
		extern vec2 flow;
		extern number row;
		extern number clock;
		extern number distort;
		extern number foam;
		extern vec4 foamColor;
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc){
			vec2 p = cell;
			p.x += sin((row+cell.y*16.0)*0.4+clock*3.0)*distort/16.0;
			p = fract(p + flow);
			p = clamp(p, vec2(0.03), vec2(0.97));
			vec4 c = Texel(tex, rect.xy + p*rect.zw);
			if (cell.y*16.0 < foam && c.a > 0.0) c.rgb = mix(c.rgb, foamColor.rgb, foamColor.a);
			return c*color;
		}
		#endif
	]])
	local v,N={},16
	for i=0,N do
		local u=i/N
		v[#v+1]={u*T,0,u,0}
		v[#v+1]={u*T,T,u,1}
	end
	mesh=love.graphics.newMesh(v,"strip","static")
end
-- settings come from assets/water/*.txt: default.txt supplies defaults; [tileset:tile] overrides a tile
local function waterOption(t,k,d)
	local set=t.wave_set or t.water_set or "default"
	local w=(R.waters and R.waters[set]) or R.water or {}
	if t.wcache==nil or t.wcacheSet~=set then
		t.wcache,t.wcacheSet={},set
		for _,s in ipairs(w.sections or {}) do if s.id==t.id then t.wcache=s end end
	end
	local v=t.wcache[k]
	if v==nil then v=t["wave_"..k] end
	if v==nil then v=w[k] end
	if v==nil then v=d end
	return v
end
-- returns false when the tile should be drawn the normal way
function F.water(t,x,y,surface,now)
	if waterOption(t,"enabled",1)==0 then return false end
	if not surface and waterOption(t,"apply","surface")~="all" then return false end
	waterSetup()
	local g=love.graphics
	local q=t.quads[floor(now*(t.fps or 6))%#t.quads+1]
	local qx,qy,qw,qh=q:getViewport()
	local iw,ih=t.img:getDimensions()
	local a=rad(waterOption(t,"direction",0))
	local speed,flow=waterOption(t,"speed",24),waterOption(t,"flow",6)
	local function send(n,v) if waterShader:hasUniform(n) then waterShader:send(n,v) end end
	g.setShader(waterShader)
	send("rect",{qx/iw,qy/ih,qw/iw,qh/ih})
	send("origin",{x,y})
	send("row",y%4096)
	send("dir",{cos(a),sin(a)})
	send("amp",surface and waterOption(t,"intensity",2) or 0)
	send("wavelength",max(1,waterOption(t,"wavelength",48)))
	send("phase",now*speed)
	send("pixelated",waterOption(t,"pixelated",1))
	send("flow",{(-cos(a)*flow*now/T)%1,(-sin(a)*flow*now/T)%1})
	send("clock",now%1000)
	send("distort",waterOption(t,"distort",0.6))
	send("foam",surface and waterOption(t,"foam",2) or 0)
	local r,gr,b=rgb(waterOption(t,"foam_color","230,250,255"))
	send("foamColor",{r,gr,b,waterOption(t,"foam_alpha",0.7)})
	mesh:setTexture(t.img)
	local cr,cg,cb=rgb(waterOption(t,"tint",t.tint or "255,255,255"))
	g.setColor(cr,cg,cb,waterOption(t,"alpha",t.alpha or 1))
	g.draw(mesh,x,y)
	g.setShader(); g.setColor(1,1,1)
	return true
end
-- lighting lives in src/light.lua
local Light=require("src.light")
F.spotAngle,F.lightmap,F.applyLight=Light.spotAngle,Light.render,Light.apply
return F
