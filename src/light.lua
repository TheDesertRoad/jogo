-- pixel art lighting: low resolution light map, tile shadows traced on the GPU,
-- then posterised with ordered dithering. Settings: assets/lighting.txt
local R=require("src.res")
local L={}
local floor,min,max,cos,sin,rad,ceil=math.floor,math.min,math.max,math.cos,math.sin,math.rad,math.ceil
local T=16
local DEFAULT={enabled=1,pixel=2,bands=6,dither=0.35,shadows=1,sun_shadows=1,max_lights=32,object_lights=1}
function L.opt(k) return tonumber((R.lighting or {})[k]) or DEFAULT[k] end
local function rgb(s,d)
	local r,g,b=tostring(s or d):match("(%d+)%D+(%d+)%D+(%d+)")
	if not r then r,g,b=d:match("(%d+),(%d+),(%d+)") end
	return r/255,g/255,b/255
end
local COMMON=[[
extern Image occ;
extern vec2 occOrigin;
extern vec2 occSize;
extern vec2 origin;
extern number px;
float solidAt(vec2 w){
	vec2 uv = (w/16.0-occOrigin)/occSize;
	if (uv.x<0.0 || uv.y<0.0 || uv.x>=1.0 || uv.y>=1.0) return 0.0;
	return Texel(occ,uv).r;
}
]]
local lightShader,sunShader,bandShader,occData,occImage,map
local function setup()
	if lightShader then return end
	lightShader=love.graphics.newShader(COMMON..[[
extern vec2 pos;
extern number radius;
extern vec2 dir;
extern number cone;
extern number softness;
extern number shadows;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc){
	vec2 w = origin + sc*px;
	vec2 d = w-pos;
	float len = length(d);
	float a = clamp((1.0-len/radius)/softness,0.0,1.0);
	if (a <= 0.0) return vec4(0.0);
	a = a*a*(3.0-2.0*a);
	if (cone < 3.14 && len > 2.0) {
		float ang = acos(clamp(dot(d/len,dir),-1.0,1.0));
		a *= 1.0-smoothstep(cone*0.75,cone,ang);
	}
	if (shadows > 0.5 && a > 0.01) {
		vec2 stepv = -d/max(len,0.001)*4.0;
		vec2 q = w;
		float depth = 0.0;
		for (int i=0;i<48;i++){
			if (float(i)*4.0 >= len || depth >= 12.0) break;
			depth += solidAt(q)*4.0;
			q += stepv;
		}
		a *= 1.0-clamp((depth-6.0)/6.0,0.0,1.0);
	}
	return vec4(color.rgb*a*color.a,1.0);
}
]])
	sunShader=love.graphics.newShader(COMMON..[[
extern vec2 toSun;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc){
	vec2 q = origin + sc*px;
	float depth = 0.0;
	for (int i=0;i<72;i++){
		depth += solidAt(q)*4.0;
		if (depth >= 16.0) break;
		q += toSun*4.0;
	}
	float lit = 1.0-clamp((depth-8.0)/6.0,0.0,1.0);
	return vec4(color.rgb*lit,1.0);
}
]])
	bandShader=love.graphics.newShader([[
extern vec2 size;
extern number bands;
extern number dither;
float b2(vec2 a){ a=floor(a); return fract(a.x*0.5+a.y*a.y*0.75); }
float b4(vec2 a){ return b2(a*0.5)*0.25+b2(a); }
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc){
	vec3 c = Texel(tex,uv).rgb;
	float n = 0.5 + (b4(uv*size)-0.47)*dither;
	return vec4(mix(floor(c*bands+n)/bands, vec3(1.0), step(vec3(0.93),c)),1.0);
}
]])
end
local function send(s,n,v) if s:hasUniform(n) then s:send(n,v) end end
function L.spotAngle(get,now)
	local a=tonumber(get("angle")) or 90
	local sweep=tonumber(get("sweep")) or 0
	if sweep~=0 then a=a+sin(now*(tonumber(get("sweep_speed")) or 1))*sweep end
	return rad(a)
end
-- lights: list of {x,y,get}. env: get function of the light_environment or nil
function L.render(lights,env,cx,cy,vw,vh,solid,player)
	if L.opt("enabled")~=1 or (not env and #lights==0) then return nil end
	setup()
	local g=love.graphics
	local px=max(1,floor(L.opt("pixel")))
	local ox,oy=floor(cx/px)*px,floor(cy/px)*px
	local mw,mh=ceil(vw/px)+2,ceil(vh/px)+2
	if not map or map:getWidth()~=mw or map:getHeight()~=mh then
		map=g.newCanvas(mw,mh); map:setFilter("nearest","nearest")
	end
	local shadows=L.opt("shadows")==1 and not (env and tonumber(env("shadows"))==0)
	-- which tiles block light around the view
	local tx0,ty0=floor(cx/T)-12,max(-2,floor(cy/T)-30)
	local cols,rows=ceil(vw/T)+24,ceil((cy+vh)/T)-ty0+6
	if not occData or occData:getWidth()~=cols or occData:getHeight()~=rows then
		occData=love.image.newImageData(cols,rows)
		occImage=g.newImage(occData); occImage:setFilter("nearest","nearest")
	end
	occData:mapPixel(function(x,y) local v=solid(tx0+x,ty0+y) and 1 or 0; return v,v,v,1 end)
	occImage:replacePixels(occData)
	local now=love.timer.getTime()
	local ar,ag,ab=0.35,0.35,0.4
	if env then
		local r,gr,b=rgb(env("color"),"60,60,90")
		local k=tonumber(env("brightness")) or 1
		ar,ag,ab=r*k,gr*k,b*k
	end
	local function common(s)
		send(s,"occ",occImage); send(s,"occOrigin",{tx0,ty0}); send(s,"occSize",{cols,rows})
		send(s,"origin",{ox,oy}); send(s,"px",px)
	end
	g.push("all")
	g.setCanvas(map); g.origin(); g.setScissor(); g.setShader(); g.clear(ar,ag,ab,1)
	g.setBlendMode("add")
	local sun=env and tonumber(env("sun_brightness")) or 0
	if sun>0 then
		local r,gr,b=rgb(env("sun_color"),"255,240,200")
		if shadows and L.opt("sun_shadows")==1 then
			local a=rad(max(20,min(160,tonumber(env("sun_angle")) or 90)))
			g.setShader(sunShader); common(sunShader)
			send(sunShader,"toSun",{-cos(a),-sin(a)})
		end
		g.setColor(r*sun,gr*sun,b*sun,1)
		g.rectangle("fill",0,0,mw,mh)
	end
	g.setShader(lightShader); common(lightShader)
	local list={}
	local lantern=env and tonumber(env("player_light")) or 0
	if player and lantern>0 then
		list[1]={x=player.x,y=player.y,get=function(k) return ({radius=lantern,color="255,235,190",brightness=0.9,shadows=0})[k] end}
	end
	for _,l in ipairs(lights) do
		local radius=tonumber(l.get("radius")) or 64
		if l.x+radius>cx and l.x-radius<cx+vw and l.y+radius>cy and l.y-radius<cy+vh then list[#list+1]=l end
	end
	local most=L.opt("max_lights")
	if #list>most then
		local mx,my=cx+vw/2,cy+vh/2
		table.sort(list,function(a,b) return (a.x-mx)^2+(a.y-my)^2<(b.x-mx)^2+(b.y-my)^2 end)
	end
	for i=1,min(#list,most) do
		local l=list[i]
		local get=l.get
		local radius=max(1,tonumber(get("radius")) or 64)
		local r,gr,b=rgb(get("color"),"255,210,140")
		local k=tonumber(get("brightness")) or 1
		local fl=tonumber(get("flicker")) or 0
		-- flicker in steps so it reads like a sprite animation
		if fl>0 then k=k*(1-fl*love.math.noise(floor(now*10)*0.7,l.x*0.13)) end
		local pulse=tonumber(get("pulse")) or 0
		if pulse>0 then k=k*(0.75+0.25*sin(now*pulse*2*math.pi)) end
		local spot=tonumber(get("spot"))==1
		local a=spot and L.spotAngle(get,now) or 0
		send(lightShader,"pos",{l.x,l.y}); send(lightShader,"radius",radius)
		send(lightShader,"dir",{cos(a),sin(a)})
		send(lightShader,"cone",spot and rad((tonumber(get("cone")) or 50)/2) or 4)
		send(lightShader,"softness",max(0.05,tonumber(get("soft")) or 0.8))
		send(lightShader,"shadows",(shadows and tonumber(get("shadows"))~=0) and 1 or 0)
		g.setColor(r,gr,b,k)
		local x0,y0=floor((l.x-radius-ox)/px),floor((l.y-radius-oy)/px)
		local s=ceil(radius*2/px)+2
		g.rectangle("fill",x0,y0,s,s)
	end
	g.pop()
	return {canvas=map,x=ox,y=oy,px=px}
end
-- multiply the banded light map over the world (call inside the camera transform)
function L.apply(m)
	if not m then return end
	local g=love.graphics
	g.push("all")
	g.setShader(bandShader)
	send(bandShader,"size",{m.canvas:getWidth(),m.canvas:getHeight()})
	send(bandShader,"bands",max(2,L.opt("bands")))
	send(bandShader,"dither",L.opt("dither"))
	g.setBlendMode("multiply","premultiplied")
	g.setColor(1,1,1)
	g.draw(m.canvas,m.x,m.y,0,m.px,m.px)
	g.pop()
end
-- lights given off by objects: any txt or placed object with light_radius=
function L.emitter(list,x,y,get)
	local radius=tonumber(get("light_radius"))
	if not radius or radius<=0 or L.opt("object_lights")~=1 then return end
	list[#list+1]={x=x,y=y,get=function(k)
		if k=="radius" then return radius
		elseif k=="color" then return get("light_color") or "255,200,120"
		elseif k=="brightness" then return get("light_brightness") or 0.9
		elseif k=="flicker" then return get("light_flicker") or 0
		elseif k=="shadows" then return get("light_shadows") or 0
		elseif k=="spot" then return get("light_spot") or get("spot") or 0
		elseif k=="angle" then return get("light_angle") or get("angle") or 90
		elseif k=="cone" then return get("light_cone") or get("cone") or 50
		elseif k=="sweep" then return get("light_sweep") or get("sweep") or 0
		elseif k=="sweep_speed" then return get("light_sweep_speed") or get("sweep_speed") or 1
		elseif k=="soft" then return get("light_soft") or get("soft") or 0.8
		elseif k=="pulse" then return get("light_pulse") or get("pulse") or 0 end
		return nil
	end}
end
-- tiles with light_radius in their tileset or material (lava, lamps)
function L.tiles(list,cx,cy,vw,vh,tileAt)
	if L.opt("object_lights")~=1 then return end
	for ty=floor(cy/T)-2,floor((cy+vh)/T)+2 do
		for tx=floor(cx/T)-3,floor((cx+vw)/T)+3 do
			local t=tileAt(tx,ty)
			-- pools glow from every third surface tile
			if t and t.light_radius and (t.liquid~=1 or tx%3==0 and tileAt(tx,ty-1)~=t) then
				L.emitter(list,tx*T+8,ty*T+8,function(k) return t[k] end)
			end
		end
	end
end
return L
