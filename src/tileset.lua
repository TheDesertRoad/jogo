-- Lightweight tileset editor for the level editor.
-- Supports spritesheet creation and round-trip editing of existing tileset .txt files.
local T = { active = false }
local O=require("src.options")
local floor, max, min = math.floor, math.max, math.min
local R

local FLAG_KEYS = {
	"breakable", "container", "coin", "goal", "lock",
	"hidden", "solid", "semisolid", "liquid", "climb", "block_light"
}
local FLAG_SET = {}
for _, k in ipairs(FLAG_KEYS) do FLAG_SET[k] = true end

local CORE_KEYS = {
	category=true, x=true, y=true, material=true, id=true
}

local function sortedKeys(t)
	local out = {}
	for k in pairs(t or {}) do out[#out + 1] = k end
	table.sort(out)
	return out
end

local function copyTable(t)
	local out = {}
	for k, v in pairs(t or {}) do out[k] = v end
	return out
end

local function cleanName(s, fallback)
	s = tostring(s or ""):lower():gsub("%.[^%.]*$", "")
	s = s:gsub("[^%w_%-]", "_"):gsub("%-", "_"):gsub("_+", "_")
	s = s:gsub("^_+", ""):gsub("_+$", "")
	if s == "" then return fallback or "custom_set" end
	return s
end

local function basename(path)
	return tostring(path or ""):gsub("\\", "/"):match("([^/]+)$") or tostring(path or "")
end

local function dirname(path)
	return tostring(path or ""):gsub("\\", "/"):match("^(.*)/[^/]*$") or ""
end

local function extension(path)
	return tostring(path or ""):match("%.([%w]+)$")
end

local function readPath(path)
	if not path or path == "" then return nil end
	local f = io.open(path, "rb")
	if not f then return nil end
	local data = f:read("*a")
	f:close()
	return data
end

local function writeAsset(path, data)
	-- Prefer the loose project directory so generated files are visible beside
	-- the shipped assets. Fall back to LÖVE's writable save directory in a .love.
	local source
	pcall(function() source = love.filesystem.getSource() end)
	if source and source ~= "" then
		local f = io.open(source .. "/" .. path, "wb")
		if f then
			local ok, err = f:write(data)
			f:close()
			if ok then return true end
			return false, err
		end
	end
	return love.filesystem.write(path, data)
end

local function readDropped(file)
	local filename
	if file and file.getFilename then
		local ok, value = pcall(file.getFilename, file)
		if ok then filename = value end
	end
	if filename and filename ~= "" then
		local data = readPath(filename)
		if data then return data, filename end
	end
	if file and file.read then
		local wasOpen = false
		if file.isOpen then
			local ok, value = pcall(file.isOpen, file)
			wasOpen = ok and value
		end
		if not wasOpen and file.open then pcall(file.open, file, "r") end
		local ok, data = pcall(file.read, file)
		if file.close then pcall(file.close, file) end
		if ok and type(data) == "string" then return data, filename end
	end
	return nil, "Could not read the dropped file"
end

local function parseValue(value)
	value = tostring(value or ""):gsub("\r", "")
	local n = tonumber(value)
	if n ~= nil then return n end
	return value
end

local function parseDefinition(data)
	local root, sections, current = {}, {}, nil
	for raw in (tostring(data or "") .. "\n"):gmatch("(.-)\n") do
		local line = raw:gsub("\r", "")
		local section = line:match("^%[([^%]]+)%]$")
		if section then
			current = { id = section, props = {} }
			sections[#sections + 1] = current
		else
			local key, value = line:match("^([%w_]+)=(.*)$")
			if key then
				if current then current.props[key] = parseValue(value)
				else root[key] = parseValue(value) end
			end
		end
	end
	return root, sections
end

local function serializeDefinition(meta, tiles)
	local lines = {}
	for _, key in ipairs(sortedKeys(meta)) do
		if meta[key] ~= nil then lines[#lines + 1] = key .. "=" .. tostring(meta[key]):gsub("[\r\n]", " ") end
	end
	for _, tile in ipairs(tiles or {}) do
		local id = cleanName(tile.id, "tile")
		lines[#lines + 1] = "[" .. id .. "]"
		for _, key in ipairs(sortedKeys(tile.props)) do
			local value = tile.props[key]
			if value ~= nil and key ~= "id" then
				lines[#lines + 1] = key .. "=" .. tostring(value):gsub("[\r\n]", " ")
			end
		end
	end
	return table.concat(lines, "\n") .. "\n"
end

local function materials()
	local out = sortedKeys(R and R.materials or {})
	if #out == 0 then out = { "nonsolid", "solid" } end
	return out
end

local function tileCount()
	return #(T.tiles or {})
end

local function selectedSet()
	local out = {}
	for _, i in ipairs(T.selected or {}) do out[i] = true end
	return out
end

local function selectedTiles()
	local out = {}
	for _, i in ipairs(T.selected or {}) do
		if T.tiles[i] then out[#out + 1] = T.tiles[i] end
	end
	return out
end

local function currentTile()
	return T.tiles[T.activeIndex or 1]
end

local function effectiveValue(tile, key)
	if not tile then return nil end
	if tile.props[key] ~= nil then return tile.props[key] end
	local mat = (R and R.materials or {})[tostring(tile.props.material or "nonsolid")]
	return mat and mat[key] or nil
end

local function flagOn(tile, key)
	local v = effectiveValue(tile, key)
	return v == true or tonumber(v) == 1
end

local function setSelected(key, value)
	for _, tile in ipairs(selectedTiles()) do tile.props[key] = value end
end

local function setImageBytes(data, filename, quiet)
	if type(data) ~= "string" or #data == 0 then
		if not quiet then T.message = "The image file is empty" end
		return false
	end
	local ext = (extension(filename or "image.png") or "png"):lower()
	if ext ~= "png" and ext ~= "jpg" and ext ~= "jpeg" then
		if not quiet then T.message = "Use a PNG or JPG image" end
		return false
	end
	local fdOK, fd = pcall(love.filesystem.newFileData, data, "tileset_import." .. ext)
	if not fdOK then
		if not quiet then T.message = "Could not read image data" end
		return false
	end
	local ok, img = pcall(love.graphics.newImage, fd)
	if not ok then
		if not quiet then T.message = "That file is not a supported image" end
		return false
	end
	local w, h = img:getDimensions()
	if w < 2 or h < 2 or w > 2048 or h > 2048 then
		img:release()
		if not quiet then T.message = "Image must be between 2x2 and 2048x2048 pixels" end
		return false
	end
	return img, data, ext
end

local function releaseImages()
	if T.image then T.image:release(); T.image = nil end
	for _, item in pairs(T.imageFiles or {}) do
		if item.image then item.image:release() end
	end
	T.imageFiles = {}
end

local function clearProject()
	releaseImages()
	T.imageData, T.imageExt, T.sourceName = nil, nil, nil
	T.meta, T.tiles, T.selected = {}, {}, {}
	T.activeIndex, T.savePath, T.sourceDir = 1, nil, ""
	T.baseImageRef = nil
end

local function makeGridTiles()
	T.tiles = {}
	if not T.image then return end
	local w, h = T.image:getDimensions()
	local cols, rows = floor(w / T.tileSize), floor(h / T.tileSize)
	for y = 0, rows - 1 do
		for x = 0, cols - 1 do
			local i = #T.tiles + 1
			T.tiles[i] = {
				id = ("tile_%03d"):format(i),
				props = { category = "terrain", x = x * T.tileSize, y = y * T.tileSize, material = "solid" }
			}
		end
	end
	T.selected, T.activeIndex = (#T.tiles > 0 and { 1 } or {}), 1
end

local function setImportedImage(data, filename)
	local img, bytes, ext = setImageBytes(data, filename)
	if not img then return false end
	releaseImages()
	T.image, T.imageData, T.imageExt = img, bytes, ext
	T.sourceName, T.sourceDir = filename or "", dirname(filename or "")
	T.name = cleanName(basename(filename or "custom_set.png"), "custom_set")
	T.meta = { tile = T.tileSize }
	T.baseImageRef = nil -- assigned on save
	T.savePath = nil
	makeGridTiles()
	T.dirty = true
	T.message = ("Imported %dx%d image; %d tiles at %dpx"):format(img:getWidth(), img:getHeight(), tileCount(), T.tileSize)
	return true
end

local function resolveBytes(ref, sourceDir)
	if not ref or tostring(ref) == "" then return nil end
	ref = tostring(ref):gsub("\\", "/")
	local candidates = {}
	if ref:sub(1, 1) == "/" or ref:match("^%a:[/\\]") then
		candidates[#candidates + 1] = ref
	else
		if sourceDir and sourceDir ~= "" then candidates[#candidates + 1] = sourceDir .. "/" .. ref end
		candidates[#candidates + 1] = "assets/tilesets/" .. ref
		candidates[#candidates + 1] = ref
	end
	for _, path in ipairs(candidates) do
		local bytes = readPath(path)
		if bytes then return bytes, path end
	end
	local vfsCandidates = { ref, "assets/tilesets/" .. ref }
	for _, path in ipairs(vfsCandidates) do
		local ok, bytes = pcall(love.filesystem.read, path)
		if ok and type(bytes) == "string" then return bytes, path end
	end
	return nil
end

local function imageForRef(ref)
	if not ref or tostring(ref) == "" then return nil end
	if T.baseImageRef and tostring(ref) == tostring(T.baseImageRef) and T.image then return T.image end
	local key = tostring(ref)
	if T.imageFiles[key] and T.imageFiles[key].image then return T.imageFiles[key].image end
	local bytes, path = resolveBytes(ref, T.sourceDir)
	if not bytes then return nil end
	local img, data, ext = setImageBytes(bytes, path or ref, true)
	if not img then return nil end
	T.imageFiles[key] = { image = img, data = data, ext = ext, path = path, ref = key }
	return img
end

local function loadTextDefinition(data, filename)
	local meta, sections = parseDefinition(data)
	if #sections == 0 then
		T.message = "That text file has no [tile] sections"
		return false
	end
	clearProject()
	T.sourceName, T.sourceDir = filename or "", dirname(filename or "")
	T.name = cleanName(basename(filename or "tileset.txt"), "custom_set")
	T.name = T.name:gsub("%.txt$", "")
	T.tileSize = max(4, min(256, tonumber(meta.tile) or 16))
	T.meta = copyTable(meta)
	T.baseImageRef = meta.image
	T.tiles = {}
	for _, section in ipairs(sections) do
		T.tiles[#T.tiles + 1] = { id = section.id, props = copyTable(section.props) }
	end
	if #T.tiles > 0 then
		T.selected, T.activeIndex = { 1 }, 1
	end
	-- Existing project files are saved back to the same asset instead of
	-- unexpectedly creating a second copy with a suffixed filename.
	local normalized = tostring(filename or ""):gsub("\\", "/")
	if normalized:find("assets/tilesets/", 1, true) or normalized:match("^assets/tilesets/") then
		T.savePath = "assets/tilesets/" .. basename(normalized)
	else
		T.savePath = nil
	end
	if T.baseImageRef then
		local bytes, path = resolveBytes(T.baseImageRef, T.sourceDir)
		if bytes then
			local img, b, ext = setImageBytes(bytes, path or T.baseImageRef, true)
			if img then T.image, T.imageData, T.imageExt = img, b, ext end
		end
	end
	-- Prime tile-specific image references too. These remain attached to each
	-- tile and can be edited without flattening the original tileset structure.
	for _, tile in ipairs(T.tiles) do
		local ref = tile.props.image
		if ref and tostring(ref) ~= tostring(T.baseImageRef or "") then imageForRef(ref) end
	end
	T.dirty = false
	T.panelScroll, T.dropdown, T.dropdownOffset = 0, nil, 0
	T.message = ("Loaded %s: %d tile definitions. Edit flags and properties, then save."):format(basename(filename or "tileset.txt"), #T.tiles)
	return true
end

function T.open(resources)
	clearProject()
	R = resources
	T.active = true
	T.name = "custom_set"
	T.tileSize = 16
	T.selected, T.activeIndex = { 1 }, 1
	T.prompt, T.dropdown, T.clipboard = nil, nil, nil
	T.zoom, T.panX, T.panY = 1, 0, 0
	T.panelScroll, T.dropdownOffset = 0, 0
	T.dirty = false
	T.message = "Drop a PNG/JPG to create a set, or drop an existing .txt to edit it."
end

function T.close()
	T.active = false
	T.prompt, T.dropdown = nil, nil
	releaseImages()
	T.imageData = nil
end

function T.importPath(path)
	path = tostring(path or ""):gsub('^"', ""):gsub('"$', "")
	if path == "" then return end
	local data = readPath(path)
	if not data then T.message = "Cannot read file: " .. path; return end
	local ext = (extension(path) or ""):lower()
	if ext == "txt" then loadTextDefinition(data, path)
	else setImportedImage(data, path) end
end

function T.drop(file)
	if not T.active then return false end
	local data, filename = readDropped(file)
	if not data then T.message = tostring(filename); return true end
	local ext = (extension(filename or "") or ""):lower()
	if ext == "txt" then
		loadTextDefinition(data, filename)
	elseif ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "" then
		setImportedImage(data, filename or "dropped.png")
	else
		T.message = "Drop a PNG/JPG image or a tileset .txt file"
	end
	return true
end

local function ask(label, value, done)
	T.prompt = { label = label, text = tostring(value or ""), done = done }
end

local function cycleMaterial(direction)
	local list = materials()
	local tile = currentTile()
	if not tile then return end
	local pos = 1
	for i, name in ipairs(list) do if name == tile.props.material then pos = i; break end end
	local nextName = list[(pos - 1 + direction) % #list + 1]
	setSelected("material", nextName)
	T.dirty = true
	T.message = ("Material set to %s for %d tile(s)"):format(nextName, #T.selected)
end

local function selectTile(index, additive)
	if not T.tiles[index] then return end
	T.activeIndex = index
	if additive then
		local found
		for i, v in ipairs(T.selected) do
			if v == index then table.remove(T.selected, i); found = true; break end
		end
		if not found then T.selected[#T.selected + 1] = index end
		if #T.selected == 0 then T.selected[1] = index end
	else
		T.selected = { index }
	end
end

local function layout()
	local w, h = love.graphics.getDimensions()
	local panelW = min(390, max(310, floor(w * 0.38)))
	local canvas = { x = 16, y = 58, w = max(60, w - panelW - 48), h = h - 92 }
	local px = w - panelW - 16
	local iw, ih = T.image and T.image:getDimensions() or 1, T.image and select(2, T.image:getDimensions()) or 1
	local fit = min(canvas.w / iw, canvas.h / ih, 4)
	local scale = max(0.05, fit * (T.zoom or 1))
	local dw, dh = iw * scale, ih * scale
	local ox = canvas.x + (canvas.w - dw) / 2 + (dw > canvas.w and (T.panX or 0) or 0)
	local oy = canvas.y + (canvas.h - dh) / 2 + (dh > canvas.h and (T.panY or 0) or 0)
	return {
		w=w, h=h, panelW=panelW, panelX=px, canvas=canvas,
		scale=scale, ox=ox, oy=oy, iw=iw, ih=ih,
		contentTop=190, contentBottom=h-92, bottomY=h-82
	}
end

local function hit(x, y, r)
	return x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

local function button(g, text, x, y, w, h, active, dim)
	g.setColor(active and 0.43 or 0.19, active and 0.31 or 0.20, active and 0.13 or 0.27, dim and 0.55 or 1)
	g.rectangle("fill", x, y, w, h, 3, 3)
	g.setColor(0.88, 0.88, 0.92, 1)
	g.printf(text, x + 5, y + max(3, (h - g.getFont():getHeight()) / 2), w - 10, "center")
	g.setColor(1, 1, 1, 1)
end

local function addControl(controls, action, x, y, w, h, enabled)
	controls[#controls + 1] = { action=action, x=x, y=y, w=w, h=h, enabled=enabled ~= false }
end

local function drawButton(g, controls, label, action, x, y, w, h, active, enabled)
	button(g, label, x, y, w, h, active, not enabled)
	addControl(controls, action, x, y, w, h, enabled)
end

local function atlasTileAt(localX, localY)
	local picked
	for i, tile in ipairs(T.tiles or {}) do
		local p = tile.props
		local sameImage = not p.image or tostring(p.image) == tostring(T.baseImageRef or "")
		if sameImage then
			local x, y = tonumber(p.x) or 0, tonumber(p.y) or 0
			local fw = (tonumber(p.frame_w) or T.tileSize) * max(1, tonumber(p.frames) or 1)
			local fh = tonumber(p.frame_h) or T.tileSize
			if localX >= x and localX < x + fw and localY >= y and localY < y + fh then
				picked = i
				break
			end
		end
	end
	return picked
end

local function setMaterial(name)
	if not currentTile() then return end
	setSelected("material", name)
	T.dirty = true
	T.dropdown = nil
	T.message = "Material set to " .. name
end

local function toggleFlag(key)
	local tile = currentTile()
	if not tile then return end
	local nextValue = flagOn(tile, key) and 0 or 1
	setSelected(key, nextValue)
	T.dirty = true
end

local function editID()
	local tile = currentTile()
	if not tile or #T.selected ~= 1 then T.message = "Select one tile to rename its ID"; return end
	ask("Tile ID", tile.id, function(v)
		local id = cleanName(v, tile.id)
		for i, other in ipairs(T.tiles) do
			if i ~= T.activeIndex and other.id == id then T.message = "That tile ID is already used"; return end
		end
		tile.id, T.dirty = id, true
	end)
end

local function editCategory()
	local tile = currentTile()
	if not tile then return end
	ask("Tile category", tile.props.category or "terrain", function(v)
		setSelected("category", cleanName(v, "terrain")); T.dirty = true
	end)
end

local function editProperty(key)
	local tile = currentTile()
	if not tile then return end
	ask("Property: " .. key, tile.props[key], function(v)
		if v == "" then
			for _, t in ipairs(selectedTiles()) do t.props[key] = nil end
		else
			local value = tonumber(v)
			if value == nil then value = v end
			for _, t in ipairs(selectedTiles()) do t.props[key] = value end
		end
		T.dirty = true
	end)
end

local function addProperty()
	ask("New property key (letters/numbers/_)", "", function(k)
		k = tostring(k or ""):match("^[%w_]+$")
		if not k or k == "" then T.message = "Invalid property name"; return end
		local tile = currentTile()
		if not tile then return end
		ask("Value for " .. k, "1", function(v)
			local value = tonumber(v)
			if value == nil then value = v end
			setSelected(k, value)
			T.dirty = true
		end)
	end)
end

local function copyProps()
	local tile = currentTile()
	if not tile then return end
	T.clipboard = copyTable(tile.props)
	T.clipboard.x, T.clipboard.y = nil, nil
	T.message = "Copied tile properties; Ctrl+V applies them to selected tiles"
end

local function pasteProps()
	if not T.clipboard then T.message = "Nothing copied yet"; return end
	for _, tile in ipairs(selectedTiles()) do
		local x, y = tile.props.x, tile.props.y
		for k, v in pairs(T.clipboard) do tile.props[k] = v end
		tile.props.x, tile.props.y = x, y
	end
	T.dirty = true
	T.message = "Properties pasted to selected tiles"
end

local function selectAll()
	T.selected = {}
	for i = 1, tileCount() do T.selected[i] = i end
	if #T.selected > 0 then T.activeIndex = 1 end
	T.message = "All tiles selected; flags and material changes apply to all"
end

local function saveTileset()
	if #T.tiles < 1 then T.message = "Load an image or a tileset .txt first"; return end
	local name = cleanName(T.name, "custom_set")
	local savePath = T.savePath
	if not savePath then
		local base, suffix = name, 1
		savePath = "assets/tilesets/" .. name .. ".txt"
		while love.filesystem.getInfo(savePath) do
			name = base .. "_" .. suffix
			savePath = "assets/tilesets/" .. name .. ".txt"
			suffix = suffix + 1
		end
	end
	T.name = name
	T.meta = T.meta or {}
	T.meta.tile = T.tileSize
	-- New image imports get a predictable resource name. Imported .txt files
	-- keep their original image reference unless the image is missing.
	local editingOriginal = T.savePath ~= nil
	if T.imageData then
		local oldBaseRef = T.baseImageRef
		local imageName
		if editingOriginal and oldBaseRef then
			imageName = basename(oldBaseRef)
		else
			imageName = name .. "." .. (T.imageExt or "png")
		end
		local ok, err = writeAsset("assets/tilesets/" .. imageName, T.imageData)
		if not ok then T.message = "Could not save image: " .. tostring(err); return end
		for _, tile in ipairs(T.tiles) do
			if tile.props.image and oldBaseRef and tostring(tile.props.image) == tostring(oldBaseRef) then
				tile.props.image = imageName
			end
		end
		T.meta.image, T.baseImageRef = imageName, imageName
	end
	-- Keep per-tile image overrides usable after importing a definition from
	-- outside the project: copy image bytes into the game's tileset folder.
	for _, tile in ipairs(T.tiles) do
		local ref = tile.props.image
		if ref and tostring(ref) ~= tostring(T.baseImageRef or "") then
			local cached = T.imageFiles and T.imageFiles[tostring(ref)]
			if cached and cached.data then
				local imageName = basename(ref)
				if not editingOriginal then imageName = name .. "_" .. imageName end
				local ok, err = writeAsset("assets/tilesets/" .. imageName, cached.data)
				if not ok then T.message = "Could not save tile image: " .. tostring(err); return end
				tile.props.image = imageName
			end
		end
	end
	local output = serializeDefinition(T.meta, T.tiles)
	local ok, err = writeAsset(savePath, output)
	if not ok then T.message = "Could not save tileset: " .. tostring(err); return end
	T.savePath, T.dirty = savePath, false
	if R and R.load then R.load() end
	T.message = "Saved " .. basename(savePath) .. " and reloaded game resources"
end

local function chooseDropdownItem(index)
	if T.dropdown == "material" then
		local list = materials()
		if list[index] then setMaterial(list[index]) end
	elseif T.dropdown == "tile" then
		if T.tiles[index] then selectTile(index, false); T.dropdown = nil; T.panelScroll = 0 end
	end
end

function T.mouse(mx, my, b)
	if not T.active then return end
	if T.prompt then return end
	local g = love.graphics
	local a = layout()
	if my < 44 then
		if mx > a.w - 74 then T.close() end
		return
	end
	if T.dropdown then
		local menu = T.menuRect
		if menu and hit(mx, my, menu) then
			local row = floor((my - menu.y) / 24) + 1 + (T.dropdownOffset or 0)
			chooseDropdownItem(row)
			return
		end
		T.dropdown = nil
	end
	if hit(mx, my, a.canvas) and T.image then
		local localX, localY = (mx - a.ox) / a.scale, (my - a.oy) / a.scale
		if localX >= 0 and localY >= 0 and localX < a.iw and localY < a.ih then
			local index = atlasTileAt(localX, localY)
			if index and b == 1 then
				selectTile(index, O.down("tileset_shift"))
				T.panelScroll = 0
			end
		end
		return
	end
	for i = #T.controls, 1, -1 do
		local c = T.controls[i]
		if hit(mx, my, c) then
			if not c.enabled then return end
			local action = c.action
			if action == "name" then
				ask("Tileset name", T.name, function(v) T.name = cleanName(v, "custom_set"); T.dirty = true end)
			elseif action == "tilesize" then
				ask("Tile size in pixels", T.tileSize, function(v)
					local n = tonumber(v)
					if n and n >= 4 and n <= 256 then
						T.tileSize = floor(n)
						if T.image and not T.baseImageRef then makeGridTiles() end
						T.meta.tile, T.dirty = T.tileSize, true
						T.message = "Tile size updated"
					else T.message = "Tile size must be 4-256" end
				end)
			elseif action == "import" then ask("Image file path", "", function(v) T.importPath(v) end)
			elseif action == "open_text" then ask("Tileset .txt file path", "", function(v) T.importPath(v) end)
			elseif action == "tile_dropdown" then T.dropdown = "tile"; T.dropdownOffset = 0
			elseif action == "material_dropdown" then T.dropdown = "material"; T.dropdownOffset = 0
			elseif action == "id" then editID()
			elseif action == "category" then editCategory()
			elseif action:sub(1, 5) == "flag:" then toggleFlag(action:sub(6))
			elseif action:sub(1, 5) == "prop:" then editProperty(action:sub(6))
			elseif action == "add_property" then addProperty()
			elseif action == "select_all" then selectAll()
			elseif action == "clear_selection" then
				T.selected = currentTile() and { T.activeIndex } or {}
				T.message = "Selection reduced to the active tile"
			elseif action == "copy" then copyProps()
			elseif action == "paste" then pasteProps()
			elseif action == "save" then saveTileset()
			end
			if action:sub(1, 5) == "flag:" or action:sub(1, 5) == "prop:" or action == "id" or action == "category" then T.dirty = true end
			return
		end
	end
	if mx >= a.panelX then
		-- Clicking the panel background does not select an atlas tile.
		return
	end
end

function T.key(k)
	if not T.active then return end

	if T.prompt then
		local p=T.prompt
		if O.matches("ui_confirm",k) then p.done(p.text); T.prompt=nil
		elseif O.matches("ui_cancel",k) then T.prompt=nil
		elseif O.matches("ui_backspace",k) then p.text=p.text:sub(1,-2) end
		return
	end

	if T.dropdown then
		local count=T.dropdown=="material" and #materials() or tileCount()
		if O.matches("ui_cancel",k) then T.dropdown=nil
		elseif O.matches("tileset_down",k) then T.dropdownOffset=min(max(0,count-1),(T.dropdownOffset or 0)+1)
		elseif O.matches("tileset_up",k) then T.dropdownOffset=max(0,(T.dropdownOffset or 0)-1)
		elseif O.matches("ui_confirm",k) then chooseDropdownItem((T.dropdownOffset or 0)+1) end
		return
	end

	if O.matches("tileset_close",k) then T.close()
	elseif O.matches("tileset_left",k) then cycleMaterial(-1)
	elseif O.matches("tileset_right",k) then cycleMaterial(1)
	elseif O.down("tileset_ctrl") and O.matches("tileset_select_all",k) then selectAll()
	elseif O.down("tileset_ctrl") and O.matches("tileset_save",k) then saveTileset()
	elseif O.down("tileset_ctrl") and O.matches("tileset_copy",k) then copyProps()
	elseif O.down("tileset_ctrl") and O.matches("tileset_paste",k) then pasteProps()
	elseif O.matches("tileset_up",k) and tileCount()>0 then selectTile(max(1,T.activeIndex-1),false)
	elseif O.matches("tileset_down",k) and tileCount()>0 then selectTile(min(tileCount(),T.activeIndex+1),false) end
end

function T.text(text)
	if T.prompt then T.prompt.text = T.prompt.text .. text end
end

function T.wheel(y)
	if not T.active or T.prompt then return end
	if T.dropdown then
		local count = T.dropdown == "material" and #materials() or tileCount()
		local visible = T.menuRect and max(1, floor(T.menuRect.h / 24)) or 8
		T.dropdownOffset = max(0, min(max(0, count - visible), (T.dropdownOffset or 0) - y * 2))
		return
	end
	local mx = love.mouse.getX and love.mouse.getX() or 0
	local a = layout()
	if O.down("tileset_ctrl") then
		T.zoom = max(0.5, min(4, (T.zoom or 1) + y * 0.1))
	elseif mx >= a.panelX then
		T.panelScroll = max(0, (T.panelScroll or 0) - y * 34)
	else
		local dw, dh = a.iw * a.scale, a.ih * a.scale
		if O.down("tileset_shift") then T.panX = (T.panX or 0) + y * 40
		else T.panY = (T.panY or 0) + y * 40 end
		T.panX = max(-max(0, (dw - a.canvas.w) / 2), min(max(0, (dw - a.canvas.w) / 2), T.panX))
		T.panY = max(-max(0, (dh - a.canvas.h) / 2), min(max(0, (dh - a.canvas.h) / 2), T.panY))
	end
end

local function tilePreview(g, tile, x, y, size)
	if not tile then return end
	local ref = tile.props.image
	local img = (ref and imageForRef(ref)) or T.image
	if not img then return end
	local iw, ih = img:getDimensions()
	local tx, ty = tonumber(tile.props.x) or 0, tonumber(tile.props.y) or 0
	local fw, fh = tonumber(tile.props.frame_w) or T.tileSize, tonumber(tile.props.frame_h) or T.tileSize
	fw, fh = min(fw, iw), min(fh, ih)
	tx, ty = max(0, min(tx, iw - fw)), max(0, min(ty, ih - fh))
	local ok, quad = pcall(love.graphics.newQuad, tx, ty, fw, fh, iw, ih)
	if not ok then return end
	g.setColor(0.08, 0.09, 0.12, 1); g.rectangle("fill", x, y, size, size)
	local scale = min((size - 4) / fw, (size - 4) / fh)
	g.setColor(1, 1, 1, 1)
	g.draw(img, quad, x + (size - fw * scale) / 2, y + (size - fh * scale) / 2, 0, scale, scale)
	g.setColor(0.45, 0.48, 0.55, 1); g.rectangle("line", x, y, size, size)
end

function T.draw()
	if not T.active then return end
	local g = love.graphics
	local a = layout()
	local controls = {}
	T.controls = controls
	g.setColor(0, 0, 0, 0.93); g.rectangle("fill", 0, 0, a.w, a.h)
	g.setColor(0.09, 0.10, 0.14, 1); g.rectangle("fill", 0, 0, a.w, 46)
	g.setColor(0.95, 0.95, 0.98, 1); g.print("TILESET CREATOR", 16, 15)
	g.setColor(0.65, 0.68, 0.75, 1); g.print("Drop PNG/JPG or .txt  |  Esc: back", a.w - 300, 15)

	-- Main atlas viewport.
	g.setColor(0.12, 0.13, 0.18, 1); g.rectangle("fill", a.canvas.x - 4, a.canvas.y - 4, a.canvas.w + 8, a.canvas.h + 8)
	if T.image then
		g.setScissor(a.canvas.x, a.canvas.y, a.canvas.w, a.canvas.h)
		g.setColor(1, 1, 1, 1); g.draw(T.image, a.ox, a.oy, 0, a.scale, a.scale)
		local chosen = selectedSet()
		for i, tile in ipairs(T.tiles or {}) do
			local p = tile.props
			local sameImage = not p.image or tostring(p.image) == tostring(T.baseImageRef or "")
			if sameImage then
				local fw = (tonumber(p.frame_w) or T.tileSize) * max(1, tonumber(p.frames) or 1)
				local fh = tonumber(p.frame_h) or T.tileSize
				local x = a.ox + (tonumber(p.x) or 0) * a.scale
				local y = a.oy + (tonumber(p.y) or 0) * a.scale
				local ww, hh = fw * a.scale, fh * a.scale
				if chosen[i] then
					g.setColor(1, 0.62, 0.12, 0.25); g.rectangle("fill", x, y, ww, hh)
					g.setColor(1, 0.78, 0.25, 1); g.setLineWidth(2); g.rectangle("line", x, y, ww, hh)
				else
					g.setColor(0.15, 0.82, 0.95, 0.40); g.setLineWidth(1); g.rectangle("line", x, y, ww, hh)
				end
			end
		end
		g.setScissor()
	else
		g.setColor(0.72, 0.75, 0.82, 1)
		g.printf("No atlas image available.\n\nUse the tile dropdown on the right to select definitions that use individual images.\n\nYou can drop a PNG/JPG or an existing tileset .txt here.", a.canvas.x + 18, a.canvas.y + 30, a.canvas.w - 36, "center")
	end

	-- Right property panel. Header actions stay fixed; details below are scrollable.
	local x, pw = a.panelX, a.panelW
	g.setColor(0.12, 0.13, 0.18, 1); g.rectangle("fill", x, 54, pw, a.h - 62)
	local pad, bw = 8, pw - 16
	drawButton(g, controls, "Name: " .. tostring(T.name or "custom_set"), "name", x + pad, 58, bw, 25, false, true)
	drawButton(g, controls, "Tile size: " .. tostring(T.tileSize) .. " px", "tilesize", x + pad, 86, bw, 25, false, true)
	local half = (bw - 6) / 2
	drawButton(g, controls, "Import image...", "import", x + pad, 114, half, 25, false, true)
	drawButton(g, controls, "Open .txt...", "open_text", x + pad + half + 6, 114, half, 25, false, true)
	local active = currentTile()
	local tileLabel = active and ("Tile " .. T.activeIndex .. ": " .. tostring(active.id)) or "No tiles loaded"
	drawButton(g, controls, tileLabel, "tile_dropdown", x + pad, 142, bw, 25, false, #T.tiles > 0)

	local top, bottom = a.contentTop, a.contentBottom
	local scroll = T.panelScroll or 0
	local y = top - scroll
	local function visible(yy, hh) return yy + hh >= top and yy <= bottom end
	local function sectionLabel(label)
		if visible(y, 18) then
			g.setColor(0.78, 0.82, 0.90, 1); g.print(label, x + pad + 2, y)
		end
		y = y + 21
	end
	local function contentButton(label, action, height, activeState, enabled)
		height = height or 25
		if visible(y, height) then
			drawButton(g, controls, label, action, x + pad, y, bw, height, activeState, enabled)
		end
		y = y + height + 4
	end
	local function flagControl(key, xx, yy, ww)
		local on = flagOn(active, key)
		if visible(yy, 20) then
			g.setColor(on and 0.24 or 0.18, on and 0.44 or 0.20, on and 0.27 or 0.27, 1)
			g.rectangle("fill", xx, yy, ww, 20, 3, 3)
			g.setColor(on and 0.68 or 0.42, on and 0.95 or 0.46, on and 0.72 or 0.52, 1)
			g.rectangle("line", xx + 5, yy + 4, 12, 12, 2, 2)
			if on then g.line(xx + 7, yy + 10, xx + 10, yy + 13, xx + 15, yy + 6) end
			g.setColor(0.88, 0.90, 0.93, 1)
			g.print(key, xx + 23, yy + 3)
			addControl(controls, "flag:" .. key, xx, yy, ww, 20, active ~= nil)
		end
	end

	g.setScissor(x + 4, top, pw - 8, max(0, bottom - top))
	if active then
		sectionLabel("SELECTED TILE")
		if visible(y, 50) then
			tilePreview(g, active, x + pad, y, 44)
			g.setColor(0.85, 0.87, 0.92, 1)
			g.print((#T.selected > 1 and (#T.selected .. " tiles selected") or ("Tile " .. T.activeIndex .. " / " .. tileCount())), x + pad + 54, y + 3)
			g.setColor(0.63, 0.68, 0.76, 1)
			g.print("Shift+click adds/removes tiles", x + pad + 54, y + 22)
		end
		y = y + 54
		contentButton("ID: " .. (#T.selected == 1 and active.id or "multiple"), "id", 25, false, #T.selected == 1)
		contentButton("Category: " .. (#T.selected == 1 and tostring(active.props.category or "terrain") or "multiple"), "category", 25, false, true)
		contentButton("Material type: " .. tostring(active.props.material or "nonsolid") .. "  v", "material_dropdown", 27, T.dropdown == "material", true)
		sectionLabel("FLAGS  (click to toggle; applies to selection)")
		local colW = (bw - 8) / 2
		for i, key in ipairs(FLAG_KEYS) do
			local col = (i - 1) % 2
			local row = floor((i - 1) / 2)
			flagControl(key, x + pad + col * (colW + 8), y + row * 23, colW)
		end
		y = y + math.ceil(#FLAG_KEYS / 2) * 23 + 8
		sectionLabel("MATERIAL DEFAULTS  (inherited unless overridden)")
		local mat = (R and R.materials or {})[tostring(active.props.material or "nonsolid")] or {}
		local defaults = {}
		for key, value in pairs(mat) do
			if key ~= "id" and not FLAG_SET[key] and active.props[key] == nil then defaults[#defaults + 1] = key end
		end
		table.sort(defaults)
		if #defaults == 0 then
			if visible(y, 18) then
				g.setColor(0.57, 0.62, 0.70, 1); g.print("No additional defaults for this type", x + pad + 5, y)
			end
			y = y + 20
		else
			for _, key in ipairs(defaults) do
				local label = key .. " = " .. tostring(mat[key]) .. "  (default)"
				contentButton(label, "prop:" .. key, 22, false, true)
			end
		end
		sectionLabel("EXTRA PROPERTIES  (unknown fields are preserved)")
		local extra = {}
		for key in pairs(active.props) do
			if not CORE_KEYS[key] and not FLAG_SET[key] then extra[#extra + 1] = key end
		end
		table.sort(extra)
		for _, key in ipairs(extra) do
			local value = active.props[key]
			local label = key .. " = " .. tostring(value)
			contentButton(label, "prop:" .. key, 22, false, true)
		end
		contentButton("+ Add custom property", "add_property", 24, false, true)
		contentButton("Copy properties  (Ctrl+C)", "copy", 24, false, true)
		contentButton("Paste to selection  (Ctrl+V)", "paste", 24, false, T.clipboard ~= nil)
	else
		sectionLabel("NO TILE SELECTED")
		if visible(y, 36) then
			g.setColor(0.68, 0.72, 0.80, 1)
			g.printf("Import an image or open an existing tileset .txt file to begin.", x + pad, y, bw, "left")
		end
		y = y + 44
	end
	g.setScissor()
	for i = #controls, 1, -1 do
		local c = controls[i]
		if c.action ~= "tilesize" and c.action ~= "import" and c.action ~= "open_text" and c.action ~= "tile_dropdown" then
			local y1, y2 = math.max(c.y, top), math.min(c.y + c.h, bottom)
			if y2 <= y1 then table.remove(controls, i) else c.y, c.h = y1, y2 - y1 end
		end
	end
	T.contentHeight = y + scroll
	T.contentViewport = max(0, bottom - top)
	T.panelScroll = max(0, min(T.panelScroll or 0, max(0, T.contentHeight - bottom)))

	-- Fixed footer controls.
	drawButton(g, controls, "Select all", "select_all", x + pad, a.h - 84, half, 25, false, #T.tiles > 0)
	drawButton(g, controls, "Single tile", "clear_selection", x + pad + half + 6, a.h - 84, half, 25, false, #T.tiles > 0)
	drawButton(g, controls, "SAVE TILESET  (Ctrl+S)", "save", x + pad, a.h - 55, bw, 29, true, #T.tiles > 0)
	g.setColor(0.68, 0.72, 0.80, 1)
	g.printf("Click atlas to select  |  Ctrl+wheel: zoom\nWheel over panel: scroll  |  Shift+wheel: pan atlas", x + pad, a.h - 23, bw, "center")

	-- Status message is deliberately shown along the bottom edge of the atlas.
	g.setColor(0.90, 0.84, 0.60, 1)
	g.printf((T.dirty and "* " or "") .. tostring(T.message or ""), 16, a.h - 24, max(80, a.panelX - 32))

	-- Dropdowns are drawn above all content controls.
	if T.dropdown then
		local menuX, menuY, menuW, maxH
		if T.dropdown == "material" then
			menuX, menuY, menuW = x + pad, min(bottom - 20, 250), bw
		else
			menuX, menuY, menuW = x + pad, 170, bw
		end
		local items = T.dropdown == "material" and materials() or T.tiles
		local visibleRows = min(9, #items)
		maxH = visibleRows * 24
		if T.dropdown == "material" then menuY = max(194, bottom - maxH - 8) end
		T.menuRect = { x=menuX, y=menuY, w=menuW, h=maxH }
		g.setColor(0.06, 0.07, 0.10, 0.98); g.rectangle("fill", menuX, menuY, menuW, maxH, 4, 4)
		g.setColor(0.40, 0.45, 0.55, 1); g.rectangle("line", menuX, menuY, menuW, maxH, 4, 4)
		for row = 1, visibleRows do
			local idx = (T.dropdownOffset or 0) + row
			local item = items[idx]
			if item then
				local label = T.dropdown == "material" and item or (idx .. ". " .. tostring(item.id))
				if T.dropdown == "material" and active and active.props.material == item then
					g.setColor(0.26, 0.40, 0.32, 1); g.rectangle("fill", menuX + 2, menuY + (row - 1) * 24 + 1, menuW - 4, 22)
				end
				g.setColor(0.92, 0.93, 0.96, 1)
				g.print(label, menuX + 8, menuY + (row - 1) * 24 + 4)
			end
		end
	end

	g.setColor(1, 1, 1, 1)
	if T.prompt then
		g.setColor(0, 0, 0, 0.96); g.rectangle("fill", a.w / 2 - 240, a.h / 2 - 46, 480, 92)
		g.setColor(1, 1, 1, 1); g.print(T.prompt.label .. " (Enter/Esc)", a.w / 2 - 226, a.h / 2 - 29)
		g.print(T.prompt.text .. "_", a.w / 2 - 226, a.h / 2 + 4)
	end
end

return T
