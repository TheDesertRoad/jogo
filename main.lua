local R,G,E,B,O,V
function love.load()
	love.graphics.setDefaultFilter("nearest","nearest")
	R,G,E,B=require("src.res"),require("src.game"),require("src.editor"),require("src.browser")
	V=require("src.level")
	R.load()
	require("src.smbx").load(); require("src.world").load()
	O=require("src.options")
	O.load()
end
local function browse(select) G.state="browse"; R.setZone(nil); B.open(select) end
local editMode="level" -- which folder the editor was working in when play-testing
local function title() G.state="title"; G.ctx=nil; R.setZone(nil); R.song(nil) end
local function backToEditor() V.mode=editMode; G.ctx=nil; G.state="edit" end
-- handles what the editor and the browser ask for
local function act(what,arg)
	if what=="edit" then
	editMode=V.mode
	G.stopAmbientSounds()
	E.open(arg)
	G.state="edit"
	elseif what=="title" then title()
	elseif what=="browse" then browse(E.name)
	elseif what=="test" then editMode=V.mode; G.begin(E.name,true)
	elseif what=="testhere" then
		editMode=V.mode
		G.startAt=arg
		G.begin(E.name,true)
		G.startAt=nil
	end
end
local acc=0
function love.update(dt)
	R.updateMusic()
	if G.state=="edit" then
		if G.ctx or V.mode~=editMode and G.test then backToEditor(); G.test=false end
		if not E.loaded() then return browse() end
		if R.current then R.song(nil) end
		R.setZone(nil)
				G.stopAmbientSounds()
		return E.update(dt)

	elseif G.state=="browse" then return B.update() end
	local Sm=require("src.smbx")
	local step=Sm.on() and 1/Sm.n("fps") or 1/60
	acc=math.min(acc+dt,0.1)
	while acc>=step do
		acc=acc-step
		G.update(step)
	end
end
function love.keypressed(k)
	if G.state=="options" then
		if O.key(k) then G.state="title" end
	elseif O.matches("global_reload",k) then
		if G.state=="edit" then E.reload() else R.current=nil; R.load() end
		O.load()
	elseif G.state=="browse" then
		if O.matches("browser_title",k) then title() else act(B.key(k)) end
	elseif G.state=="edit" then
		if O.matches("global_editor",k) and not E.modal() then
			E.save()
			act("test")
		else
			act(E.key(k))
		end
	elseif O.matches("global_editor",k) then
		if G.test then backToEditor() else browse(G.name) end
	elseif O.matches("global_back",k) then
		if G.state=="title" then love.event.quit()
		elseif G.test then backToEditor()
		elseif G.ctx then G.returnWorld(false)
		else G.saveWorld(); title() end
	elseif O.matches("global_options",k) and G.state=="title" then
		G.state="options"
	elseif O.matches("global_start",k) and (G.state=="title" or G.state=="over" or G.state=="win") then
		G.begin()
	else
		G.key(k)
	end
end
function love.mousepressed(x,y,b)
	if G.state=="edit" then act(E.mouse(x,y,b))
	elseif G.state=="browse" then act(B.mouse(x,y,b)) end
end
function love.wheelmoved(_,y)
	if G.state=="edit" then E.wheel(y) elseif G.state=="browse" then B.wheel(y) end
end
function love.mousereleased(x,y,b)
	if G.state=="edit" then E.release(x,y,b); E.windowrelease(x,y,b) end
end
function love.mousemoved(x,y,dx,dy)
	if G.state=="edit" then E.mousemoved(x,y,dx,dy) end
end
-- keep the map position when the window is closed
function love.quit()
	if G and (G.worldMode and G.state=="play" or G.ctx) then G.saveWorld() end
end
function love.draw()
	if G.state=="options" then O.draw()
	elseif G.state=="edit" then E.draw()
	elseif G.state=="browse" then B.draw()
	else G.draw() end
end
function love.textinput(t)
	if G.state=="edit" then E.text(t) elseif G.state=="browse" then B.text(t) end
end

function love.filedropped(file)
	if G and G.state=="edit" then E.drop(file) end
end
