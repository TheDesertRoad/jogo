local R=require("src.res")
local O={sel=1,top=1,keys={},custom={},sizes={"768x720","640x480","1280x720","1920x1080"},size="768x720",full=0,music=8,sfx=8}

local BINDINGS={
	{"left","Game: Move left","left"},
	{"right","Game: Move right","right"},
	{"up","Game: Move up","up"},
	{"down","Game: Move down","down"},
	{"jump","Game: Jump","z"},
	{"run","Game: Run / hold item / fire","x"},
	{"reserve","Game: Use reserve item","lshift"},
	{"twirl","Game: Twirl / dismount","a"},

	{"global_editor","Global: Open editor","f1"},
	{"global_world_editor","Global: Open world editor","f2"},
	{"global_reload","Global: Reload assets","f5"},
	{"global_options","Global: Open options","o"},
	{"global_start","Global: Start game","return"},
	{"global_back","Global: Back / exit","escape"},

	{"browser_up","Browser: Previous level","up"},
	{"browser_down","Browser: Next level","down"},
	{"browser_select","Browser: Edit level","return"},
	{"browser_back","Browser: Return to title","escape"},
	{"browser_new","Browser: New level","n"},
	{"browser_duplicate","Browser: Duplicate level","d"},
	{"browser_rename","Browser: Rename level","r"},
	{"browser_delete","Browser: Delete level","delete"},
	{"browser_title","Browser: Open title screen","f1"},

	{"options_up","Options: Move up","up"},
	{"options_down","Options: Move down","down"},
	{"options_left","Options: Move left","left"},
	{"options_right","Options: Move right","right"},
	{"options_confirm","Options: Confirm / rebind","return"},
	{"options_back","Options: Exit menu","escape"},

	{"ui_up","Panels: Move up","up"},
	{"ui_down","Panels: Move down","down"},
	{"ui_confirm","Panels: Confirm","return"},
	{"ui_cancel","Panels: Cancel / close","escape"},
	{"ui_backspace","Panels: Delete text","backspace"},

	{"editor_move_left","Editor: Scroll left","left"},
	{"editor_move_right","Editor: Scroll right","right"},
	{"editor_move_up","Editor: Scroll up","up"},
	{"editor_move_down","Editor: Scroll down","down"},
	{"editor_fast","Editor: Fast scrolling","lshift"},
	{"editor_ctrl","Editor: Control modifier","lctrl"},
	{"editor_snap","Editor: Line snapping modifier","lshift"},
	{"editor_pan","Editor: Pan canvas while dragging","space"},
	{"editor_palette","Editor: Open object/tile palette","space"},
	{"editor_layer_down","Editor: Previous layer",","},
	{"editor_layer_up","Editor: Next layer","."},

	{"editor_tool_paint","Editor: Paint tool","1"},
	{"editor_tool_erase","Editor: Erase tool","2"},
	{"editor_tool_box","Editor: Box tool","3"},
	{"editor_tool_fill","Editor: Fill tool","4"},
	{"editor_tool_select","Editor: Select tool","5"},
	{"editor_tool_copy","Editor: Copy tool","6"},
	{"editor_tool_line","Editor: Collision line tool","7"},

	{"editor_undo","Editor: Undo","z"},
	{"editor_redo","Editor: Redo","y"},
	{"editor_save","Editor: Save (Ctrl + key)","s"},
	{"editor_paste","Editor: Paste (Ctrl + key)","v"},
	{"editor_copy","Editor: Copy shortcut (Ctrl + key)","c"},
	{"editor_grid","Editor: Change grid size","g"},
	{"editor_minimap","Editor: Toggle minimap","m"},
	{"editor_effects","Editor: Toggle effects preview","v"},
	{"editor_foreground","Editor: Toggle foreground painting","b"},
	{"editor_inspect","Editor: Inspect selected object","return"},
	{"editor_help","Editor: Toggle help","h"},
	{"editor_test_here","Editor: Test from cursor","f"},
	{"editor_delete","Editor: Delete selection","delete"},
	{"editor_search","Editor: Search assets","/"},
	{"editor_save_alt","Editor: Save shortcut","f2"},
	{"editor_new_level","Editor: Create level","f3"},
	{"editor_prev_level","Editor: Previous level","pageup"},
	{"editor_next_level","Editor: Next level","pagedown"},
	{"editor_path","Editor: Set path name","t"},
	{"editor_start_point","Editor: Set player start point","p"},

	{"tileset_close","Tileset: Close editor","escape"},
	{"tileset_left","Tileset: Previous material","left"},
	{"tileset_right","Tileset: Next material","right"},
	{"tileset_up","Tileset: Previous tile","up"},
	{"tileset_down","Tileset: Next tile","down"},
	{"tileset_ctrl","Tileset: Control modifier","lctrl"},
	{"tileset_shift","Tileset: Shift modifier","lshift"},
	{"tileset_select_all","Tileset: Select all (Ctrl + key)","a"},
	{"tileset_save","Tileset: Save (Ctrl + key)","s"},
	{"tileset_copy","Tileset: Copy properties (Ctrl + key)","c"},
	{"tileset_paste","Tileset: Paste properties (Ctrl + key)","v"}
}

local DEFAULTS={}
local ITEMS={}

for _,b in ipairs(BINDINGS) do
	DEFAULTS[b[1]]=b[3]
	ITEMS[#ITEMS+1]={id=b[1],label=b[2],kind="bind"}
end

ITEMS[#ITEMS+1]={id="music",label="Audio: Music volume",kind="setting"}
ITEMS[#ITEMS+1]={id="sfx",label="Audio: Sound volume",kind="setting"}
ITEMS[#ITEMS+1]={id="size",label="Display: Resolution",kind="setting"}
ITEMS[#ITEMS+1]={id="full",label="Display: Fullscreen",kind="setting"}
ITEMS[#ITEMS+1]={id="back",label="Return to title",kind="back"}

O.defaults=DEFAULTS

local function get(id)
	return tostring(O.keys[id] or DEFAULTS[id] or "")
end

function O.get(id)
	return get(id)
end

function O.matches(id,k)
	return get(id)==k
end

function O.down(id)
	local k=get(id)
	return k~="" and love.keyboard.isDown(k)
end

local function apply()
	O.music=math.max(0,math.min(10,tonumber(O.music) or 8))
	O.sfx=math.max(0,math.min(10,tonumber(O.sfx) or 8))
	R.vol={music=O.music/10,sfx=O.sfx/10}
	if R.source then R.source:setVolume(R.vol.music) end
end

local function window()
	local w,h=tostring(O.size or ""):match("(%d+)x(%d+)")
	if w and h then love.window.setMode(tonumber(w),tonumber(h),{resizable=true,fullscreen=O.full==1}) end
end

local function save()
	local t={}
	for _,b in ipairs(BINDINGS) do
		if b[1]~="twirl" or O.custom.twirl then
			t[#t+1]=b[1].."="..get(b[1])
		end
	end
	for _,k in ipairs({"size","full","music","sfx"}) do
		t[#t+1]=k.."="..O[k]
	end
	love.filesystem.write("settings.txt",table.concat(t,"\n"))
end

function O.load()
	O.keys={}
	O.custom={}

	for id,value in pairs(DEFAULTS) do
		O.keys[id]=value
	end
	O.music,O.sfx,O.size,O.full=8,8,"768x720",0

	local resize=false
	local config
	if love.filesystem.getInfo("assets/config.txt") then
		local ok,cfg=pcall(R.parse,"assets/config.txt")
		if ok then config=cfg end
	end
	for _,s in ipairs((config and config.sections) or {}) do
		if s.id=="keys" then
			for _,b in ipairs(BINDINGS) do
				if s[b[1]]~=nil and tostring(s[b[1]])~="" then
					O.keys[b[1]]=tostring(s[b[1]])
					if b[1]=="twirl" then O.custom.twirl=true end
				end
			end
		elseif s.id=="options" then
			if tonumber(s.music) then O.music=math.max(0,math.min(10,tonumber(s.music))) end
			if tonumber(s.sfx) then O.sfx=math.max(0,math.min(10,tonumber(s.sfx))) end
			if s.size~=nil and tostring(s.size):match("^%d+x%d+$") then
				if tostring(s.size)~=O.size then resize=true end
				O.size=tostring(s.size)
			end
			if tonumber(s.full) then
				local f=tonumber(s.full)
				if f~=O.full then resize=true end
				O.full=f
			end
		end
	end

	-- settings.txt (written by the Options menu in the save folder) wins last.
	if love.filesystem.getInfo("settings.txt") then
		local s=R.parse("settings.txt")

		for _,b in ipairs(BINDINGS) do
			if s[b[1]]~=nil and tostring(s[b[1]])~="" then
				O.keys[b[1]]=tostring(s[b[1]])
				if b[1]=="twirl" then O.custom.twirl=true end
			end
		end

		if tonumber(s.music) then O.music=math.max(0,math.min(10,tonumber(s.music))) end
		if tonumber(s.sfx) then O.sfx=math.max(0,math.min(10,tonumber(s.sfx))) end
		if s.size~=nil and tostring(s.size):match("^%d+x%d+$") then O.size=tostring(s.size) end
		if tonumber(s.full) then O.full=tonumber(s.full) end

		window()
	elseif resize then
		window()
	end

	apply()
end

function O.key(k)
	local item=ITEMS[O.sel]

	if O.wait then
		if k~="escape" then
			O.keys[item.id]=k
			O.custom[item.id]=true
			save()
		end
		O.wait=false
		return
	end

	if O.matches("options_back",k) or item.kind=="back" and O.matches("options_confirm",k) then
		return true
	elseif O.matches("options_up",k) then
		O.sel=math.max(1,O.sel-1)
	elseif O.matches("options_down",k) then
		O.sel=math.min(#ITEMS,O.sel+1)
	elseif O.matches("options_confirm",k) and item.kind=="bind" then
		O.wait=true
	elseif O.matches("options_left",k) or O.matches("options_right",k) then
		local d=O.matches("options_right",k) and 1 or -1

		if item.id=="music" or item.id=="sfx" then
			O[item.id]=math.max(0,math.min(10,O[item.id]+d))
		elseif item.id=="size" then
			local i=1
			for n,v in ipairs(O.sizes) do
				if v==O.size then i=n end
			end
			O.size=O.sizes[(i-1+d)%#O.sizes+1]
			window()
		elseif item.id=="full" then
			O.full=1-O.full
			window()
		end
	end

	apply()
	save()
end

function O.draw()
	local g=love.graphics
	local s=math.min(g.getWidth()/256,g.getHeight()/240)
	g.push()
	g.scale(s)

	local visible=9
	O.top=math.max(1,math.min(O.top,#ITEMS-visible+1))
	if O.sel<O.top then O.top=O.sel end
	if O.sel>=O.top+visible then O.top=O.sel-visible+1 end

	g.setColor(1,1,1)
	g.print("OPTIONS / CUSTOM CONTROLS",10,8)

	for i=O.top,math.min(#ITEMS,O.top+visible-1) do
		local item=ITEMS[i]
		local y=34+(i-O.top)*19
		local value

		if item.kind=="bind" then
			value=get(item.id)
		elseif item.id=="full" then
			value=O.full==1 and "On" or "Off"
		elseif item.id=="size" then
			value=O.size
		else
			value=O[item.id] or ""
		end

		if i==O.sel then
			g.setColor(1,0.8,0.2)
		else
			g.setColor(1,1,1)
		end

		if O.wait and i==O.sel then value="PRESS A KEY..." end
		g.print(item.label,12,y)
		g.print(tostring(value),198,y)
	end

	g.setColor(1,1,1)
	if O.wait then
		g.print("Press a key to assign it. Escape cancels.",10,218)
	else
		g.print("Up/Down: select   Enter: rebind   Escape: back",10,218)
	end

	g.pop()
end

return O