
-- particles described by assets/particles/*.txt
local R=require("src.res")
local P={}
local floor,min,max=math.floor,math.min,math.max
local rnd=love.math.random

local function jitter(v)
	v=tonumber(v) or 0
	return (rnd()*2-1)*v
end

local function rgb(s)
	local r,g,b=tostring(s or "255,255,255"):match("(%d+)%D+(%d+)%D+(%d+)")
	if not r then return 1,1,1 end
	return r/255,g/255,b/255
end

function P.spawn(list,name,x,y,w,h)
	local d=R.particles[name]
	if not d or #list>800 then return end

	local n=tonumber(d.count) or 1

	for i=1,n do
		local side=n>1 and (i%2*2-1)*(1+floor((i-1)/2)*0.5) or 0
		local life=max(0.05,(tonumber(d.life) or 0.5)+jitter(d.life_random))
		local vx,vy

		if tonumber(d.radial)==1 then
			local angle=rnd()*math.pi*2
			local speed=max(0,(tonumber(d.speed) or 80)+jitter(d.speed_random))
			vx=math.cos(angle)*speed+(tonumber(d.vx) or 0)+jitter(d.vx_random)
			vy=math.sin(angle)*speed+(tonumber(d.vy) or 0)+jitter(d.vy_random)
		else
			vx=side*(tonumber(d.vx) or 0)+jitter(d.vx_random)
			vy=(tonumber(d.vy) or 0)+jitter(d.vy_random)
		end

		list[#list+1]={
			d=d,
			x=x+rnd()*(w or 0),
			y=y+rnd()*(h or 0),
			vx=vx,
			vy=vy,
			life=life,
			max=life,
			ph=rnd()*6.3
		}
	end
end

-- Special NPC death: use the NPC's first (idle) sprite frame.
function P.spawnNPC(list,name,e,bottom)
	local d=R.particles[name]
	if not d or not e or not e.d or not e.d.img or #list>800 then return end

	list[#list+1]={
		d=d,
		npcSprite=true,
		img=e.d.img,
		quad=e.d.quads and e.d.quads[1],
		fw=e.d.fw or e.w,
		fh=e.d.fh or e.h,
		x=e.x+(e.w-(e.d.fw or e.w))/2,
		y=e.y+(e.h-(e.d.fh or e.h))/2,
		age=0,
		phase="rise",
		flip=false,
		bottom=bottom,
		vx=0,
		vy=-(tonumber(d.rise_speed) or 100),
		life=math.huge,
		max=1
	}
end

function P.update(list,dt,solid)
	for i=#list,1,-1 do
		local q=list[i]
		local d=q.d

		if q.npcSprite then
			q.age=q.age+dt

			if q.phase=="rise" then
				q.y=q.y+q.vy*dt

				if q.age>=max(0.05,tonumber(d.rise_time) or 1) then
					q.phase="fall"
					q.flip=true
					q.vy=tonumber(d.fall_speed) or 180
				end
			else
				q.y=q.y+q.vy*dt

				if q.bottom and q.y+q.fh>=q.bottom then
					list[i]=list[#list]
					list[#list]=nil
				end
			end

		elseif d.behavior=="static" then
			-- A static sprite has no movement or animation.
			q.life=q.life-dt
			if q.life<=0 then
				list[i]=list[#list]
				list[#list]=nil
			end

		else
			q.life=q.life-dt
			q.vy=q.vy+(tonumber(d.gravity) or 0)*dt

			if d.drag then
				local k=max(0,1-d.drag*dt)
				q.vx,q.vy=q.vx*k,q.vy*k
			end

			local sway=d.sway and math.sin(q.life*(d.sway_speed or 5)+q.ph)*d.sway or 0
			q.x,q.y=q.x+(q.vx+sway)*dt,q.y+q.vy*dt

			if d.collide==1 and q.vy>0 and solid and solid(floor(q.x/16),floor(q.y/16)) then
				q.y=floor(q.y/16)*16
				q.vx,q.vy,q.still=0,0,true
			end

			if q.life<=0 then
				list[i]=list[#list]
				list[#list]=nil
			end
		end
	end
end

local spriteCache={}
R.onReload(function() spriteCache={} end)

local function particleSprite(d)
	local path=R.assetPath("assets/particles",d.image)
	if not love.filesystem.getInfo(path,"file") then return end
	local img=R.image(path)
	local iw,ih=img:getDimensions()
	local fw=max(1,floor(tonumber(d.frame_w) or iw))
	local fh=max(1,floor(tonumber(d.frame_h) or ih))
	local x=max(0,floor(tonumber(d.x) or 0))
	local y=max(0,floor(tonumber(d.y) or 0))
	local frames=max(1,floor((iw-x)/fw))
	local frame=max(1,min(frames,floor(tonumber(d.frame) or 1)))
	local key=table.concat({path,fw,fh,x,y,frame},"|")

	if not spriteCache[key] then
		spriteCache[key]={
			img=img,
			quad=love.graphics.newQuad(
				x+(frame-1)*fw,y,fw,fh,iw,ih
			),
			w=fw,
			h=fh
		}
	end

	return spriteCache[key]
end

function P.draw(list)
	local g=love.graphics
	local now=love.timer.getTime()

	for _,q in ipairs(list) do
		local d=q.d
		local k=q.npcSprite and 0 or (1-q.life/q.max)
		local r,gr,b=rgb(d.color or d.tint)

		if d.color_end then
			local r2,g2,b2=rgb(d.color_end)
			r,gr,b=r+(r2-r)*k,gr+(g2-gr)*k,b+(b2-b)*k
		end

		local a=(tonumber(d.alpha) or 1)+
			((tonumber(d.alpha_end) or tonumber(d.alpha) or 1)-(tonumber(d.alpha) or 1))*k

		if d.fade==1 and not q.npcSprite then
			a=a*min(1,q.life*3)
		end

		g.setColor(r,gr,b,a)
		g.setBlendMode(d.add==1 and "add" or "alpha")

		if q.npcSprite then
			g.draw(
				q.img,
				q.quad,
				floor(q.x+q.fw/2),
				floor(q.y+q.fh/2),
				0,
				1,
				q.flip and -1 or 1,
				q.fw/2,
				q.fh/2
			)

		elseif d.shape=="sprite" and d.image then
			local s=particleSprite(d)
			if s then g.draw(s.img,s.quad,floor(q.x),floor(q.y)) end

		else
			local size=(tonumber(d.size) or 2)+
				((tonumber(d.size_end) or tonumber(d.size) or 2)-(tonumber(d.size) or 2))*k
			local t=d.tile and R.tiles[d.tile]
			if q.raw then t=q.raw end

			if t and (d.shape or "tile")=="tile" then
				g.draw(t.img,t.quads[1],floor(q.x)+4,floor(q.y)+4,
					q.life*(tonumber(d.spin) or 0),
					tonumber(d.scale) or 1,tonumber(d.scale) or 1,8,8)

			elseif d.shape=="image" and d.image and d.image~="" and love.filesystem.getInfo(R.assetPath("assets/particles",d.image),"file") then
				local img=R.image(R.assetPath("assets/particles",d.image))
				g.draw(img,q.x,q.y,(tonumber(d.spin) or 0)*k,
					size/img:getWidth(),size/img:getWidth(),
					img:getWidth()/2,img:getHeight()/2)

			elseif d.shape=="leaf" then
				local turn=math.sin(now*6+q.ph)
				local w=max(1,floor(size*math.abs(turn)+0.5))
				g.rectangle("fill",floor(q.x),floor(q.y),w,max(1,floor(size/2)))
				g.rectangle("fill",floor(q.x)+1,floor(q.y)+floor(size/2),max(1,w-2),1)

			elseif d.shape=="circle" then
				g.circle("fill",floor(q.x),floor(q.y),max(0.5,size/2),8)
			else
				local s=max(1,floor(size+0.5))
				g.rectangle("fill",floor(q.x-s/2),floor(q.y-s/2),s,s)
			end
		end
	end

	g.setBlendMode("alpha")
	g.setColor(1,1,1)
end

function P.emit(list,state,name,rate,dt,x,y,w,h)
	state.acc=min(5,(state.acc or 0)+dt*(tonumber(rate) or 4))
	while state.acc>=1 do
		state.acc=state.acc-1
		P.spawn(list,name,x,y,w,h)
	end
end

return P
