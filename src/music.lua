-- MIDI (.mid/.midi) and SNES (.spc) playback through a LOVE queueable source.
-- MIDI is synthesized here in Lua; SPC is emulated by libgme (see lib/).
local ffi=require("ffi")

local M={extensions={mid=true,midi=true,spc=true}}
local RATE,BLOCK,BUFFERS=32000,1024,8
local CHUNK,SIZE,VOICES=32,2048,48
local floor,min,max,abs,sin,cos,exp,pi=math.floor,math.min,math.max,math.abs,math.sin,math.cos,math.exp,math.pi

---------------------------------------------------------------- SPC (libgme)
ffi.cdef[[
typedef struct Music_Emu Music_Emu;
const char* gme_open_data(const void* data, long size, Music_Emu** out, int sample_rate);
const char* gme_start_track(Music_Emu*, int index);
const char* gme_play(Music_Emu*, int count, short out[]);
void gme_delete(Music_Emu*);
void gme_ignore_silence(Music_Emu*, int ignore);
void gme_set_autoload_playback_limit(Music_Emu*, int do_autoload_limit);
]]

local gme,gmeError
local function loadGme()
	if gme then return gme end
	if gmeError then error(gmeError,0) end
	local builds={
		["Windows/x64"]="lib/win64/gme.dll",
		["Windows/x86"]="lib/win32/gme.dll",
		["Linux/x64"]="lib/linux64/libgme.so"
	}
	local rel=builds[ffi.os.."/"..ffi.arch]
	local paths={}
	if rel then
		-- running from a plain folder
		paths[#paths+1]=love.filesystem.getSource().."/"..rel
		-- running from a .love or fused exe: a library must be a real file on disk
		local data=love.filesystem.read(rel)
		if data then
			local name=ffi.arch.."-"..rel:match("[^/]+$")
			local info=love.filesystem.getInfo(name)
			if not info or info.size~=#data then love.filesystem.write(name,data) end
			paths[#paths+1]=love.filesystem.getSaveDirectory().."/"..name
		end
	end
	paths[#paths+1]="gme" -- a system-installed libgme
	for _,path in ipairs(paths) do
		local ok,lib=pcall(ffi.load,path)
		if ok then gme=lib; return gme end
	end
	gmeError="libgme could not be loaded for "..ffi.os.."/"..ffi.arch
	error(gmeError,0)
end

local function check(err) if err~=nil then error(ffi.string(err),0) end end

local function spcRenderer(data)
	local lib=loadGme()
	local out=ffi.new("Music_Emu*[1]")
	check(lib.gme_open_data(data,#data,out,RATE))
	local emu=ffi.gc(out[0],lib.gme_delete)
	-- keep playing: no automatic fade-out and no stop on quiet passages
	pcall(function() lib.gme_set_autoload_playback_limit(emu,0) end)
	lib.gme_ignore_silence(emu,1)
	check(lib.gme_start_track(emu,0))
	return function(pcm) check(lib.gme_play(emu,BLOCK*2,pcm)) end
end

---------------------------------------------------------------- MIDI parsing
local function parseMidi(s)
	local start=assert(s:find("MThd",1,true),"not a MIDI file")
	local pos=start
	local function byte() local b=s:byte(pos) or 0; pos=pos+1; return b end
	local function num(n) local v=0; for _=1,n do v=v*256+byte() end; return v end
	local function var()
		local v=0
		for _=1,4 do
			local b=byte()
			v=v*128+b%128
			if b<128 then break end
		end
		return v
	end

	pos=pos+4
	local hlen=num(4)
	local headerEnd=pos+hlen
	num(2)
	local tracks,division=num(2),num(2)
	pos=headerEnd

	local events,seq,lastTick,loopTick,endTick={},0,0,nil,nil
	local function add(tick,kind,ch,a,b)
		seq=seq+1
		events[#events+1]={tick=tick,seq=seq,kind=kind,ch=ch,a=a,b=b}
	end

	local found=0
	while found<tracks and pos+8<=#s+1 do
		local id=s:sub(pos,pos+3)
		pos=pos+4
		local len=num(4)
		local stop=min(pos+len,#s+1)
		if id=="MTrk" then
			found=found+1
			local tick,status=0,0
			while pos<stop do
				tick=tick+var()
				local b=byte()
				if b==0xFF then
					local kind=byte()
					local n=var()
					local body=s:sub(pos,pos+n-1)
					pos=pos+n
					if kind==0x51 and n==3 then
						local x,y,z=body:byte(1,3)
						add(tick,"tempo",0,x*65536+y*256+z)
					elseif kind==0x06 or kind==0x01 then
						local text=body:lower():gsub("[%s_%z]","")
						if text=="loopstart" then loopTick=tick
						elseif text=="loopend" then endTick=tick end
					elseif kind==0x2F then break end
				elseif b==0xF0 or b==0xF7 then
					local n=var()
					pos=pos+n
				else
					local first
					if b>=0x80 then status=b; first=byte() else first=b end
					local kind,ch=floor(status/16),status%16
					if kind==0x9 or kind==0x8 then
						local vel=byte()
						if kind==0x9 and vel>0 then add(tick,"on",ch,first,vel)
						else add(tick,"off",ch,first) end
					elseif kind==0xB then
						local value=byte()
						if first==111 then loopTick=tick end
						add(tick,"cc",ch,first,value)
					elseif kind==0xC then add(tick,"program",ch,first)
					elseif kind==0xE then add(tick,"bend",ch,first+byte()*128-8192)
					elseif kind==0xA then byte() end
				end
			end
			lastTick=max(lastTick,tick)
		end
		pos=stop
	end

	table.sort(events,function(a,b)
		if a.tick~=b.tick then return a.tick<b.tick end
		return a.seq<b.seq
	end)

	-- ticks -> sample positions, following tempo changes
	local smpte
	if division>=32768 then
		local fps=256-floor(division/256)
		smpte=RATE/(fps*(division%256))
	end
	local tempo,tick,time=500000,0,0
	local loopAt,endAt
	local function advance(to)
		time=time+(to-tick)*(smpte or tempo/1e6*RATE/max(1,division))
		tick=to
	end
	local out,notes={},0
	endTick=endTick or lastTick
	for _,e in ipairs(events) do
		if loopTick and not loopAt and e.tick>=loopTick then advance(loopTick); loopAt=floor(time) end
		if e.tick>endTick then break end
		advance(e.tick)
		if e.kind=="tempo" then tempo=e.a
		else
			if e.kind=="on" then notes=notes+1 end
			e.at=floor(time)
			out[#out+1]=e
		end
	end
	advance(endTick)
	endAt=floor(time)
	assert(notes>0,"MIDI file has no notes")
	loopAt=loopAt or 0
	if endAt-loopAt<RATE/10 then loopAt=0; endAt=max(endAt,RATE) end
	return out,loopAt,endAt
end

---------------------------------------------------------------- MIDI synth
local function wave(harmonics)
	local t,peak=ffi.new("float[?]",SIZE),0
	for i=0,SIZE-1 do
		local v=0
		for h,a in ipairs(harmonics) do v=v+a*sin(2*pi*h*i/SIZE) end
		t[i]=v
		peak=max(peak,abs(v))
	end
	for i=0,SIZE-1 do t[i]=t[i]/peak end
	return t
end

local function series(n,f) local h={}; for i=1,n do h[i]=f(i) end; return h end

local instruments,drums
local function buildBank()
	if instruments then return end
	local square=wave(series(15,function(i) return i%2==1 and 1/i or 0 end))
	local saw=wave(series(14,function(i) return 1/i end))
	local tri=wave(series(9,function(i) return i%2==1 and (i%4==1 and 1 or -1)/(i*i) or 0 end))
	local sine=wave({1})
	local piano=wave({1,0.5,0.3,0.18,0.1,0.07,0.04})
	local organ=wave({1,0.8,0.6,0.5,0,0.3,0,0.25})
	local bell=wave({1,0,0.25,0,0,0.15,0,0,0,0.08})
	local bass=wave({1,0.6,0.25,0.15,0.08})
	local brass=wave({1,0.8,0.65,0.5,0.38,0.28,0.18,0.1})
	local reed=wave({1,0.25,0.7,0.2,0.45,0.1,0.25})
	local flute=wave({1,0.18,0.06})
	-- {wave, attack s, decay s, sustain, release s, gain, vibrato}
	local function I(w,a,d,s,r,g,v) return {wave=w,a=a,d=d,s=s,r=r,g=g or 1,vib=v or 0} end
	instruments={
		[0]=I(piano,0.004,0.9,0,0.15),       -- pianos
		I(bell,0.002,0.7,0,0.3,0.9),         -- chromatic percussion
		I(organ,0.01,0.1,0.9,0.06,0.6),      -- organs
		I(piano,0.004,0.6,0,0.1,0.9),        -- guitars
		I(bass,0.004,0.5,0.45,0.08,1.2),     -- basses
		I(saw,0.08,0.3,0.8,0.2,0.55,0.004),  -- solo strings
		I(saw,0.12,0.4,0.75,0.3,0.45,0.003), -- ensembles
		I(brass,0.025,0.2,0.75,0.1,0.7,0.002),
		I(reed,0.02,0.15,0.8,0.08,0.65,0.004),
		I(flute,0.04,0.2,0.85,0.1,0.85,0.005),
		I(square,0.005,0.15,0.7,0.06,0.5,0.003), -- synth leads
		I(tri,0.25,0.5,0.8,0.5,0.7),         -- pads
		I(bell,0.1,1.0,0.3,0.6,0.6),         -- synth effects
		I(piano,0.004,0.5,0,0.15),           -- ethnic
		I(sine,0.002,0.25,0,0.1,1.1),        -- percussive
		I(tri,0.05,0.5,0.3,0.2,0.4),         -- sound effects
		square=I(square,0.003,0.1,0.8,0.04,0.45,0.003),
		saw=I(saw,0.003,0.1,0.8,0.05,0.5,0.003)
	}

	local seed=12345
	local function noise() seed=(seed*16807)%2147483647; return seed/1073741823.5-1 end
	local function hit(len,fn)
		local n=floor(len*RATE)
		local t,last,phase=ffi.new("float[?]",n),0,0
		for i=0,n-1 do
			local time,x=i/RATE,noise()
			local high=x-last
			last=x
			local function tone(f) phase=phase+2*pi*f/RATE; return sin(phase) end
			t[i]=fn(time,x,high,tone)*min(1,(n-i)/200)
		end
		return {data=t,n=n}
	end
	local kick=hit(0.25,function(t,_,_,tone) return tone(45+110*exp(-t*35))*exp(-t*13)*1.4 end)
	local snare=hit(0.22,function(t,x,_,tone) return x*exp(-t*20)*0.7+tone(185)*exp(-t*30)*0.6 end)
	local rim=hit(0.06,function(t,_,_,tone) return tone(1700)*exp(-t*90)*0.6 end)
	local clap=hit(0.2,function(t,_,h) return h*exp(-((t<0.03 and t%0.01) or t-0.03)*40)*0.45 end)
	local closed=hit(0.06,function(t,_,h) return h*exp(-t*80)*0.3 end)
	local open=hit(0.35,function(t,_,h) return h*exp(-t*10)*0.25 end)
	local crash=hit(1.2,function(t,x,h) return (h*0.7+x*0.3)*exp(-t*3.5)*0.35 end)
	local ride=hit(0.6,function(t,_,h,tone) return (h*0.12+tone(5200)*0.08)*exp(-t*7) end)
	local function tom(f) return hit(0.3,function(t,_,_,tone) return tone(f*(1+0.5*exp(-t*20)))*exp(-t*11)*0.9 end) end
	drums={[35]=kick,[36]=kick,[37]=rim,[38]=snare,[39]=clap,[40]=snare,
		[42]=closed,[44]=closed,[46]=open,[49]=crash,[51]=ride,[52]=crash,[53]=ride,[55]=crash,[57]=crash,[59]=ride,
		[54]=closed,[69]=closed,[70]=closed,[75]=rim,[76]=rim,[77]=rim}
	for key,f in pairs({[41]=80,[43]=100,[45]=125,[47]=150,[48]=185,[50]=220,[60]=380,[61]=300,
		[62]=320,[63]=280,[64]=210,[65]=420,[66]=330}) do drums[key]=tom(f) end
	drums.other=rim
end

local function midiRenderer(data)
	local events,loopAt,endAt=parseMidi(data)
	buildBank()
	local left,right=ffi.new("double[?]",BLOCK),ffi.new("double[?]",BLOCK)
	local channels,voices,now,index={},{},0,1

	local function resetChannels()
		for c=0,15 do
			channels[c]={program=0,volume=100,expression=127,pan=64,bend=0,range=2,mod=0,sustain=false,rpn=16383}
		end
	end
	resetChannels()

	local function release(v) if not v.drum then v.stage=3; v.held=false end end

	local function noteOn(c,key,vel)
		local v={ch=c,key=key,vel=(vel/127)^1.6,age=now,level=0,stage=1,phase=0,time=0}
		if c==9 then
			v.drum=drums[key] or drums.other
			v.pos=0
			for i=#voices,1,-1 do -- same drum restarts; closed hat chokes open hat
				local o=voices[i]
				if o.drum and (o.key==key or (o.key==46 and (key==42 or key==44))) then table.remove(voices,i) end
			end
		else
			local p=channels[c].program
			v.ins=(p==80 and instruments.square) or (p==81 and instruments.saw) or instruments[floor(p/8)]
			v.step=440*2^((key-69)/12)*SIZE/RATE
		end
		if #voices>=VOICES then
			local victim=1
			for i=2,#voices do
				local a,b=voices[i],voices[victim]
				if (a.stage==3 and b.stage~=3) or ((a.stage==3)==(b.stage==3) and a.age<b.age) then victim=i end
			end
			table.remove(voices,victim)
		end
		voices[#voices+1]=v
	end

	local function handle(e)
		local c,ch=e.ch,channels[e.ch]
		if e.kind=="on" then noteOn(c,e.a,e.b)
		elseif e.kind=="off" then
			for _,v in ipairs(voices) do
				if v.ch==c and v.key==e.a and v.stage~=3 and not v.held then
					if ch.sustain then v.held=true else release(v) end
					break
				end
			end
		elseif e.kind=="program" then ch.program=e.a
		elseif e.kind=="bend" then ch.bend=e.a/8192
		elseif e.kind=="cc" then
			local n,x=e.a,e.b
			if n==1 then ch.mod=x
			elseif n==6 then if ch.rpn==0 then ch.range=x end
			elseif n==7 then ch.volume=x
			elseif n==10 then ch.pan=x
			elseif n==11 then ch.expression=x
			elseif n==64 then
				ch.sustain=x>=64
				if not ch.sustain then
					for _,v in ipairs(voices) do if v.ch==c and v.held then release(v) end end
				end
			elseif n==100 then ch.rpn=floor(ch.rpn/128)*128+x
			elseif n==101 then ch.rpn=x*128+ch.rpn%128
			elseif n==120 then
				for i=#voices,1,-1 do if voices[i].ch==c then table.remove(voices,i) end end
			elseif n==121 then ch.expression,ch.bend,ch.mod,ch.sustain,ch.rpn=127,0,0,false,16383
			elseif n==123 then
				for _,v in ipairs(voices) do if v.ch==c then release(v) end end
			end
		end
	end

	-- adds one voice to the mix; returns false once it has finished
	local function mix(v,from,count)
		local ch=channels[v.ch]
		local gain=v.vel*(ch.volume/127*ch.expression/127)^1.6*0.28
		local angle=max(0,min(1,(ch.pan-1)/126))*pi/2
		local gl,gr=cos(angle)*gain,sin(angle)*gain
		if v.drum then
			local d,p=v.drum.data,v.pos
			local n=min(count,v.drum.n-p)
			for i=0,n-1 do
				local x=d[p+i]
				left[from+i]=left[from+i]+x*gl
				right[from+i]=right[from+i]+x*gr
			end
			v.pos=p+n
			return v.pos<v.drum.n
		end
		local ins=v.ins
		local w,level=ins.wave,v.level
		gl,gr=gl*ins.g,gr*ins.g
		local done=0
		while done<count do
			local n=min(CHUNK,count-done)
			local dt=n/RATE
			local target=level
			if v.stage==1 then
				target=level+dt/ins.a
				if target>=1 then target=1; v.stage=2 end
			elseif v.stage==2 then
				target=ins.s+(level-ins.s)*exp(-dt*4/ins.d)
			else
				target=level*exp(-dt*5/ins.r)
			end
			v.time=v.time+dt
			local depth=ch.mod/127*0.03+(v.time>0.2 and ins.vib or 0)
			local step=v.step*2^(ch.bend*ch.range/12)*(1+depth*sin(v.time*2*pi*5.5))
			local phase,slope,at=v.phase,(target-level)/n,from+done
			for i=0,n-1 do
				local x=w[floor(phase)]*(level+slope*i)
				left[at+i]=left[at+i]+x*gl
				right[at+i]=right[at+i]+x*gr
				phase=phase+step
				if phase>=SIZE then phase=phase%SIZE end
			end
			v.phase,level=phase,target
			done=done+n
			if v.stage~=1 and level<0.001 then return false end
		end
		v.level=level
		return true
	end

	local function clip(x)
		x=x/(1+abs(x)*0.25)
		return max(-1,min(1,x))*32767
	end

	return function(pcm)
		ffi.fill(left,ffi.sizeof(left)); ffi.fill(right,ffi.sizeof(right))
		local done=0
		while done<BLOCK do
			while events[index] and events[index].at<=now do handle(events[index]); index=index+1 end
			if now>=endAt then -- loop
				for _,v in ipairs(voices) do release(v) end
				now,index=loopAt,1
				if loopAt==0 then resetChannels()
				else while events[index] and events[index].at<loopAt do index=index+1 end end
			else
				local nextAt=events[index] and min(events[index].at,endAt) or endAt
				local n=min(BLOCK-done,nextAt-now)
				for i=#voices,1,-1 do
					if not mix(voices[i],done,n) then table.remove(voices,i) end
				end
				done,now=done+n,now+n
			end
		end
		for i=0,BLOCK-1 do
			pcm[i*2]=clip(left[i])
			pcm[i*2+1]=clip(right[i])
		end
	end
end

---------------------------------------------------------------- streaming
local Stream={}
Stream.__index=Stream

-- refill every free buffer; call once per frame
function Stream:update()
	if self.failed then return end
	local free=self.source:getFreeBufferCount()
	for _=1,free do
		local ok,err=pcall(self.render,self.pcm)
		if not ok then self.failed=true; print("music: "..tostring(err)); return end
		self.source:queue(self.buffer)
	end
	-- a long stall (window drag, loading) can drain the queue: restart it
	if self.started and free>0 and not self.source:isPlaying() then self.source:play() end
end

function Stream:play() self.started=true; self.source:play() end

-- returns a stream, or nil and the reason
function M.open(path)
	local ok,result=pcall(function()
		local data=assert(love.filesystem.read(path))
		local render=(path:lower():match("%.spc$") and spcRenderer or midiRenderer)(data)
		local buffer=love.sound.newSoundData(BLOCK,RATE,16,2)
		local stream=setmetatable({
			render=render,
			buffer=buffer,
			pcm=ffi.cast("short*",buffer:getPointer()),
			source=love.audio.newQueueableSource(RATE,16,2,BUFFERS)
		},Stream)
		stream:update()
		assert(not stream.failed,"could not render audio")
		return stream
	end)
	if ok then return result end
	return nil,result
end

return M
