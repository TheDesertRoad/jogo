-- Hammer style "Object Properties" window: Properties, Outputs and Inputs tabs
local R=require("src.res")
local O=require("src.options")
local I={}
local floor,min,max=math.floor,math.min,math.max
local EVENTS="start,touched,killed,bounce,killedplayer,timer,activate,end,warp,explode,lit,pounded,eaten,reached,collected,expired,stepped,fall"
local INPUTS={"activate","enable","disable","toggle","kill","spawn","show","hide","increment","decrement","reset","setsprite","setcolor","setstate","setwarp","setlevel","set","message","sound","music","shake","effect"}
local PLAYER={"hurt","kill","form","give","star","setcolor","launch","freeze"}
local LEVEL={"finish","message","sound","music","shake"}
local STYLE="assets/editor/window_style.txt"
local skin={ready=false,colors={},sprites={},images={}}
local DEFAULT_COLORS={window={0.16,0.16,0.20},title={0.20,0.35,0.60},panel={0.22,0.22,0.27},field={0.08,0.08,0.11},header={0.30,0.32,0.42},button={0.25,0.25,0.32},button_active={0.75,0.52,0.10},text={1,1,1},border={0.48,0.50,0.58}}
local function loadSkin()
	local data=""
	local source=love.filesystem.getSource and love.filesystem.getSource() or nil
	if source then local f=io.open(source.."/"..STYLE,"r"); if f then data=f:read("*a") or ""; f:close() end end
	if data=="" then local ok,v=pcall(love.filesystem.read,STYLE); if ok and type(v)=="string" then data=v end end
	local section,values="",{}
	for line in (data.."\n"):gmatch("(.-)\n") do
		local heading=line:match("^%s*%[([^%]]+)%]")
		if heading then section=heading else local k,v=line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$"); if k then values[section.."."..k]=v end end
	end
	skin.colors={}
	for key,default in pairs(DEFAULT_COLORS) do
		local a={}; for n in tostring(values["colors."..key] or ""):gmatch("[%d%.]+") do a[#a+1]=tonumber(n) end
		if #a>=3 then for i=1,3 do a[i]=max(0,min(1,a[i])) end; skin.colors[key]=a else skin.colors[key]=default end
	end
	skin.sprites,skin.images={},{}
	for _,key in ipairs({"window","title","panel","field","header","button","button_active"}) do
		local path=values["sprites."..key] or ""
		skin.sprites[key]=path
		if path~="" then local ok,img=pcall(love.graphics.newImage,path); if ok then skin.images[key]=img end end
	end
	skin.ready=true
end
local function skinRect(g,key,x,y,w,h,fallback)
	if not skin.ready then loadSkin() end
	local img=skin.images[key]
	if img then g.setColor(1,1,1); g.draw(img,x,y,0,w/img:getWidth(),h/img:getHeight())
	else g.setColor(skin.colors[key] or fallback or skin.colors.panel); g.rectangle("fill",x,y,w,h) end
end
function I.refresh() skin.ready=false; loadSkin() end
local NEEDS={increment="amount (optional)",decrement="amount (optional)",setsprite="npc id",setcolor="r g b",setstate="angry, down, frozen or normal",setwarp="target name",setlevel="height in tiles",launch="power",freeze="seconds",set="key=value",message="text",sound="sound name",music="music name",shake="amplitude",effect="particle name",form="form name",give="life or coins=10",finish="next level",star="seconds",spawn="npc (optional)"}
local function split(s) local t={} for v in tostring(s):gmatch("[^,]+") do v=v:gsub("^%s+",""):gsub("%s+$",""); if v~="" then t[#t+1]=v end end return t end
-- "name.input(param):delay!" , separated by commas
function I.parse(list)
	local o={}
	for piece in tostring(list or ""):gmatch("[^,]+") do
		local name,input,rest=piece:match("^%s*([%w_]+)%.(%a+)(.*)$")
		if name then
			o[#o+1]={target=name,input=input,param=rest:match("%((.*)%)") or "",
				delay=rest:gsub("%(.*%)",""):match(":([%d%.]+)") or "0",once=rest:gsub("%(.*%)",""):find("!")~=nil}
		end
	end
	return o
end
local function join(rows)
	local o={}
	for _,r in ipairs(rows) do
		o[#o+1]=r.target.."."..r.input..(r.param~="" and "("..r.param..")" or "")..((tonumber(r.delay) or 0)>0 and ":"..r.delay or "")..(r.once and "!" or "")
	end
	return table.concat(o,",")
end
local function outputs(c)
	local rows={}
	local events=split((c.d.outputs and c.d.outputs.."," or "")..EVENTS)
	for _,ev in ipairs(events) do
		for _,r in ipairs(I.parse(c.e.p["on_"..ev] or c.d["on_"..ev])) do r.event=ev; rows[#rows+1]=r end
	end
	return rows,events
end
local function store(c,rows)
	local by={}
	for _,r in ipairs(rows) do by[r.event]=by[r.event] or {}; table.insert(by[r.event],r) end
	for _,ev in ipairs(split((c.d.outputs and c.d.outputs.."," or "")..EVENTS)) do
		c.e.p["on_"..ev]=by[ev] and join(by[ev]) or nil
	end
end
function I.open(c)
	I.c,I.tab,I.sel,I.menu,I.input,I.scroll,I.picking=c,I.tab or "Properties",1,nil,nil,0,false
	I.focus=true
end
function I.close() I.c,I.menu,I.input,I.picking=nil,nil,nil,false; I.focus=false end
local function box()
	local w,h=love.graphics.getDimensions()
	local bw,bh=min(I.w or 560,max(1,w-8)),min(I.h or 440,max(1,h-8))
	return max(0,min(w-bw,floor((w-bw)/2)+(I.dx or 0))),max(0,min(h-bh,floor((h-bh)/2)+(I.dy or 0))),bw,bh
end
local function hit(x,y,r) return x>=r[1] and y>=r[2] and x<r[1]+r[3] and y<r[2]+r[4] end
local function names(c)
	local seen,o={},{"player","level"}
	for _,t in ipairs(c.all()) do
		local n=t.p.name
		if n and n~="" and not seen[n] then seen[n]=true; o[#o+1]=n end
	end
	return o
end
local function inputsFor(c,target)
	if target=="player" then return PLAYER end
	if target=="level" then return LEVEL end
	for _,t in ipairs(c.all()) do
		if t.p.name==target then
			local d=R.npcs[t.id]
			if d and d.inputs and d.inputs~="" then return split(d.inputs) end
			break
		end
	end
	return INPUTS
end
local function ask(label,value,done) I.input={label=label,text=tostring(value or ""),done=done}; I.skip=true end
local function menu(x,y,list,done)
	local sw,sh=love.graphics.getDimensions()
	local mw=min(200,max(1,sw-8)); local h=min(#list,16)*18
	I.menu={x=max(4,min(x,sw-mw-4)),y=max(4,min(y,sh-h-4)),list=list,done=done,top=0}
end
-- widgets are rebuilt every time, both for drawing and for clicks
local function layout()
	local c=I.c
	local x,y,w,h=box()
	local o={}
	local function add(rx,ry,rw,rh,text,fn,style) o[#o+1]={rx,ry,rw,rh,text=text,fn=fn,style=style} end
	for i,t in ipairs({"Properties","Outputs","Inputs"}) do
		add(x+8+(i-1)*104,y+30,100,22,t,function() I.tab,I.scroll=t,0 end,I.tab==t and "on" or "button")
	end
	local top=y+60
	if I.tab=="Properties" then
		local keys={"name","path"}
		if c.d.kind~="light" and c.d.kind~="trigger" then for _,k in ipairs({"affects","size","ampx","ampy","period","parent","start_hidden","hang","immune_ice"}) do keys[#keys+1]=k end end
		for _,k in ipairs(split(c.d.props or "")) do if not k:match("^on_") then keys[#keys+1]=k end end
		for _,k in ipairs({"light_radius","light_color","emit","emit_rate"}) do
			local have=false for _,v in ipairs(keys) do have=have or v==k end
			if not have and c.d.kind~="trigger" and c.d.kind~="light" then keys[#keys+1]=k end
		end
		local per=max(0,floor((h-100)/20))
		I.max=max(0,#keys-per)
		for i=I.scroll+1,min(#keys,I.scroll+per) do
			local k,ry=keys[i],top+(i-I.scroll-1)*20
			local value=c.e.p[k]
			if value==nil then value=c.d[k] end
			add(x+8,ry,180,19,k,nil,"label")
			local list=c.d["options_"..k]
			add(x+192,ry,w-200,19,tostring(value or ""),function()
				if list then menu(x+192,ry+19,split(list),function(v) c.snap(); c.e.p[k]=v end)
				else ask(k,value,function(v) c.snap(); v=v:gsub(";",""); c.e.p[k]=v~="" and v or nil end) end
			end,c.e.p[k]~=nil and "set" or "field")
		end
	elseif I.tab=="Outputs" then
		local rows,events=outputs(c)
		I.sel=max(1,min(I.sel,#rows))
		local compact=(h<340 or w<430)
		local ultra=(h<220)
		local cols={{"My output",0,0.24},{"Target",0.24,0.24},{"Input",0.48,0.18},{"Parameter",0.66,0.19},{"Delay",0.85,0.08},{"Once",0.93,0.07}}
		local tw=w-16
		local by=y+h-30
		local topRows=(compact or ultra) and 0 or min(#rows,max(0,floor((h-260)/18)))
		if not compact and not ultra then
			for _,col in ipairs(cols) do add(x+8+col[2]*tw,top,col[3]*tw-1,18,col[1],nil,"head") end
			I.max=max(0,#rows-topRows)
			for i=I.scroll+1,min(#rows,I.scroll+topRows) do
				local r,ry=rows[i],top+20+(i-I.scroll-1)*18
				local vals={"on_"..r.event,r.target,r.input,r.param,r.delay,r.once and "yes" or "no"}
				for n,col in ipairs(cols) do add(x+8+col[2]*tw,ry,col[3]*tw-1,17,vals[n],function() I.sel=i end,i==I.sel and "on" or "field") end
			end
		else
			I.max=0; I.scroll=0
			local headerW=max(40,w-88)
			add(x+8,top,headerW,18,#rows>0 and ("Output "..I.sel.." / "..#rows) or "No output selected",nil,"head")
			add(x+w-70,top,26,18,"<",function() I.sel=max(1,I.sel-1) end,"button")
			add(x+w-40,top,32,18,">",function() I.sel=min(#rows,I.sel+1) end,"button")
		end
		local r=rows[I.sel]
		local function save() store(c,rows) end
		local function choose(list,key)
			menu(x+min(202,w-112),top+42,list,function(v) c.snap(); r[key]=v; save() end)
		end
		if r and ultra then
			local fields={
				{"Evt","on_"..r.event,function() choose(events,"event") end},
				{"Target",r.target,function() choose(names(c),"target") end},
				{"Input",r.input,function() choose(inputsFor(c,r.target),"input") end},
				{"Param",r.param,function() ask(NEEDS[r.input] or "parameter",r.param,function(v) c.snap(); r.param=v:gsub("[,;%(%)]",""); save() end) end},
				{"Delay",r.delay,function() ask("delay",r.delay,function(v) c.snap(); r.delay=tostring(tonumber(v) or 0); save() end) end},
				{"Once",r.once and "yes" or "no",function() c.snap(); r.once=not r.once; save() end}
			}
			local cellW=(w-24)/2
			for i,f in ipairs(fields) do
				local col=(i-1)%2; local row=floor((i-1)/2)
				local cx=x+8+col*(cellW+8); local cy=top+21+row*25
				local labelW=min(46,cellW*0.34)
				add(cx,cy,labelW,22,f[1],nil,"label")
				add(cx+labelW,cy,cellW-labelW,22,f[2],f[3],"field")
			end
		elseif r then
			local compactGap=compact and 16 or 22
			local compactH=compact and 16 or 19
			local fy=compact and (top+21) or (top+26+topRows*18)
			local labelW=compact and min(104,max(72,(w-32)*0.36)) or min(190,max(82,(w-32)*0.42))
			local function line(n,label,value,fn)
				local inputX=x+16+labelW
				add(x+8,fy+(n-1)*compactGap,labelW,compactH,label,nil,"label")
				add(inputX,fy+(n-1)*compactGap,max(42,x+w-8-inputX),compactH,value,fn,"field")
			end
			local function chooseAt(n,list,key) menu(x+min(202,w-112),fy+n*compactGap,list,function(v) c.snap(); r[key]=v; save() end) end
			line(1,"My output named","on_"..r.event,function() chooseAt(1,events,"event") end)
			line(2,"Targets entities named",r.target,function() chooseAt(2,names(c),"target") end)
			if not compact then add(x+w-44,fy+22,36,20,"pick",function() I.picking=true end,"button") end
			line(3,"Via this input",r.input,function() chooseAt(3,inputsFor(c,r.target),"input") end)
			line(4,"With parameter",r.param,function() ask(NEEDS[r.input] or "parameter",r.param,function(v) c.snap(); r.param=v:gsub("[,;%(%)]",""); save() end) end)
			line(5,"Delay (seconds)",r.delay,function() ask("delay",r.delay,function(v) c.snap(); r.delay=tostring(tonumber(v) or 0); save() end) end)
			line(6,"Fire once only",r.once and "[x]" or "[ ]",function() c.snap(); r.once=not r.once; save() end)
		else add(x+8,top+22,w-16,20,"No outputs yet. Press Add.",nil,"label") end
		local labels={"Add","Copy","Paste","Del","Mark"}
		local fns={
			function() c.snap(); rows[#rows+1]={event=c.d.kind=="trigger" and "touched" or "killed",target="player",input="hurt",param="",delay="0",once=false}; save(); I.sel=#rows end,
			function() if r then I.clip={} for k,v in pairs(r) do I.clip[k]=v end end end,
			function() if I.clip then c.snap(); local n={} for k,v in pairs(I.clip) do n[k]=v end rows[#rows+1]=n; save(); I.sel=#rows end end,
			function() if r then c.snap(); table.remove(rows,I.sel); I.sel=max(1,min(I.sel,#rows)); save() end end,
			function() if not r then return end; for _,t in ipairs(c.all()) do if t.p.name==r.target then I.close(); c.jump(t); return end end end
		}
		local gap=3; local btnW=(w-16-gap*4)/5
		for i,label in ipairs(labels) do add(x+8+(i-1)*(btnW+gap),by,btnW,22,label,fns[i],"button") end
	else
		local found=0
		for _,t in ipairs(c.all()) do
			local d=R.npcs[t.id]
			if d and c.e.p.name then
				for _,r in ipairs((outputs({e=t,d=d}))) do
					if r.target==c.e.p.name then
						add(x+8,top+found*20,w-16,19,("%s %s  on_%s -> %s %s"):format(t.p.name or t.id,("(%g,%g)"):format(t.x,t.y),r.event,r.input,r.param),
							function() I.close(); c.jump(t) end,"field")
						found=found+1
					end
				end
			end
		end
		if found==0 then add(x+8,top,w-16,20,c.e.p.name and "Nothing targets this object." or "Give the object a name to target it.",nil,"label") end
		I.max=0
	end
	return o
end
function I.contains(mx,my)
	if not I.c then return false end
	if I.input then return true end
	local x,y,w,h=box()
	if mx>=x and mx<x+w and my>=y and my<y+h then return true end
	local m=I.menu
	if m then return true end
	return false
end
function I.wantsKeys()
	return I.input~=nil or I.menu~=nil or I.picking==true
end
function I.mouse(mx,my,b)
	if not I.c then return false end
	local m=I.menu
	if I.input then return true end
	if m then
		I.menu=nil
		local i=floor((my-m.y)/18)+1+m.top
		if mx>=m.x and mx<m.x+(m.w or 200) and my>=m.y and my<m.y+(m.h or 288) and m.list[i] then m.done(m.list[i]) end
		I.focus=true
		return true
	end
	local bx,by,bw,bh=box()
	if mx<bx or mx>=bx+bw or my<by or my>=by+bh then return false end
	if b~=1 then return true end
	I.focus=true
    if mx>=bx+bw-18 and my>=by+bh-18 then I.resize={mx,my,bw,bh}; return true end
	for _,wg in ipairs(layout()) do
		if wg.fn and hit(mx,my,wg) then wg.fn(); return true end
	end
	-- The title bar is the window drag handle; the X closes it.
	if my>=by and my<by+26 then
		if mx>=bx+bw-28 then I.close()
		else I.drag={mx-(I.dx or 0),my-(I.dy or 0)} end
		return true
	end
	return true
end
-- called by the editor when an object is clicked while "pick" is active
function I.picked(t)
	I.picking=false
	if not t then return end
	local c=I.c
	c.snap()
	if not t.p.name then
		local n=1
		local used={}
		for _,o in ipairs(c.all()) do used[o.p.name or ""]=true end
		while used[t.id.."_"..n] do n=n+1 end
		t.p.name=t.id.."_"..n
	end
	local rows=outputs(c)
	if rows[I.sel] then rows[I.sel].target=t.p.name; store(c,rows) end
end
local function uiConfirm(k)
	return O.matches("ui_confirm",k) or (k=="kpenter" and O.get("ui_confirm")=="return")
end

function I.key(k)
	local q=I.input

	if q then
		if uiConfirm(k) then
			I.input=nil
			q.done(q.text)
		elseif O.matches("ui_cancel",k) then
			I.input=nil
		elseif O.matches("ui_backspace",k) then
			q.text=q.text:sub(1,-2)
		end
	elseif O.matches("ui_cancel",k) then
		if I.menu then
			I.menu=nil
		elseif I.picking then
			I.picking=false
		elseif I.focus then
			I.close()
		end
	end
end
function I.text(t) if I.input and not I.skip then I.input.text=I.input.text..t end end
function I.wheel(y)
	if I.menu then I.menu.top=max(0,min(#I.menu.list-1,I.menu.top-y))
	else I.scroll=max(0,min(I.max or 0,I.scroll-y)) end
	return true
end
function I.draw()
    if I.resize then
        if love.mouse.isDown(1) then local mx,my=love.mouse.getPosition(); local sw,sh=love.graphics.getDimensions(); I.w=max(min(300,sw-8),min(sw-8,I.resize[3]+mx-I.resize[1])); I.h=max(min(220,sh-8),min(sh-8,I.resize[4]+my-I.resize[2])) else I.resize=nil end
    end
	if I.drag then
		if love.mouse.isDown(1) then
			local mx,my=love.mouse.getPosition()
			I.dx,I.dy=mx-I.drag[1],my-I.drag[2]
		else I.drag=nil end
	end
	I.skip=false
	local g=love.graphics
	local x,y,w,h=box()
	if not skin.ready then loadSkin() end
	skinRect(g,"window",x,y,w,h)
	g.setColor(skin.colors.border); g.rectangle("line",x,y,w,h)
	skinRect(g,"title",x,y,w,24)
	g.setColor(skin.colors.text)
	g.setScissor(x+7,y+2,max(1,w-38),20)
	g.print("Object Properties - "..I.c.e.id..(I.c.e.p.name and " ("..I.c.e.p.name..")" or ""),x+8,y+5)
	g.setScissor()
	skinRect(g,"button",x+w-28,y+2,22,20)
	g.setColor(skin.colors.text); g.print("×",x+w-20,y+4)
    g.setColor(skin.colors.border); g.rectangle("fill",x+w-13,y+h-13,8,8)
	-- Clip the complete widget layout to the window client area. This prevents
	-- long labels, property rows and output controls escaping small/resized windows.
	g.setScissor(x+2,y+25,max(1,w-4),max(1,h-27))
	for _,wg in ipairs(layout()) do
		if wg.style=="button" then skinRect(g,"button",wg[1],wg[2],wg[3],wg[4])
		elseif wg.style=="on" then skinRect(g,"button_active",wg[1],wg[2],wg[3],wg[4])
		elseif wg.style=="field" then skinRect(g,"field",wg[1],wg[2],wg[3],wg[4])
		elseif wg.style=="set" then skinRect(g,"panel",wg[1],wg[2],wg[3],wg[4])
		elseif wg.style=="head" then skinRect(g,"header",wg[1],wg[2],wg[3],wg[4],skin.colors.title) end
		g.setColor(skin.colors.text)
		g.setScissor(wg[1],wg[2],max(1,wg[3]),max(1,wg[4]))
		g.print(wg.text,wg[1]+4,wg[2]+2)
		g.setScissor(x+2,y+25,max(1,w-4),max(1,h-27))
	end
	g.setScissor()
	local m=I.menu
	if m then
		local n=min(#m.list-m.top,16)
		local sw,sh=love.graphics.getDimensions()
		local mw=min(200,max(1,min(w-12,sw-8))); local mh=min(n*18,max(18,min(sh-12,h-12)))
		g.setScissor(4,4,love.graphics.getWidth()-8,love.graphics.getHeight()-8)
		m.w,m.h=mw,mh; m.x,m.y=max(4,min(m.x,sw-mw-4)),max(4,min(m.y,sh-mh-4))
		skinRect(g,"panel",m.x,m.y,mw,mh)
		g.setColor(skin.colors.border); g.rectangle("line",m.x,m.y,mw,mh)
		g.setColor(skin.colors.text)
		for i=1,min(n,floor(mh/18)) do g.setScissor(m.x+2,m.y+(i-1)*18,mw-4,18); g.print(m.list[m.top+i],m.x+6,m.y+(i-1)*18+1) end
		g.setScissor()
	end
	if I.input then
		skinRect(g,"panel",x+8,y+h/2-30,max(1,w-16),60)
		g.setColor(skin.colors.text); g.setScissor(x+14,y+h/2-27,max(1,w-28),54)
		g.print(I.input.label.." (Enter/Esc)",x+16,y+h/2-22); g.print(I.input.text.."_",x+16,y+h/2+2); g.setScissor()
	end
	if I.picking then
		g.setColor(0,0,0,0.8); g.rectangle("fill",0,32,love.graphics.getWidth(),24)
		g.setColor(skin.colors.text); g.setScissor(8,32,max(1,love.graphics.getWidth()-16),24); g.print("Click an object in the level to use it as the output target (Esc cancels)",10,37); g.setScissor()
	end
end
return I
