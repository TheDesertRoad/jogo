local R,G,E,B,O
function love.load()
	love.graphics.setDefaultFilter("nearest","nearest")
	R,G,E,B=require("src.res"),require("src.game"),require("src.editor"),require("src.browser")
	R.load()
	O=require("src.options")
	O.load()
end
local function browse(select,kind) G.state="browse"; R.setZone(nil); B.open(kind or "level",select) end
local function title() G.state="title"; R.setZone(nil); R.song(nil) end
-- handles what the editor and the browser ask for
local function act(what,arg,kind)
	if what=="edit" then
	G.stopAmbientSounds()
	E.open(arg,kind)
	G.state="edit"
	elseif what=="title" then title()
	elseif what=="browse" then browse(E.name,E.world and "world" or "level")
	elseif what=="test" then if E.world then G.state="browse"; B.open("world",E.name) else G.begin(E.name,true) end
	elseif what=="testhere" and not E.world then
		G.startAt=arg
		G.begin(E.name,true)
		G.startAt=nil
	end
end
local acc=0
function love.update(dt)
	R.updateMusic()
	if G.state=="edit" then
		if not E.loaded() then return browse(nil,E.world and "world" or "level") end
		if R.current then R.song(nil) end
		R.setZone(nil)
				G.stopAmbientSounds()
		return E.update(dt)

	elseif G.state=="browse" then return B.update() end
	acc=math.min(acc+dt,0.1)
	while acc>=1/60 do
		acc=acc-1/60
		G.update(1/60)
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
		if G.test then G.state="edit" else browse(G.name,"level") end
	elseif O.matches("global_back",k) then
		if G.state=="title" then love.event.quit()
		elseif G.test then G.state="edit"
		else title() end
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
