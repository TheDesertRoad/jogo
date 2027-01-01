-- water, lava and poison bodies with a springy surface and an adjustable level
local V={}
local T=16
local floor,max,min,sin=math.floor,math.max,math.min,math.sin
local COL={water={0.25,0.55,0.95,0.55},lava={0.95,0.35,0.1,0.92},poison={0.6,0.25,0.75,0.75}}
local function init(e,prop)
	if e.p_off then return end
	local start=tonumber(prop(e,"start_level"))
	e.bottom,e.cur=e.y+e.h,start and start*T or e.h
	e.level,e.clock=e.level or e.cur,0
	e.p_off,e.p_vel={},{}
	for i=1,floor(e.w/4)+1 do e.p_off[i],e.p_vel[i]=0,0 end
end
function V.surface(e,x)
	local i=max(1,min(#e.p_off,floor((x-e.x)/4)+1))
	return e.y+e.p_off[i]+sin(x*0.09+e.clock*2.4)*e.amp
end
local function splash(e,x,force)
	local i=floor((x-e.x)/4)+1
	for k=i-1,i+1 do
		if e.p_vel[k] then e.p_vel[k]=e.p_vel[k]+force end
	end
end
-- returns true when the box is under the surface; also makes a splash when it crosses
function V.touch(e,o,onSplash)
	local cx=o.x+o.w/2
	if cx<e.x or cx>e.x+e.w or o.y>e.bottom then return false end
	e.seen=e.seen or setmetatable({},{__mode="k"})
	-- hysteresis: waves must not flip a swimmer in and out every frame
	local under=o.y+o.h*0.6>V.surface(e,cx)+(e.seen[o] and -3 or 2)
	if e.seen[o]~=nil and e.seen[o]~=under then
		splash(e,cx,max(-90,min(90,(o.vy or 0)*0.35)))
		if onSplash then onSplash(cx,V.surface(e,cx)) end
	end
	e.seen[o]=under
	return under
end
function V.update(e,dt,prop)
	init(e,prop)
	e.clock=e.clock+dt
	e.amp=tonumber(prop(e,"waves")) or 2
	local step=(tonumber(prop(e,"rise")) or 32)*dt
	e.cur=e.cur+max(-step,min(step,e.level-e.cur))
	local tide=(tonumber(prop(e,"tide")) or 0)*T
	local period=max(0.5,tonumber(prop(e,"period")) or 6)
	e.h=max(0,e.cur+sin(e.clock*2*math.pi/period)*tide)
	e.y=e.bottom-e.h
	local p,v=e.p_off,e.p_vel
	for i=1,#p do
		local near=((p[i-1] or p[i])+(p[i+1] or p[i]))/2-p[i]
		v[i]=(v[i]+(near*260-p[i]*22)*dt)*(1-min(1,1.6*dt))
	end
	for i=1,#p do p[i]=p[i]+v[i]*dt end
end
local slices=setmetatable({},{__mode="k"})
local function slice(tile,sx,h)
	slices[tile]=slices[tile] or {}
	local key=sx*32+h
	if not slices[tile][key] then
		local x,y=tile.quads[1]:getViewport()
		slices[tile][key]=love.graphics.newQuad(x+sx,y,2,h,tile.img:getDimensions())
	end
	return slices[tile][key]
end
function V.draw(g,e,kind,camx,vw,tile,color,alpha)
	if not e.p_off or e.h<=0 then return end
	local c=COL[kind] or COL.water
	local r,gr,b=tostring(color or ""):match("(%d+)%D+(%d+)%D+(%d+)")
	if r then c={r/255,gr/255,b/255,c[4]} end
	if alpha then c={c[1],c[2],c[3],alpha} end
	local first=max(0,floor((camx-e.x)/2)*2)
	for dx=first,min(e.w-1,camx+vw-e.x+2),2 do
		local x=e.x+dx
		local top=floor(V.surface(e,x))
		if tile then
			g.setColor(r and c[1] or 1,r and c[2] or 1,r and c[3] or 1,alpha or (kind=="water" and 0.7 or 1))
			for y=top,floor(e.bottom)-1,16 do g.draw(tile.img,slice(tile,dx%16,min(16,floor(e.bottom)-y)),x,y) end
		else g.setColor(c[1],c[2],c[3],c[4]); g.rectangle("fill",x,top,min(2,e.w-dx),e.bottom-top) end
		g.setColor(min(1,c[1]+0.45),min(1,c[2]+0.4),min(1,c[3]+0.2),0.9); g.rectangle("fill",x,top,min(2,e.w-dx),2)
	end
	g.setColor(1,1,1)
end
return V
