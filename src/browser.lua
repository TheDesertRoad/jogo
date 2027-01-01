-- level list shown before editing
local R,V,O=require("src.res"),require("src.level"),require("src.options")
local B={sel=1,top=0,msg=""}
local ROW=26
local BUTTONS={{"Edit","return"},{"New","n"},{"Duplicate","d"},{"Rename","r"},{"Delete","delete"},{"Levels/Worlds","tab"},{"Title","escape"}}
local function info()
	local n=B.list[B.sel]
	B.level=n and V.load(n) or nil
	B.confirm=nil
end
function B.open(select)
	B.list=V.list()
	B.input,B.msg=nil,""
	for i,n in ipairs(B.list) do if n==select then B.sel=i end end
	B.sel=math.max(1,math.min(B.sel,#B.list))
	info()
	R.song(nil)
end
local function ask(label,text,done) B.input={label=label,text=text,done=done}; B.skip=true end
local function valid(n)
	if not n:match("^[%w_%- ]+$") then B.msg="Use letters, numbers, space, - or _"
	elseif V.exists(n) then B.msg=n.." already exists"
	else return true end
end
local function free()
	local i=1
	while V.exists(tostring(i)) do i=i+1 end
	return tostring(i)
end
-- returns "edit",name or "title"
function B.key(k)
	local q=B.input
	if q then
		if O.matches("ui_confirm",k) then B.input=nil; q.done(q.text)
		elseif O.matches("ui_cancel",k) then B.input=nil
		elseif O.matches("ui_backspace",k) then q.text=q.text:sub(1,-2) end
		return
	end

	local n=B.list[B.sel]

	if k=="tab" then
		V.mode=V.mode=="world" and "level" or "world"
		B.sel,B.top=1,0
		B.open()
	elseif O.matches("browser_up",k) or O.matches("browser_down",k) then
		local d=O.matches("browser_up",k) and -1 or 1
		B.sel=(B.sel-1+d)%math.max(1,#B.list)+1
		info()
	elseif O.matches("browser_select",k) and n then
		return "edit",n
	elseif O.matches("browser_back",k) then
		return "title"
	elseif O.matches("browser_new",k) then
		ask(V.mode=="world" and "New world file name" or "New level file name",free(),function(v)
			if valid(v) then local L=V.parse(""); L.name=v; V.save(L,v); B.open(v) end
		end)
	elseif O.matches("browser_duplicate",k) and n then
		ask("Copy "..n.." as",free(),function(v)
			if valid(v) then V.save(V.load(n),v); B.open(v) end
		end)
	elseif O.matches("browser_rename",k) and n then
		ask("Rename "..n.." to",n,function(v)
			if v~=n and valid(v) then V.save(V.load(n),v); V.delete(n); B.open(v) end
		end)
	elseif O.matches("browser_delete",k) and n then
		if B.confirm~=n then
			B.confirm=n
			B.msg="Press Delete again to remove "..n
		elseif V.delete(n) then
			B.open()
		else
			B.msg="This file is packed inside the game and cannot be deleted"
		end
	end
end
function B.text(t)
	if B.input and not B.skip then B.input.text=B.input.text..t end
end
function B.update() B.skip=false end
local function visible() return math.max(1,math.floor((love.graphics.getHeight()-90)/ROW)) end
function B.wheel(y)
	B.top=math.max(0,math.min(#B.list-visible(),B.top-y))
end
function B.mouse(x,y,b)
	if B.input or b~=1 then return end
	local h=love.graphics.getHeight()
	if y>=h-40 then
		local t=BUTTONS[math.floor(x/(love.graphics.getWidth()/#BUTTONS))+1]
		if t and t[2]=="tab" then return B.key("tab") end
	if t then
	local actions={
		Edit="browser_select",
		New="browser_new",
		Duplicate="browser_duplicate",
		Rename="browser_rename",
		Delete="browser_delete",
		Title="browser_back"
	}
	local id=actions[t[1]]
	if id then return B.key(O.get(id)) end
end
	elseif x<230 and y>=40 then
		local i=math.floor((y-40)/ROW)+1+B.top
		if not B.list[i] then return end
		-- second click on the selected level opens it
		if i==B.sel and love.timer.getTime()-(B.clicked or 0)<0.4 then return "edit",B.list[i] end
		B.clicked=love.timer.getTime()
		B.sel=i; info()
	end
end
local COLORS={solid={0.7,0.5,0.3},liquid={0.3,0.5,1},semisolid={0.8,0.7,0.4},coin={1,0.85,0.2},damage={1,0.3,0.2}}
local function preview(S,x,y,w,h)
	local g=love.graphics
	local s=math.min(w/S.width,h/S.height,8)
	g.setColor(0.2,0.25,0.35); g.rectangle("fill",x,y,S.width*s,S.height*s)
	for key,id in pairs(S.tiles) do
		local t=R.tiles[id]
		if t then
			local c=t.liquid==1 and COLORS.liquid or t.coin==1 and COLORS.coin or (t.damage or 0)>0 and COLORS.damage
				or t.semisolid==1 and COLORS.semisolid or COLORS.solid
			g.setColor(c)
			g.rectangle("fill",x+(key%65536)*s,y+math.floor(key/65536)*s,s,s)
		end
	end
	for _,e in ipairs(S.ents) do
		local d=R.npcs[e.id]
		if d and d.kind=="enemy" then
			g.setColor(1,0.4,0.6); g.rectangle("fill",x+e.x*s,y+e.y*s,math.max(2,s),math.max(2,s))
		end
	end
	g.setColor(1,1,1)
	return S.height*s
end
function B.draw()
	local g=love.graphics
	local w,h=g.getDimensions()
	g.clear(0.09,0.09,0.13)
	g.setColor(1,1,1); g.print((V.mode=="world" and "WORLD BROWSER (assets/worlds)" or "LEVEL BROWSER (assets/levels)").."   Tab: switch   arrows, Enter edit, N new, D copy, R rename, Del, Esc",12,12)
	local n=visible()
	if B.sel<=B.top then B.top=B.sel-1 elseif B.sel>B.top+n and B.input==nil then B.top=B.sel-n end
	for i=B.top+1,math.min(#B.list,B.top+n) do
		local y=40+(i-B.top-1)*ROW
		if i==B.sel then g.setColor(0.85,0.6,0.15); g.rectangle("fill",8,y,214,ROW-2) end
		g.setColor(1,1,1); g.print(B.list[i]..".txt",16,y+5)
	end
	local L=B.level
	if L then
		g.print(tostring(L.name),240,44,0,1.4)
		g.print(("%d section(s)   time %s   next: %s"):format(#L.sections,tostring(L.time),L.next=="" and "-" or tostring(L.next)),240,70)
		local y=96
		for i,S in ipairs(L.sections) do
			if y>h-110 then break end
			g.setColor(1,1,1); g.print(("Section %d  %dx%d  %s"):format(i,S.width,S.height,tostring(S.music)),240,y)
			y=y+18+preview(S,240,y+18,w-256,math.min(110,h-y-70))+10
		end
	else g.print("Nothing here yet. Press N.",240,44) end
	g.setColor(1,0.8,0.3); g.print(B.msg,12,h-60)
	local bw=w/#BUTTONS
	for i,t in ipairs(BUTTONS) do
		g.setColor(0.2,0.2,0.27); g.rectangle("fill",(i-1)*bw+2,h-38,bw-4,32)
		g.setColor(1,1,1); g.printf(t[1],(i-1)*bw,h-30,bw,"center")
	end
	if B.input then
		g.setColor(0,0,0,0.94); g.rectangle("fill",w/2-200,h/2-30,400,60)
		g.setColor(1,1,1); g.print(B.input.label.." (Enter/Esc)",w/2-190,h/2-22); g.print(B.input.text.."_",w/2-190,h/2+2)
	end
end
return B
