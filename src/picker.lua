-- Modeless, movable object/tile palette windows.
-- Palette membership is editor-only: removing an entry from a tab never removes
-- its definition from the runtime registries or from levels that already use it.
local R=require("src.res")
local O=require("src.options")
local P={}
local floor,min,max=math.floor,math.min,math.max
local CFG="assets/editor/palettes.txt"
local windows={
	Tiles={open=false,x=24,y=68,w=570,h=438,scroll=0,query="",searchFocus=false,multiSelected={}},
	NPCs={open=false,x=54,y=88,w=590,h=450,scroll=0,query="",searchFocus=false,multiSelected={}}
}
local order={"Tiles","NPCs"}
local states={}
local callback
local prompt
local press
local lastClick={}
local DOUBLE=0.32
local style={colors={},sprites={}}
local skinImages={}
local STYLE="assets/editor/window_style.txt"

local function trim(s) return tostring(s or ""):gsub("^%s+",""):gsub("%s+$","") end
local function safeName(s,default)
	s=trim(s):gsub("[%[%]=,|]",""):gsub("[\r\n]"," ")
	return s~="" and s or default
end
local function contains(x,y,r)
	return r and x>=r.x and y>=r.y and x<r.x+r.w and y<r.y+r.h
end
local function registry(kind)
	return kind=="Tiles" and R.tiles or R.npcs
end
local function ids(kind)
	if kind=="Tiles" then return R.tileList end
	local V,o=require("src.level"),{}
	for _,id in ipairs(R.npcList) do if V.visible(R.npcs[id]) then o[#o+1]=id end end
	return o
end
local function stateName(kind) return kind=="Tiles" and "tiles" or "objects" end
local function defCategory(d)
	return tostring(d.category or d.kind or d.set or "Misc."):lower()
end
local function has(list,value)
	for _,v in ipairs(list or {}) do if v==value then return true end end
	return false
end
local function addUnique(list,value)
	if value and not has(list,value) then list[#list+1]=value end
end
local function pickedCount(win)
	local count=0
	for _ in pairs(win.multiSelected or {}) do
		count=count+1
	end
	return count
end
local function countRows(list)
	local n=0; for _ in ipairs(list or {}) do n=n+1 end; return n
end

-- Palette config is a small, plain-text editor-only index. It stores item IDs,
-- not copies of definitions, so all assets remain registered by src.res.
local function parseConfig(data)
	local root,sections={},{}
	local cur=root
	for raw in (tostring(data or "").."\n"):gmatch("(.-)\n") do
		local line=raw:gsub("\r","")
		local sec=line:match("^%[([^%]]+)%]$")
		if sec then cur={}; sections[sec]=cur
		else
			local k,v=line:match("^([%w_]+)=(.*)$")
			if k then cur[k]=v end
		end
	end
	return sections
end
local function splitCSV(s)
	local out={}
	for v in tostring(s or ""):gmatch("[^,]+") do
		v=trim(v); if v~="" then out[#out+1]=v end
	end
	return out
end
local function serializeState()
	local lines={"; Custom tile/object palette layout. Removing an item here only hides it from a palette.",""}
	for _,kind in ipairs({"Tiles","NPCs"}) do
		local s=states[kind]
		local key=stateName(kind)
		lines[#lines+1]="["..key.."]"
		lines[#lines+1]="tab_count="..#s.tabs
		for ti,tab in ipairs(s.tabs) do lines[#lines+1]="tab_"..ti.."="..safeName(tab.name,"Tab "..ti) end
		lines[#lines+1]=""
		for ti,tab in ipairs(s.tabs) do
			lines[#lines+1]="["..key.."_tab_"..ti.."]"
			lines[#lines+1]="section_count="..#tab.sections
			for si,group in ipairs(tab.sections) do lines[#lines+1]="section_"..si.."="..safeName(group.name,"Section "..si) end
			lines[#lines+1]=""
			for si,group in ipairs(tab.sections) do
				lines[#lines+1]="["..key.."_tab_"..ti.."_section_"..si.."]"
				lines[#lines+1]="items="..table.concat(group.items or {},",")
				lines[#lines+1]=""
			end
		end
	end
	for _,kind in ipairs({"Tiles","NPCs"}) do
		local w=windows[kind]
		lines[#lines+1]="[window_"..stateName(kind).."]"
		lines[#lines+1]="x="..math.floor(w.x)
		lines[#lines+1]="y="..math.floor(w.y)
		lines[#lines+1]="w="..math.floor(w.w)
		lines[#lines+1]="h="..math.floor(w.h)
		lines[#lines+1]="open="..tostring(w.open)
		lines[#lines+1]=""
	end
	return table.concat(lines,"\n").."\n"
end
local function saveConfig()
	local data=serializeState()
	pcall(love.filesystem.createDirectory,"assets/editor")
	-- Keep the editable project TXT in assets/editor when running from an
	-- unpacked project; use LÖVE's writable save directory as a fallback for archives.
	local sourceOK=false
	local source=love.filesystem.getSource and love.filesystem.getSource() or nil
	if source then
		local f=io.open(source.."/"..CFG,"w")
		if f then sourceOK=f:write(data)~=nil; f:close() end
	end
	local ok,err=love.filesystem.write(CFG,data)
	if not ok and not sourceOK then print("Could not save palette layout: "..tostring(err)) end
	return ok or sourceOK
end

local function defaultState(kind)
	local s={tabs={},tabIndex=1,sectionIndex=1,tabStart=1}
	if kind=="NPCs" then
		local tab={name="SMB",sections={}}
		local names={"Enemies","Shells","Sushi","Boss","Items","Vines","Platform","Triggers","Gadgets","Misc."}
		local byName={}
		for _,name in ipairs(names) do
			local group={name=name,items={}}
			tab.sections[#tab.sections+1]=group; byName[name]=group
		end
		for _,id in ipairs(ids(kind) or {}) do
			local d=registry(kind)[id]
			local cat=defCategory(d)
			local target
			if id:lower():find("shell",1,true) or tostring(d.kind or ""):lower()=="shell" then target="Shells"
			elseif id:lower():find("vine",1,true) then target="Vines"
			elseif cat=="enemies" then target="Enemies"
			elseif cat=="bosses" then target="Boss"
			elseif cat=="items" then target="Items"
			elseif cat=="objects" then target="Platform"
			elseif cat=="triggers" then target="Triggers"
			elseif cat=="gadgets" then target="Gadgets"
			else target="Misc." end
			addUnique(byName[target].items,id)
		end
		s.tabs[1]=tab
		for _,name in ipairs({"SMB2","SMB3","SMW","Misc.","Adv."}) do
			s.tabs[#s.tabs+1]={name=name,sections={{name="Custom",items={}}}}
		end
	else
		local categories={
			{"Terrain","terrain"},{"Blocks","blocks"},{"Gadgets","gadgets"},
			{"Liquid","liquid"},{"Pipes","pipes"},{"Misc.","misc"}
		}
		for _,pair in ipairs(categories) do
			local group={name=pair[1],items={}}
			for _,id in ipairs(ids(kind) or {}) do
				local d=registry(kind)[id]
				if defCategory(d)==pair[2] or (pair[2]=="misc" and not ({terrain=true,blocks=true,gadgets=true,liquid=true,pipes=true})[defCategory(d)]) then
					group.items[#group.items+1]=id
				end
			end
			s.tabs[#s.tabs+1]={name=pair[1],sections={group}}
		end
	end
	return s
end
local function loadState(kind,sections)
	local key=stateName(kind)
	local top=sections[key]
	if not top then return defaultState(kind) end
	local n=tonumber(top.tab_count) or 0
	if n<1 or n>64 then return defaultState(kind) end
	local s={tabs={},tabIndex=1,sectionIndex=1,tabStart=1}
	for ti=1,n do
		local name=safeName(top["tab_"..ti],"Tab "..ti)
		local tabData=sections[key.."_tab_"..ti] or {}
		local sc=tonumber(tabData.section_count) or 0
		if sc<0 or sc>128 then sc=0 end
		local tab={name=name,sections={}}
		for si=1,sc do
			local secName=safeName(tabData["section_"..si],"Section "..si)
			local entry=sections[key.."_tab_"..ti.."_section_"..si] or {}
			tab.sections[#tab.sections+1]={name=secName,items=splitCSV(entry.items)}
		end
		if #tab.sections==0 then tab.sections[1]={name="Custom",items={}} end
		s.tabs[#s.tabs+1]=tab
	end
	return s
end
local function loadConfig()
	local sourceData=""
	local source=love.filesystem.getSource and love.filesystem.getSource() or nil
	if source then
		local f=io.open(source.."/"..CFG,"r")
		if f then sourceData=f:read("*a") or ""; f:close() end
	end
	-- love.filesystem.read sees the writable save-directory override first. When
	-- the game runs from a .love archive, the seed in the archive cannot be
	-- updated, so prefer the valid saved layout over that immutable seed.
	local fsData=""
	local ok,value=pcall(love.filesystem.read,CFG)
	if ok and type(value)=="string" then fsData=value end
	local function valid(data)
		local parsed=parseConfig(data)
		return parsed.tiles~=nil and parsed.objects~=nil
	end
	local data
	if valid(sourceData) then data=sourceData
	elseif valid(fsData) then data=fsData
	else data=sourceData~="" and sourceData or fsData end
	local sections=parseConfig(data)
	states.Tiles=loadState("Tiles",sections)
	states.NPCs=loadState("NPCs",sections)
	for _,kind in ipairs({"Tiles","NPCs"}) do
		local q=sections["window_"..stateName(kind)] or {}
		local w=windows[kind]
		w.x=tonumber(q.x) or w.x
		w.y=tonumber(q.y) or w.y
		w.w=tonumber(q.w) or w.w
		w.h=tonumber(q.h) or w.h
		w.open=q.open=="true"
	end
	if not sections.tiles or not sections.objects or data=="" then
		pcall(love.filesystem.createDirectory,"assets")
		pcall(love.filesystem.createDirectory,"assets/editor")
		saveConfig()
	end
end

local function parseColor(v,default)
	local a={}
	for n in tostring(v or ""):gmatch("[%d%.]+") do a[#a+1]=tonumber(n) end
	if #a>=3 then
		for i=1,3 do a[i]=max(0,min(1,a[i])) end
		return a
	end
	return default
end
local function loadStyle()
	local data=""
	local source=love.filesystem.getSource and love.filesystem.getSource() or nil
	if source then
		local f=io.open(source.."/"..STYLE,"r")
		if f then data=f:read("*a") or ""; f:close() end
	end
	if data=="" then
		local ok,v=pcall(love.filesystem.read,STYLE)
		if ok and type(v)=="string" then data=v end
	end
	local section=""; local values={}
	for line in (data.."\n"):gmatch("(.-)\n") do
		local h=line:match("^%s*%[([^%]]+)%]")
		if h then
			section=h
		else
			local k,val=line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
			if k then values[section.."."..k]=val end
		end
	end
	local defaults={
		window={0.16,0.16,0.2},title={0.2,0.35,0.6},
		panel={0.22,0.22,0.27},field={0.08,0.08,0.11},
		header={0.30,0.32,0.42},button={0.25,0.25,0.32},
		button_active={0.75,0.52,0.1},text={1,1,1},border={0.48,0.5,0.58}
	}
	style.colors={}
	for k,d in pairs(defaults) do style.colors[k]=parseColor(values["colors."..k],d) end
	style.sprites={}
	for _,k in ipairs({"window","title","panel","field","header","button","button_active"}) do
		style.sprites[k]=values["sprites."..k] or ""
	end
	skinImages={}
	for k,path in pairs(style.sprites) do
		if path~="" then
			local good,img=pcall(love.graphics.newImage,path)
			if good then skinImages[k]=img end
		end
	end
	if data=="" then
		pcall(love.filesystem.createDirectory,"assets/editor")
		local seed=[=[; Window skin. Use existing game images only; leave a sprite path blank for color rendering.
[colors]
window=0.16,0.16,0.20
title=0.20,0.35,0.60
panel=0.22,0.22,0.27
field=0.08,0.08,0.11
header=0.30,0.32,0.42
button=0.25,0.25,0.32
button_active=0.75,0.52,0.10
text=1,1,1
border=0.48,0.50,0.58
[sprites]
; Example: title=assets/backgrounds/clouds.png
window=
title=
panel=
button=
button_active=
field=
header=
]=]
		local wrote=false
		if source then
			local f=io.open(source.."/"..STYLE,"w")
			if f then f:write(seed); f:close(); wrote=true end
		end
		if not wrote then pcall(love.filesystem.write,STYLE,seed) end
	end
end
local function skinRect(g,key,r,fallback)
	local img=skinImages[key]
	if img then
		g.setColor(1,1,1)
		g.draw(img,r.x,r.y,0,r.w/img:getWidth(),r.h/img:getHeight())
	else
		g.setColor(style.colors[key] or fallback or {1,1,1})
		g.rectangle("fill",r.x,r.y,r.w,r.h,3,3)
	end
end
function P.setup(r,onPick)
	R=r or R
	callback=onPick
	if not P.ready then loadConfig(); loadStyle(); P.ready=true end
end
function P.setCallback(fn) callback=fn end
local function state(kind) return states[kind] end
local function activeTab(kind)
	local s=state(kind)
	if not s or #s.tabs==0 then return nil end
	s.tabIndex=max(1,min(#s.tabs,s.tabIndex or 1))
	return s.tabs[s.tabIndex]
end
local function activeGroup(kind)
	local s=state(kind); local tab=activeTab(kind)
	if not tab then return nil end
	s.sectionIndex=max(1,min(#tab.sections,s.sectionIndex or 1))
	return tab.sections[s.sectionIndex]
end
local function topWindow()
	for i=#order,1,-1 do
		local kind=order[i]
		if windows[kind].open then return kind end
	end
end
local function bringToFront(kind)
	for i=#order,1,-1 do
		if order[i]==kind then table.remove(order,i); break end
	end
	order[#order+1]=kind
end
function P.open(kind,onPick)
	if kind~="Tiles" and kind~="NPCs" then return end
	if onPick then callback=onPick end
	for _,k in ipairs({"Tiles","NPCs"}) do windows[k].searchFocus=false end
	windows[kind].open=true
	bringToFront(kind)
	saveConfig()
end
function P.toggle(kind,onPick)
	if kind~="Tiles" and kind~="NPCs" then return end
	if onPick then callback=onPick end
	for _,k in ipairs({"Tiles","NPCs"}) do windows[k].searchFocus=false end
	windows[kind].open=not windows[kind].open
	if windows[kind].open then bringToFront(kind) end
	saveConfig()
end
function P.close(kind)
	if kind then
		windows[kind].open=false
	else
		local k=topWindow()
		if k then windows[k].open=false end
	end
	if prompt then prompt=nil end
	saveConfig()
end
function P.active()
	return windows.Tiles.open or windows.NPCs.open
end
function P.isOpen(kind) return windows[kind] and windows[kind].open or false end
function P.setSelected(kind,id)
	if kind=="Tiles" then P.selectedTile=id else P.selectedNPC=id end
end
function P.blur()
	for _,kind in ipairs({"Tiles","NPCs"}) do windows[kind].searchFocus=false end
end
function P.wantsText()
	if prompt then return true end
	local kind=topWindow()
	return kind~=nil and windows[kind].searchFocus==true
end
function P.wantsKeys() return P.wantsText() end
function P.text(t)
	if prompt then prompt.text=prompt.text..t; return end
	local kind=topWindow(); local win=kind and windows[kind]
	if win and win.searchFocus then
		win.query=win.query..t:lower()
		win.scroll=0
	end
end
local function startPrompt(label,value,done)
	prompt={label=label,text=tostring(value or ""),done=done}
end
local function uiConfirm(k)
	return O.matches("ui_confirm",k) or (k=="kpenter" and O.get("ui_confirm")=="return")
end

-- Forward declaration: P.key can run before the search function's definition
-- is reached during file loading, but not before the module has finished loading.
local getSearchResults

function P.key(k)
	if prompt then
		if uiConfirm(k) then
			local q=prompt
			prompt=nil
			q.done(q.text)
		elseif O.matches("ui_cancel",k) then
			prompt=nil
		elseif O.matches("ui_backspace",k) then
			prompt.text=prompt.text:sub(1,-2)
		end
		return
	end

	local kind=topWindow()
	local win=kind and windows[kind]

	if win and win.searchFocus then
		if O.down("tileset_ctrl") and O.matches("tileset_select_all",k) then
			win.multiSelected={}
			for _,id in ipairs(getSearchResults(kind,win.query)) do
				win.multiSelected[id]=true
			end
		elseif O.matches("ui_cancel",k) or uiConfirm(k) then
			win.searchFocus=false
		elseif O.matches("ui_backspace",k) then
			win.query=win.query:sub(1,-2)
			win.scroll=0
		end
	elseif O.matches("ui_cancel",k) and kind then
		P.close(kind)
	end
end

getSearchResults=function(kind,query)
	local out={}
	query=(query or ""):lower()
	local terms={}
	for term in query:gmatch("%S+") do
		terms[#terms+1]=term
	end

	for _,id in ipairs(ids(kind) or {}) do
		local d=registry(kind)[id] or {}
		local hay=table.concat({
			id,
			defCategory(d),
			tostring(d.kind or ""),
			tostring(d.ai or ""),
			tostring(d.name or ""),
			tostring(d.title or ""),
			tostring(d.description or ""),
			tostring(d.type or ""),
			tostring(d.set or ""),
			tostring(d.material or ""),
			tostring(d.image or ""),
			tostring(d.action or "")
		}," "):lower()

		local matches=true
		for _,term in ipairs(terms) do
			if not hay:find(term,1,true) then
				matches=false
				break
			end
		end

		if matches then out[#out+1]=id end
	end

	return out
end

local function metrics(kind,win)
	local x,y,w,h=win.x,win.y,win.w,win.h
	local m={
		x=x,y=y,w=w,h=h,
		title={x=x,y=y,w=w,h=24},
		tabs={},buttons={},groups={},
		search={x=x+8,y=y+83,w=w-16,h=23},
		body={x=x+8,y=y+139,w=w-16,h=max(44,h-169)}
	}
	m.clearSearch={x=m.search.x+m.search.w-21,y=m.search.y+1,w=18,h=20}
	m.close={x=x+w-26,y=y+2,w=22,h=20}
	m.resize={x=x+w-18,y=y+h-18,w=16,h=16}

	local tabGap=3
	local s=state(kind); local tabs=s.tabs
	activeTab(kind)
	local visible=max(1,min(#tabs,floor((w-54+tabGap)/(62+tabGap))))
	s.tabStart=max(1,min(max(1,#tabs-visible+1),s.tabStart or 1))
	local tabAvail=w-54
	local tabWidth=max(44,floor((tabAvail-(visible-1)*tabGap)/visible))
	local tx=x+29

	m.tabPrev={x=x+7,y=y+27,w=17,h=23}
	m.tabNext={x=x+w-24,y=y+27,w=17,h=23}

	for i=s.tabStart,min(#tabs,s.tabStart+visible-1) do
		local tab=tabs[i]
		local r={x=tx,y=y+27,w=tabWidth,h=23,index=i,name=tab.name}
		m.tabs[#m.tabs+1]=r
		tx=tx+tabWidth+tabGap
	end

	local actions={
		{"Add Tab","addTab","Tab+"},
		{"Del Tab","removeTab","Tab-"},
		{"Rename Tab","renameTab","Ren"},
		{"Add Group","addGroup","Grp+"},
		{"Del Group","removeGroup","Grp-"},
		{"Rename Group","rename","GrpR"}
	}
	local gap=2
	local buttonW=(w-16-gap*5)/6

	for i,a in ipairs(actions) do
		local label=buttonW<48 and a[3] or a[1]
		m.buttons[a[2]]={
			x=x+8+(i-1)*(buttonW+gap),
			y=y+54,w=buttonW,h=23,
			label=label,fullLabel=a[1]
		}
	end

	-- Batch controls operate on search results or the current multi-selection.
	m.results=getSearchResults(kind,win.query)
	local batchGap=2
	local batchW=(w-16-batchGap*3)/4
	local selectedCount=pickedCount(win)

	m.batch={
		{action="selectResults",label="Select "..#m.results,enabled=#m.results>0},
		{action="addSelected",label="Add "..selectedCount,enabled=selectedCount>0},
		{action="addResults",label="Add all "..#m.results,enabled=win.query~="" and #m.results>0},
		{action="clearSelected",label="Clear",enabled=selectedCount>0}
	}

	for i,r in ipairs(m.batch) do
		r.x=x+8+(i-1)*(batchW+batchGap)
		r.y=y+110
		r.w=batchW
		r.h=22
	end

	local tab=activeTab(kind)
	local groups=tab and tab.sections or {}
	local groupCols=m.body.w>=460 and 2 or 1
	local groupGap=8
	local groupW=(m.body.w-groupGap*(groupCols-1))/groupCols
	local bottoms={}
	for i=1,groupCols do bottoms[i]=m.body.y end

	if win.query~="" then
		local cell=62
		local cols=max(1,floor((m.body.w-8)/cell))
		local rows=math.ceil(#m.results/cols)
		local total=rows*76+26
		m.resultPanel={
			x=m.body.x,y=m.body.y-win.scroll,
			w=m.body.w,h=max(44,total)
		}
		m.resultCells={}

		for i,id in ipairs(m.results) do
			local rx=m.body.x+4+((i-1)%cols)*cell
			local ry=m.body.y+24+floor((i-1)/cols)*76-win.scroll
			m.resultCells[#m.resultCells+1]={
				x=rx,y=ry,w=cell-4,h=56,id=id,index=i,
				add={x=rx+cell-17,y=ry+39,w=13,h=13}
			}
		end
	else
		for gi,group in ipairs(groups) do
			local col=(gi-1)%groupCols+1
			local cols=max(1,floor((groupW-12)/36))
			local rows=math.ceil(#(group.items or {})/cols)
			local gh=26+max(1,rows)*36+6
			local gx=m.body.x+(col-1)*(groupW+groupGap)
			local gy=bottoms[col]
			local gr={
				x=gx,y=gy-win.scroll,w=groupW,h=gh,
				index=gi,name=group.name,
				header={x=gx,y=gy-win.scroll,w=groupW,h=22},
				cells={},section=group
			}

			for ii,id in ipairs(group.items or {}) do
				local cx=gx+6+((ii-1)%cols)*36
				local cy=gy+26+floor((ii-1)/cols)*36-win.scroll
				gr.cells[#gr.cells+1]={x=cx,y=cy,w=33,h=33,id=id,index=ii}
			end

			m.groups[#m.groups+1]=gr
			bottoms[col]=gy+gh+8
		end

		m.contentHeight=max(unpack(bottoms))-m.body.y
	end

	return m
end

local function clampWindow(win)
	local sw,sh=love.graphics.getDimensions()
	local maxW,maxH=max(1,sw-8),max(1,sh-42)
	local minW,minH=min(280,maxW),min(220,maxH)
	win.w=max(minW,min(maxW,tonumber(win.w) or 520))
	win.h=max(minH,min(maxH,tonumber(win.h) or 400))
	win.x=max(4,min(max(4,sw-win.w-4),tonumber(win.x) or 24))
	win.y=max(34,min(max(34,sh-win.h-4),tonumber(win.y) or 68))
end

local function addToGroup(kind,id,ti,si)
	local s=state(kind)
	local tab=s.tabs[ti or s.tabIndex or 1]
	if not tab then return false end

	local group=tab.sections[si or s.sectionIndex or 1]
	if not group then
		group={name="Custom",items={}}
		tab.sections[#tab.sections+1]=group
	end

	if not has(group.items,id) then group.items[#group.items+1]=id end
	s.sectionIndex=si or s.sectionIndex or 1
	saveConfig()
	return true
end

-- Add a list of registered definitions to the selected section.
-- Existing entries are skipped and the layout is saved only once.
local function addManyToGroup(kind,list)
	local s=state(kind)
	local tab=s and s.tabs[s.tabIndex or 1]
	if not tab then return 0 end

	if #tab.sections==0 then
		tab.sections[1]={name="Custom",items={}}
	end

	local sectionIndex=max(1,min(#tab.sections,s.sectionIndex or 1))
	local group=tab.sections[sectionIndex]
	group.items=group.items or {}
	s.sectionIndex=sectionIndex

	local existing={}
	for _,id in ipairs(group.items) do
		existing[id]=true
	end

	local added=0
	for _,id in ipairs(list or {}) do
		if registry(kind)[id] and not existing[id] then
			group.items[#group.items+1]=id
			existing[id]=true
			added=added+1
		end
	end

	if added>0 then saveConfig() end
	return added
end

local function removeFromGroup(kind,id,tabIndex,groupIndex)
	local s=state(kind)
	local tab=s.tabs[tabIndex]
	local group=tab and tab.sections[groupIndex]
	if not group then return end
	for i=#group.items,1,-1 do
		if group.items[i]==id then table.remove(group.items,i) end
	end
	saveConfig()
end
local function reorder(list,from,to)
	if not from or not to or from==to or not list[from] then return end
	local v=table.remove(list,from)
	table.insert(list,max(1,min(#list+1,to)),v)
end
local function selectItem(kind,id)
	if callback then callback(kind,id) end
end

function P.mouse(mx,my,b)
	if prompt then return true end

	for oi=#order,1,-1 do
		local kind=order[oi]
		local win=windows[kind]

		if win.open then
			clampWindow(win)
			local m=metrics(kind,win)
			local inWindow=contains(mx,my,{x=win.x,y=win.y,w=win.w,h=win.h})

			if inWindow then
				bringToFront(kind)

				if b==2 then
					for _,gr in ipairs(contains(mx,my,m.body) and m.groups or {}) do
						for _,cell in ipairs(gr.cells) do
							if contains(mx,my,cell) then
								removeFromGroup(kind,cell.id,state(kind).tabIndex,gr.index)
								return true
							end
						end
					end
				end

				if contains(mx,my,m.close) and b==1 then
					win.open=false
					saveConfig()
					return true
				end
				if contains(mx,my,m.resize) and b==1 then
					win.resize={mx,my,win.w,win.h}
					return true
				end
				if contains(mx,my,m.title) and b==1 then
					win.drag={mx-win.x,my-win.y}
					win.searchFocus=false
					return true
				end
				if contains(mx,my,m.clearSearch) and b==1 then
					win.query=""
					win.scroll=0
					win.searchFocus=true
					return true
				end
				if contains(mx,my,m.search) and b==1 then
					win.searchFocus=true
					return true
				end

				win.searchFocus=false

				if b==1 and m.tabPrev and contains(mx,my,m.tabPrev) then
					state(kind).tabStart=max(1,(state(kind).tabStart or 1)-1)
					return true
				end
				if b==1 and m.tabNext and contains(mx,my,m.tabNext) then
					state(kind).tabStart=min(
						max(1,#state(kind).tabs-#m.tabs+1),
						(state(kind).tabStart or 1)+1
					)
					return true
				end

				for _,tabRect in ipairs(m.tabs) do
					if contains(mx,my,tabRect) and b==1 then
						local stamp=love.timer.getTime()

						if lastClick.kind==kind and lastClick.tab==tabRect.index and stamp-lastClick.time<DOUBLE then
							local index=tabRect.index
							startPrompt("Rename tab",state(kind).tabs[index].name,function(v)
								state(kind).tabs[index].name=safeName(v,"Tab "..index)
								saveConfig()
							end)
							lastClick={}
						else
							state(kind).tabIndex=tabRect.index
							state(kind).sectionIndex=1
							win.scroll=0
							win.dragTab={index=tabRect.index,startX=mx,startY=my}
							lastClick={kind=kind,tab=tabRect.index,time=stamp}
						end

						win.searchFocus=false
						return true
					end
				end

				for action,r in pairs(m.buttons) do
					if contains(mx,my,r) and b==1 then
						local s=state(kind)
						local tab=activeTab(kind)

						if action=="addTab" then
							local name="New Tab"
							local n=1
							while true do
								local found=false
								for _,t in ipairs(s.tabs) do
									if t.name==name.." "..n then found=true end
								end
								if not found then break end
								n=n+1
							end
							s.tabs[#s.tabs+1]={
								name=name.." "..n,
								sections={{name="Custom",items={}}}
							}
							s.tabIndex=#s.tabs
							s.sectionIndex=1
							s.tabStart=#s.tabs
							win.scroll=0
							saveConfig()

						elseif action=="removeTab" then
							if #s.tabs>1 then
								table.remove(s.tabs,s.tabIndex)
								s.tabIndex=max(1,min(#s.tabs,s.tabIndex))
								s.sectionIndex=1
								win.scroll=0
								saveConfig()
							end

						elseif action=="addGroup" then
							local n=#tab.sections+1
							tab.sections[#tab.sections+1]={
								name="New Section "..n,
								items={}
							}
							s.sectionIndex=#tab.sections
							win.scroll=0
							saveConfig()

						elseif action=="removeGroup" then
							if #tab.sections>0 then
								table.remove(tab.sections,s.sectionIndex)
								s.sectionIndex=max(1,min(max(1,#tab.sections),s.sectionIndex))
								win.scroll=0
								saveConfig()
							end

						elseif action=="renameTab" then
							local index=s.tabIndex
							startPrompt("Rename tab",tab.name,function(v)
								tab.name=safeName(v,"Tab "..index)
								saveConfig()
							end)

						elseif action=="rename" then
							local index=s.sectionIndex
							local group=tab.sections[index]
							if group then
								startPrompt("Rename section",group.name,function(v)
									group.name=safeName(v,"Section "..index)
									saveConfig()
								end)
							end
						end

						return true
					end
				end

				-- Batch controls.
				for _,r in ipairs(m.batch or {}) do
					if contains(mx,my,r) and b==1 then
						if not r.enabled then return true end

						if r.action=="selectResults" then
							win.multiSelected={}
							for _,id in ipairs(m.results or {}) do
								win.multiSelected[id]=true
							end

						elseif r.action=="addSelected" then
							local list={}
							for _,id in ipairs(ids(kind) or {}) do
								if win.multiSelected and win.multiSelected[id] then
									list[#list+1]=id
								end
							end
							addManyToGroup(kind,list)

						elseif r.action=="addResults" then
							addManyToGroup(kind,m.results or {})

						elseif r.action=="clearSelected" then
							win.multiSelected={}
						end

						return true
					end
				end

				if not contains(mx,my,m.body) then return true end

				if win.query~="" then
					for _,cell in ipairs(m.resultCells or {}) do
						if contains(mx,my,cell.add) and b==1 then
							addToGroup(kind,cell.id)
							return true
						end

						if contains(mx,my,cell) and b==1 then
							win.multiSelected=win.multiSelected or {}

							local additive=O.down("tileset_shift") or O.down("tileset_ctrl")

							if additive then
								if win.multiSelected[cell.id] then
									win.multiSelected[cell.id]=nil
								else
									win.multiSelected[cell.id]=true
								end
							else
								win.multiSelected={[cell.id]=true}
							end

							selectItem(kind,cell.id)

							-- Preserve the original drag-to-add behavior for regular clicks.
							if not additive then
								press={
									type="searchItem",
									kind=kind,
									id=cell.id,
									x=mx,
									y=my,
									moved=false
								}
							end

							return true
						end
					end
				else
					for _,gr in ipairs(m.groups) do
						if contains(mx,my,gr.header) and b==1 then
							local stamp=love.timer.getTime()
							local key=kind..":"..state(kind).tabIndex..":"..gr.index

							if lastClick.group==key and stamp-lastClick.time<DOUBLE then
								local index=gr.index
								startPrompt("Rename section",gr.section.name,function(v)
									gr.section.name=safeName(v,"Section "..index)
									saveConfig()
								end)
								lastClick={}
							else
								state(kind).sectionIndex=gr.index
								press={
									type="group",
									kind=kind,
									fromTab=state(kind).tabIndex,
									fromGroup=gr.index,
									x=mx,y=my,
									moved=false
								}
								lastClick={group=key,time=stamp}
							end
							return true
						end

						for _,cell in ipairs(gr.cells) do
							if contains(mx,my,cell) and b==1 then
								selectItem(kind,cell.id)
								press={
									type="item",
									kind=kind,
									id=cell.id,
									fromTab=state(kind).tabIndex,
									fromGroup=gr.index,
									fromIndex=cell.index,
									x=mx,y=my,
									moved=false
								}
								return true
							end
						end

						if contains(mx,my,gr) and b==1 then
							state(kind).sectionIndex=gr.index
							if press then press.targetGroup=gr.index end
							return true
						end
					end
				end

				-- Clicks on empty window space still belong to the floating palette.
				win.searchFocus=false
				return true
			end
		end
	end

	P.blur()
	return false
end

local function findDropGroup(kind,mx,my)
	local win=windows[kind]
	local m=metrics(kind,win)
	if not contains(mx,my,m.body) then return end
	for _,gr in ipairs(m.groups) do
		if contains(mx,my,gr) then return gr end
	end
end

function P.release(mx,my,b)
	if b~=1 then return end

	for _,kind in ipairs({"Tiles","NPCs"}) do
		local win=windows[kind]
		local moved=win.drag~=nil
		local resized=win.resize~=nil

		if win.drag then win.drag=nil end
		if win.resize then win.resize=nil end
		if moved or resized then saveConfig() end

		if win.dragTab then
			local drag=win.dragTab
			win.dragTab=nil

			if math.abs(mx-drag.startX)>12 or math.abs(my-drag.startY)>8 then
				local m=metrics(kind,win)
				local target
				for _,r in ipairs(m.tabs) do
					if contains(mx,my,r) then target=r.index end
				end

				if target then
					local s=state(kind)
					local selected=s.tabs[s.tabIndex]
					reorder(s.tabs,drag.index,target)

					for i,tab in ipairs(s.tabs) do
						if tab==selected then s.tabIndex=i; break end
					end
					saveConfig()
				end
			end
		end
	end

	if press then
		local p=press
		press=nil

		local win=windows[p.kind]
		local m=metrics(p.kind,win)
		local droppedTab

		for _,r in ipairs(m.tabs) do
			if contains(mx,my,r) then droppedTab=r.index end
		end

		if p.type=="searchItem" and p.moved then
			local target=findDropGroup(p.kind,mx,my)
			local s=state(p.kind)

			if target then
				if not has(target.section.items,p.id) then
					target.section.items[#target.section.items+1]=p.id
				end
				s.sectionIndex=target.index
				saveConfig()

			elseif droppedTab then
				local dest=s.tabs[droppedTab]
				if dest then
					if #dest.sections==0 then
						dest.sections[1]={name="Custom",items={}}
					end
					local group=dest.sections[1]
					if not has(group.items,p.id) then
						group.items[#group.items+1]=p.id
					end
					s.tabIndex,s.sectionIndex=droppedTab,1
					saveConfig()
				end

			elseif contains(mx,my,m.body) then
				-- Search replaces the section grid, so dropping into its body adds
				-- the result to the currently selected section via the plus action.
				addToGroup(p.kind,p.id)
			end
		end

		if p.type=="item" and p.moved then
			local target=findDropGroup(p.kind,mx,my)
			local s=state(p.kind)
			local sourceTab=s.tabs[p.fromTab]
			local source=sourceTab and sourceTab.sections[p.fromGroup]

			if source and target then
				for i=#source.items,1,-1 do
					if source.items[i]==p.id then table.remove(source.items,i) end
				end

				local dest=target.section
				if not has(dest.items,p.id) then
					local insertAt=#dest.items+1
					for _,cell in ipairs(target.cells) do
						if mx<cell.x+cell.w/2 and my<cell.y+cell.h/2 then
							insertAt=cell.index
							break
						end
					end
					table.insert(dest.items,max(1,min(#dest.items+1,insertAt)),p.id)
				end

				s.sectionIndex=target.index
				saveConfig()

			elseif source and droppedTab then
				for i=#source.items,1,-1 do
					if source.items[i]==p.id then table.remove(source.items,i) end
				end

				local destTab=s.tabs[droppedTab]
				if destTab then
					if #destTab.sections==0 then
						destTab.sections[1]={name="Custom",items={}}
					end
					local dest=destTab.sections[1]
					if not has(dest.items,p.id) then
						dest.items[#dest.items+1]=p.id
					end
					s.tabIndex,s.sectionIndex=droppedTab,1
					saveConfig()
				end
			end
		end

		if p.type=="group" and p.moved then
			local s=state(p.kind)
			local sourceTab=s.tabs[p.fromTab]
			local targetGroup

			for _,gr in ipairs(m.groups) do
				if contains(mx,my,gr.header) then targetGroup=gr.index end
			end

			if sourceTab and targetGroup then
				reorder(sourceTab.sections,p.fromGroup,targetGroup)
				s.sectionIndex=targetGroup
				saveConfig()

			elseif sourceTab and droppedTab and droppedTab~=p.fromTab then
				local group=table.remove(sourceTab.sections,p.fromGroup)
				local dest=s.tabs[droppedTab]

				if dest and group then
					dest.sections[#dest.sections+1]=group
					if #sourceTab.sections==0 then
						sourceTab.sections[1]={name="Custom",items={}}
					end
					s.tabIndex,s.sectionIndex=droppedTab,#dest.sections
					saveConfig()
				end
			end
		end
	end
end

function P.update()
	local mx,my=love.mouse.getPosition()

	for _,kind in ipairs(order) do
		local win=windows[kind]
		if win.open then
			clampWindow(win)

			if win.drag and love.mouse.isDown(1) then
				win.x,win.y=mx-win.drag[1],my-win.drag[2]
				clampWindow(win)
			end

			if win.resize and love.mouse.isDown(1) then
				win.w=max(280,win.resize[3]+mx-win.resize[1])
				win.h=max(220,win.resize[4]+my-win.resize[2])
				clampWindow(win)
			elseif win.resize then
				win.resize=nil
				saveConfig()
			end
		end
	end

	if press and love.mouse.isDown(1) then
		if math.abs(mx-press.x)+math.abs(my-press.y)>8 then
			press.moved=true
		end
	end
end

function P.wheel(y)
	local mx,my=love.mouse.getPosition()

	for i=#order,1,-1 do
		local kind=order[i]
		local win=windows[kind]

		if win.open then
			local m=metrics(kind,win)
			if contains(mx,my,m.body) then
				local maxScroll
				if win.query~="" then
					maxScroll=max(0,(m.resultPanel.h-m.body.h))
				else
					maxScroll=max(0,(m.contentHeight or 0)-m.body.h)
				end
				win.scroll=max(0,min(maxScroll,win.scroll-y*34))
				return true
			end

			if contains(mx,my,{x=win.x,y=win.y,w=win.w,h=win.h}) then return true end
		end
	end

	return false
end

local function drawButton(g,r,label,active,enabled)
	enabled=enabled~=false
	local skin=active and "button_active" or (enabled and "button" or "panel")
	skinRect(g,skin,r)
	g.setColor(style.colors.border)
	g.rectangle("line",r.x,r.y,r.w,r.h,3,3)
	g.setColor(enabled and style.colors.text or {0.48,0.47,0.58})
	g.setScissor(r.x+1,r.y+1,r.w-2,r.h-2)
	g.printf(label,r.x+2,r.y+5,r.w-4,"center")
	g.setScissor()
end

local function drawIcon(g,kind,id,r,selected,hover,searchResult,multiSelected)
	g.setColor(hover and {0.8,0.78,0.98} or {0.91,0.9,0.98})
	g.rectangle("fill",r.x,r.y,r.w,r.h,2,2)

	g.setColor(selected and {0.76,0.3,0.1} or {0.48,0.44,0.7})
	g.rectangle("line",r.x,r.y,r.w,r.h,2,2)

	local d=registry(kind)[id]
	if d and d.img and d.quads and d.quads[1] then
		local size=min(r.w-7,r.h-7)
		local scale=size/max(d.fw or 16,d.fh or 16)
		g.setColor(1,1,1)
		g.draw(
			d.img,d.quads[1],
			r.x+r.w/2-(d.fw or 16)*scale/2,
			r.y+r.h/2-(d.fh or 16)*scale/2,
			0,scale
		)
	else
		g.setColor(0.23,0.2,0.4)
		g.printf(id,r.x+2,r.y+r.h/2-6,r.w-4,"center")
	end

	if searchResult then
		local a={x=r.x+r.w-13,y=r.y+r.h-13,w=12,h=12}
		g.setColor(0.38,0.67,0.42)
		g.rectangle("fill",a.x,a.y,a.w,a.h,2,2)
		g.setColor(1,1,1)
		g.printf("+",a.x,a.y-1,a.w,"center")
	end

	if multiSelected then
		local bx,by=r.x+3,r.y+3
		g.setColor(0.18,0.4,0.85)
		g.rectangle("fill",bx,by,12,12,2,2)
		g.setColor(1,1,1)
		g.setLineWidth(2)
		g.line(bx+2,by+6,bx+5,by+9,bx+10,by+2)
		g.setLineWidth(1)
	end
end

local function drawWindow(kind)
	local win=windows[kind]
	clampWindow(win)
	local m=metrics(kind,win)
	local g=love.graphics

	-- old-editor / screenshot-inspired light lavender catalogue window
	skinRect(g,"window",{x=win.x,y=win.y,w=win.w,h=win.h})
	g.setColor(style.colors.border)
	g.setLineWidth(2)
	g.rectangle("line",win.x,win.y,win.w,win.h,4,4)
	g.setLineWidth(1)

	skinRect(g,"title",m.title)
	g.setColor(style.colors.text)
	g.print(kind=="Tiles" and "Tiles" or "Objects / NPCs",win.x+10,win.y+5)
	drawButton(g,m.close,"×",false)

	for _,r in ipairs(m.tabs) do
		drawButton(g,r,"",state(kind).tabIndex==r.index)
		g.setColor(style.colors.text)
		g.setScissor(r.x+3,r.y+2,r.w-6,r.h-4)
		local label=state(kind).tabs[r.index].name
		while g.getFont():getWidth(label)>r.w-10 and #label>3 do
			label=label:sub(1,-2)
		end
		if label~=state(kind).tabs[r.index].name then
			label=label:sub(1,-2).."…"
		end
		g.printf(label,r.x+4,r.y+5,r.w-8,"center")
		g.setScissor()
	end

	if m.tabPrev then
		drawButton(g,m.tabPrev,"‹",false)
		drawButton(g,m.tabNext,"›",false)
	end

	skinRect(g,"panel",m.search)
	g.setColor(style.colors.border)
	g.rectangle("line",m.search.x,m.search.y,m.search.w,m.search.h,3,3)
	g.setColor(style.colors.text)

	local promptText=win.query~="" and win.query or "Search all "..(kind=="Tiles" and "tiles" or "objects").."..."
	g.setScissor(m.search.x+4,m.search.y+2,m.search.w-27,m.search.h-4)
	g.print(promptText..(win.searchFocus and "_" or ""),m.search.x+6,m.search.y+5)
	g.setScissor()

	if win.query~="" then drawButton(g,m.clearSearch,"×",false) end

	for action,r in pairs(m.buttons) do
		drawButton(g,r,r.label,false)
	end
	for _,r in ipairs(m.batch or {}) do
		drawButton(g,r,r.label,false,r.enabled)
	end

	skinRect(g,"panel",m.body)
	g.setColor(style.colors.border)
	g.rectangle("line",m.body.x,m.body.y,m.body.w,m.body.h)
	g.setScissor(m.body.x+1,m.body.y+1,m.body.w-2,m.body.h-2)

	local mx,my=love.mouse.getPosition()

	if win.query~="" then
		if #(m.results or {})==0 then
			g.setColor(0.2,0.18,0.34)
			g.print(
				"No definitions match. Search checks every registered asset, including items not present in a tab.",
				m.body.x+10,m.body.y+12
			)
		else
			for _,cell in ipairs(m.resultCells or {}) do
				local picked=(kind=="Tiles" and P.selectedTile==cell.id)
					or (kind=="NPCs" and P.selectedNPC==cell.id)

				drawIcon(
					g,kind,cell.id,cell,
					picked,
					contains(mx,my,cell),
					false,
					win.multiSelected and win.multiSelected[cell.id]
				)

				local a=cell.add
				g.setColor(0.34,0.62,0.38)
				g.rectangle("fill",a.x,a.y,a.w,a.h,2,2)
				g.setColor(1,1,1)
				g.printf("+",a.x,a.y-1,a.w,"center")

				local sx,sy=max(cell.x,m.body.x+1),max(cell.y+cell.h-10,m.body.y+1)
				local ex,ey=min(cell.x+cell.w,m.body.x+m.body.w-1),min(cell.y+cell.h,m.body.y+m.body.h-1)

				if ex>sx and ey>sy then
					g.setColor(0.18,0.16,0.34)
					g.setScissor(sx,sy,ex-sx,ey-sy)
					g.printf(cell.id:match("[^:]+$") or cell.id,cell.x,cell.y+cell.h-10,cell.w,"center")
				end

				g.setScissor(m.body.x+1,m.body.y+1,m.body.w-2,m.body.h-2)
			end

			g.setColor(0.2,0.18,0.34)
			g.print(
				"Shift/Ctrl-click: multi-select · Ctrl+A: select all matching results",
				m.body.x+8,m.body.y+m.body.h-17
			)
		end
	else
		for _,gr in ipairs(m.groups) do
			local active=state(kind).sectionIndex==gr.index
			g.setColor(active and {0.78,0.75,0.96} or {0.84,0.83,0.95})
			g.rectangle("fill",gr.x,gr.y,gr.w,gr.h,3,3)
			g.setColor(0.49,0.46,0.72)
			g.rectangle("line",gr.x,gr.y,gr.w,gr.h,3,3)
			g.setColor(active and {0.51,0.48,0.82} or {0.7,0.68,0.87})
			g.rectangle("fill",gr.header.x,gr.header.y,gr.header.w,gr.header.h)

			local sx,sy=max(gr.x+5,m.body.x+1),max(gr.y+2,m.body.y+1)
			local ex,ey=min(gr.x+gr.w-5,m.body.x+m.body.w-1),min(gr.y+gr.header.h-2,m.body.y+m.body.h-1)

			if ex>sx and ey>sy then
				g.setColor(style.colors.text)
				g.setScissor(sx,sy,ex-sx,ey-sy)
				g.printf(gr.name,gr.x+6,gr.y+5,gr.w-12,"left")
			end

			g.setScissor(m.body.x+1,m.body.y+1,m.body.w-2,m.body.h-2)

			for _,cell in ipairs(gr.cells) do
				local picked=(kind=="Tiles" and P.selectedTile==cell.id)
					or (kind=="NPCs" and P.selectedNPC==cell.id)
				drawIcon(g,kind,cell.id,cell,picked,contains(mx,my,cell),false)
			end

			if #gr.cells==0 then
				g.setColor(0.35,0.32,0.56)
				g.print("Empty section · add items with Search",gr.x+8,gr.y+30)
			end
		end

		if #m.groups==0 then
			g.setColor(0.2,0.18,0.34)
			g.print("Add a section with +Group, then use Search to populate it.",m.body.x+10,m.body.y+12)
		end
	end

	g.setScissor()
	g.setColor(style.colors.text)
	g.setColor(style.colors.border)
	g.rectangle("fill",m.resize.x+5,m.resize.y+5,9,9)
	g.setColor(style.colors.text)

	local footer="Shift/Ctrl-click or Ctrl+A: multi-select · Add buttons insert into active section"
	g.setScissor(win.x+8,win.y+win.h-19,win.w-28,14)
	g.print(footer,win.x+10,win.y+win.h-16)
	g.setScissor()

	if press and press.kind==kind and (press.type=="item" or press.type=="searchItem") and press.moved then
		g.setColor(0.12,0.1,0.25,0.75)
		g.print("Moving: "..press.id,mx+12,my+8)
	end
end

function P.draw()
	for _,kind in ipairs(order) do
		if windows[kind].open then drawWindow(kind) end
	end

	if prompt then
		local g=love.graphics
		local w,h=g.getDimensions()
		local pw=min(380,w-16)
		local px=(w-pw)/2

		g.setColor(0.05,0.04,0.12,0.94)
		g.rectangle("fill",px,h/2-34,pw,68,4,4)
		g.setColor(1,1,1)
		g.setScissor(px+10,h/2-30,pw-20,60)
		g.print(prompt.label.." (Enter / Esc)",px+12,h/2-24)
		g.print(prompt.text.."_",px+12,h/2+2)
		g.setScissor()
	end
end

function P.refresh()
	-- Re-read both layout and skin TXT files during the editor's global reload.
	-- UI edits are saved immediately, so this also safely applies manual TXT edits.
	loadConfig()
	loadStyle()

	-- The live registry is authoritative. Prune only entries whose definitions
	-- were actually deleted; user-hidden entries remain registered and searchable.
	local changed=false
	for _,kind in ipairs({"Tiles","NPCs"}) do
		local s=state(kind)
		for _,tab in ipairs(s.tabs) do
			for _,group in ipairs(tab.sections) do
				for i=#group.items,1,-1 do
					if not registry(kind)[group.items[i]] then
						table.remove(group.items,i)
						changed=true
					end
				end
			end
		end
		windows[kind].scroll=0
	end

	if P.selectedTile and not R.tiles[P.selectedTile] then P.selectedTile=nil end
	if P.selectedNPC and not R.npcs[P.selectedNPC] then P.selectedNPC=nil end

	if changed then saveConfig() end
end

return P