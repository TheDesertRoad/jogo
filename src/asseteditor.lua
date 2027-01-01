-- Unified text editor for NPCs, player forms, particles, rules, backgrounds,
-- materials, water, weather, parallax and shared sound aliases.
local A={active=false}
local O=require("src.options")
local floor,min,max=math.floor,math.min,math.max
local TYPES={"NPCs","Player","Particles","Gameplay","Backgrounds","Materials","Water","Weather","Parallax","Post","Sounds","Settings","Music","Core"}
local MAP={
 NPCs={dir="assets/npcs",title="NPC / Entity definitions",ext="txt"},
 Player={dir="assets/player",title="Pip player definition",ext="txt"},
 Particles={dir="assets/particles",title="Particle definitions",ext="txt"},
 Gameplay={dir="assets/gameplay",title="Gameplay rules",ext="txt"},
 Backgrounds={dir="assets/backgrounds",title="Background definitions",ext="txt"},
 Materials={dir="assets/materials",title="Tile material definitions",ext="txt"},
 Water={dir="assets/water",title="Water profiles and tile overrides",ext="txt"},
 Weather={dir="assets/weather",title="Weather particle profiles",ext="txt"},
 Parallax={dir="assets/parallax",title="Foreground parallax stacks",ext="txt"},
 Post={dir="assets/postprocessing",title="Post-processing profiles",ext="txt"},
 Sounds={dir="assets/sounds",title="Shared sound aliases",ext="txt"},
 Settings={dir="assets/settings",title="Global values and event sounds/particles",ext="txt"},
 Music={dir="assets/music",title="Music track aliases",ext="txt"},
 Core={dir="assets",title="Core config and lighting (config.txt, lighting.txt)",ext="txt"}
}
local FLAGS={
 NPCs={"invincible","fireproof","stacked","mover","camtrack","start_hidden","start_off","rotates","edge_turn","fly","tail","shellslide","immune_ice","shoot","lit","tide","breakable","solid","semisolid","liquid","hidden","climb","block_light","once","loop","collide","fade","add","grabbable","hits_walls","environment","stompable","boomerang","breaks","edible","flutter","instant","pound","pulse","spot","sweep","quake"},
 Player={"breaks","mega","fly","tail","shellslide","waterrun"},
 Particles={"fade","add","collide"},
 Gameplay={"crouch","reserve_item","grab","grab_jump","ground_pound","ground_pound_underwater","wall_jump","wall_jump_underwater","triple_jump","triple_jump_underwater","twirl"},
 Materials={"solid","semisolid","liquid","block_light","climb","breakable","container","coin","goal","lock","pipe","donut"},
 Water={"enabled","pixelated"},
 Weather={"collide"},
 Post={"enabled"},
 Parallax={"repeat_x","repeat_y","flip_x","enabled"},
 Backgrounds={"foreground","repeat_x","repeat_y","flip_x"}
}
local BUILTIN={
 kind={"enemy","item","platform","trigger","light","prop","hazard","switch","start","node","spawner","cannon","emitter","mount","rod","shot"},
 category={"enemies","objects","items","bosses","triggers","gadgets","effects","lights"},
 ai={"ambush","bolt","boss","burner","burst","chase","climb","cloud","crawl","crush","dive","drift","egg","falling","flee","flop","fly","homing","hop","hopfly","keg","launcher","leap","leash","lunge","missile","orbit","plant","pursue","roll","rotate","seed","shot","shy","sink","skate","still","swim","swing","swoop","thread","thrower","walk","wiggle"},
 action={"ambient","autopilot","body","camera","container","physics_box","counter","generic","goal","hide","hurt","level","message","music","none","post","quicksand","rotator","scroll","secret","shake","swim","warp","weather","wind"},
 shape={"tile","sprite","image","pixel","circle","leaf"},
 stomp={"anger","collapse","hurt","kill","shell"},
 dir={"up","down","left","right"},
 liquid={"water","lava","poison"},
 material={"nonsolid","solid","ice","lava","liquid","semisolid","spring","conveyor","climb","hurt"},
 effect={"blur","wave","underwater","pixel"},
 type={"rain","snow","leaves","embers","ash","bubbles","wind"},
 down={"small","none","big"}
}
local function trim(s) return tostring(s or ""):gsub("^%s+",""):gsub("%s+$","") end
local function base(s) return tostring(s or ""):gsub("\\","/"):match("([^/]+)$") or tostring(s or "") end
local function ext(s) return tostring(s or ""):match("%.([%w]+)$") end
local function clean(s,def)
 s=trim(s):lower():gsub("%.[^%.]*$",""):gsub("[^%w_%-]","_"):gsub("%-","_"):gsub("_+","_"):gsub("^_+",""):gsub("_+$","")
 return s~="" and s or def or "new_asset"
end
local function split(s)
 local out={}; for v in tostring(s or ""):gmatch("[^,]+") do v=trim(v); if v~="" then out[#out+1]=v end end; return out
end
local function join(t) return table.concat(t or {},",") end
local function parseValue(s)
 s=tostring(s or ""):gsub("\r","")
 local n=tonumber(s); if n~=nil then return n end
 if s=="true" then return true elseif s=="false" then return false end
 return s
end
local function readPath(path)
 local f=io.open(path,"rb"); if not f then return nil end
 local d=f:read("*a"); f:close(); return d
end
local function sourcePath()
 local p; pcall(function() p=love.filesystem.getSource() end); return p
end
local function writePath(path,data)
 local src=sourcePath()
 if src and src~="" then
  local f=io.open(src.."/"..path,"wb")
  if f then local ok,err=f:write(data); f:close(); if ok then return true end; return false,err end
 end
 return love.filesystem.write(path,data)
end
local function readFile(path)
 local ok,data=pcall(love.filesystem.read,path)
 if ok and type(data)=="string" then return data end
 local src=sourcePath(); if src then return readPath(src.."/"..path) end
end
-- Keep line order and comments so editing a definition does not erase its notes.
local function parseDoc(data)
 local doc={root={},rootOrder={},sections={},sectionOrder={},leading={},trailing={}}
 local cur=doc.root; local order=doc.rootOrder; local pending=doc.leading
 for raw in (tostring(data or "").."\n"):gmatch("(.-)\n") do
  local line=raw:gsub("\r","")
  local name=line:match("^%s*%[([^%]]+)%]%s*$")
  if name then
   local sec={id=name,props={},order={},comments=pending}; pending={}
   doc.sections[#doc.sections+1]=sec; doc.sectionOrder[#doc.sectionOrder+1]=sec
   cur,order=sec.props,sec.order
  elseif line:match("^%s*[;#]") or trim(line)=="" then
   pending[#pending+1]=line
  else
   local k,v=line:match("^([%w_]+)=(.*)$")
   if k then
    if cur[k]==nil then order[#order+1]=k end
    cur[k]=parseValue(v)
    cur.__comments=cur.__comments or {}
    cur.__comments[k]=pending; pending={}
   else pending[#pending+1]=line end
  end
 end
 doc.trailing=pending
 return doc
end
local function orderedKeys(t,order)
 local out,seen={},{}
 for _,k in ipairs(order or {}) do if t[k]~=nil and not seen[k] then out[#out+1]=k; seen[k]=true end end
 local rest={}; for k,v in pairs(t or {}) do if k~="id" and k~="__comments" and v~=nil and not seen[k] then rest[#rest+1]=k end end
 table.sort(rest); for _,k in ipairs(rest) do out[#out+1]=k end
 return out
end
local function serializeDoc(doc)
 local lines={}
 local function comments(c) for _,v in ipairs(c or {}) do lines[#lines+1]=v end end
 comments(doc.leading)
 local function writeProps(t,order)
  for _,k in ipairs(orderedKeys(t,order)) do
   comments(t.__comments and t.__comments[k]); lines[#lines+1]=k.."="..tostring(t[k]):gsub("[\r\n]"," ")
  end
 end
 writeProps(doc.root,doc.rootOrder)
 for _,sec in ipairs(doc.sectionOrder) do
  comments(sec.comments); lines[#lines+1]="["..sec.id.."]"; writeProps(sec.props,sec.order)
 end
 comments(doc.trailing)
 return table.concat(lines,"\n").."\n"
end
local function listFiles(dir)
 local out={}; local ok,items=pcall(love.filesystem.getDirectoryItems,dir)
 if not ok or type(items)~="table" then return out end
 for _,f in ipairs(items) do if f:lower():match("%.txt$") then out[#out+1]=f end end
 table.sort(out); return out
end
local function imageFiles(dir)
 local out={}; local ok,items=pcall(love.filesystem.getDirectoryItems,dir)
 if not ok then return out end
 for _,f in ipairs(items) do if f:lower():match("%.png$") or f:lower():match("%.jpg$") then out[#out+1]=f end end
 table.sort(out); return out
end
local function initialDoc(kind,name)
 local d=parseDoc("")
 if kind=="NPCs" then
  local imgs=imageFiles(MAP.NPCs.dir); d.root.image=imgs[1] or "coin.png"; d.root.frame_w=16; d.root.frame_h=16; d.root.kind="enemy"; d.root.ai="walk"; d.root.category="enemies"; d.root.speed=30; d.root.damage=1; d.root.props="speed,damage,on_killed,on_touched,on_start"
  d.root.inputs="activate,enable,disable,toggle,kill,spawn,show,hide,increment,decrement,reset,setsprite,setcolor,setstate,setwarp,setlevel,set,message,sound,music,shake,effect,form,give,star,launch,freeze"
 elseif kind=="Player" then
  d.root.image="player.png"; d.sectionOrder={}; d.sections={}
 elseif kind=="Particles" then d.root.shape="circle"; d.root.count=1; d.root.life=1; d.root.size=3; d.root.color="255,255,255"
 elseif kind=="Gameplay" then d.root.gravity_scale=1; d.root.crouch=1; d.root.reserve_item=1; local s={id="game",props={lives=3,coins_per_life=100,timer_rate=2.5,first_level=1},order={"lives","coins_per_life","timer_rate","first_level"},comments={}}; d.sections={s}; d.sectionOrder={s}
 elseif kind=="Backgrounds" then d.root.color="0,0,0"; local imgs=imageFiles(MAP.Backgrounds.dir); local s={id="layer",props={image=imgs[1] or "near.png",speed=0.5,drift=0},order={"image","speed","drift"},comments={}}; d.sections={s}; d.sectionOrder={s}
 elseif kind=="Materials" then d.root.solid=1
 elseif kind=="Water" then d.root.enabled=1; d.root.apply="surface"; d.root.intensity=2; d.root.speed=24; d.root.direction=0; d.root.wavelength=48; d.root.flow=6; d.root.distort=0.6; d.root.pixelated=1; d.root.foam=2; d.root.foam_color="230,250,255"; d.root.foam_alpha=0.7; d.root.alpha=1
 elseif kind=="Weather" then d.root.angle=90; d.root.speed=40; d.root.density=4; d.root.size=2; d.root.color="255,255,255"; d.root.alpha=0.8; d.root.sway=0; d.root.shape="circle"
 elseif kind=="Parallax" then local imgs=imageFiles(MAP.Parallax.dir); d.sections={{id="layer",props={image=imgs[1] or "assets/backgrounds/near.png",scroll_x=0.8,scroll_y=1,scale=1,repeat_x=1,repeat_y=0,alpha=1,enabled=1},order={"image","scroll_x","scroll_y","scale","repeat_x","repeat_y","alpha","enabled"},comments={}}}; d.sectionOrder=d.sections
 elseif kind=="Post" then d.root.effect="wave"; d.root.strength=1; d.root.angle=0; d.root.enabled=1
 elseif kind=="Music" then
  local sec={id="aliases",props={theme="Overworld"},order={"theme"},comments={}}
  d.sections={sec}; d.sectionOrder={sec}
 elseif kind=="Core" then
  d.root.pixel=2
 elseif kind=="Sounds" then
  local aliases={jump="jump",hurt="hurt",fire="fire",kick="kick",stomp="stomp",["break"]="break",die="die",splash="splash",swim="swim",warp="warp",coin="coin",item="item",power="power",life="life",clear="clear",bump="bump"}
  local order={"jump","hurt","fire","kick","stomp","break","die","splash","swim","warp","coin","item","power","life","clear","bump"}
  local sec={id="aliases",props=aliases,order=order,comments={}}
  d.sections={sec}; d.sectionOrder={sec}
 end
 d.rootOrder=orderedKeys(d.root,{})
 return d
end
local function valueList(v) local a={}; for _,x in ipairs(v or {}) do a[#a+1]=x end; return a end
local function activeProps()
 if not A.doc then return nil,nil end
 if A.kind=="Player" and A.section=="root" then return A.doc.root,A.doc.rootOrder end
 if A.section=="root" then return A.doc.root,A.doc.rootOrder end
 for _,sec in ipairs(A.doc.sectionOrder) do if sec.id==A.section then return sec.props,sec.order end end
 return A.doc.root,A.doc.rootOrder
end
local function isSoundKey(key)
 if key:match("^options_") or key:match("_config$") then return false end
 return key=="sound" or key:match("^sound_")~=nil or key:match("_sound$")~=nil
end
local function isParticleKey(key)
 if key=="particle_x" or key=="particle_y" or key:match("^options_") or key:match("_config$") then return false end
 return key=="particle" or key:match("^particle_")~=nil or key:match("_particle$")~=nil
end
local function isMusicKey(key)
 if key:match("^options_") or key:match("_config$") then return false end
 return key=="music" or key:match("^music_")~=nil
end
local function allValues(kind,key)
 local out,seen={},{}
 local function add(v) if v~=nil and tostring(v)~="" and not seen[tostring(v)] then seen[tostring(v)]=true; out[#out+1]=tostring(v) end end
 if A.R then
  local registries={A.R.npcs,A.R.particles,A.R.backgrounds,A.R.materials,A.R.waters,A.R.gameplay,A.R.weather,A.R.parallax}
  for _,registry in ipairs(registries) do
   for _,d in pairs(registry or {}) do
    if type(d)=="table" and d[key]~=nil then add(d[key]) end
    for _,sec in ipairs((type(d)=="table" and d.sections) or {}) do if sec[key]~=nil then add(sec[key]) end end
   end
  end
 end
 for _,v in ipairs(BUILTIN[key] or {}) do add(v) end
 if key=="material" and A.R then for n in pairs(A.R.materials or {}) do add(n) end end
 if key=="down" and kind=="Player" then for n in pairs(A.R.forms or {}) do add(n) end; add("none") end
 if isParticleKey(key) and A.R then add("none"); for n in pairs(A.R.particles or {}) do add(n) end end
 if isSoundKey(key) and A.R then
  add("none")
  for n in pairs(A.R.sfx or {}) do add(n) end
  for n in pairs(A.R.soundAliases or {}) do add(n) end
  for k,v in pairs(A.R.playerSounds or {}) do if k~="id" then add(v) end end
  for _,f in ipairs(A.R.sfxFiles or {}) do add(f) end
 end
 if isMusicKey(key) and A.R then add("none"); for n in pairs(A.R.music or {}) do add(n) end end
 if key=="tile" and A.R then for n in ipairs(A.R.tileList or {}) do add(A.R.tileList[n]) end end
 table.sort(out)
 return out
end
local function imageChoices(dirs)
 local out,seen={}, {}
 for _,dir in ipairs(dirs) do
  for _,f in ipairs(imageFiles(dir)) do if not seen[f] then seen[f]=true; out[#out+1]=f end end
 end
 table.sort(out)
 return out
end
local function optionsFor(props,key)
 if A.kind=="Core" then return nil end
 local v=props and props["options_"..key]
 if v then return split(v) end
 if key:match("^options_") then return nil end
 if key=="image" and A.kind=="Player" then
  local out=imageChoices({"assets/player","assets"})
  if #out>0 then return out end
  return nil
 end
 if key=="image" and A.kind=="Parallax" then
  local out=imageChoices({"assets/parallax","assets/backgrounds"})
  if #out>0 then return out end
  return nil
 end
 if key=="image" or key=="shell_image" then
  local folder=(A.kind=="Player" and "assets/player") or (A.kind=="Particles" and "assets/particles") or (A.kind=="Backgrounds" and "assets/backgrounds") or (A.kind=="NPCs" and "assets/npcs") or (A.kind=="Weather" and "assets/weather") or (A.kind=="Parallax" and "assets/parallax") or (A.kind=="Post" and "assets/postprocessing")
  if folder then return imageFiles(folder) end
 end
 if key=="apply" then return {"surface","all"} end
 if (key=="form" or key=="down") and A.R then local out={}; for n in pairs(A.R.forms or {}) do out[#out+1]=n end; if key=="down" then out[#out+1]="none" end; table.sort(out); return out end
 if key=="state" and A.R then local out={}; for n in pairs(A.R.states or {}) do out[#out+1]=n end; table.sort(out); return out end
 if (key=="npc" or key=="shoot" or key=="into" or key=="stomp_into" or key=="spawn_on_death") and A.R then local out={}; for n in pairs(A.R.npcs or {}) do out[#out+1]=n end; table.sort(out); return out end
 if (key=="background" or key=="bg") and A.R then local out={}; for n in pairs(A.R.backgrounds or {}) do out[#out+1]=n end; table.sort(out); return out end
 if (key=="wave_set" or key=="water_set") and A.R then local out={}; for n in pairs(A.R.waters or {}) do out[#out+1]=n end; table.sort(out); return out end
 if isSoundKey(key) or isParticleKey(key) or isMusicKey(key) then return allValues(A.kind,key) end
 if key=="kind" or key=="category" or key=="ai" or key=="action" or key=="shape" or key=="material" or key=="effect" or key=="type" or key=="down" or key=="tile" or key=="stomp" or key=="dir" or key=="liquid" then return allValues(A.kind,key) end
 return nil
end
local function flagsFor()
 local base=FLAGS[A.kind] or {}; local p=activeProps(); local seen,out={},{}
 for _,k in ipairs(base) do if not seen[k] then seen[k]=true; out[#out+1]=k end end
 if p then
  for k,v in pairs(p) do
   if type(v)=="boolean" or ((tonumber(v)==0 or tonumber(v)==1) and (k:match("^on_") or k:match("_enabled$") or k:match("^is_") or k=="once" or k=="loop" or k=="collide" or k=="fade" or k=="add")) then
    if not seen[k] then seen[k]=true; out[#out+1]=k end
   end
  end
 end
 table.sort(out)
 return out
end
local function setValue(props,order,key,value)
 if props[key]==nil then order[#order+1]=key end
 props[key]=value
end
local function masterStem() return (A.R and A.R.masterPlayer) or "mario" end
local function masterFile() return masterStem()..".txt" end
local function isProtectedFile(kind,file)
 if not file then return false end
 if kind=="Player" and file==masterFile() then return true end
 if kind=="Core" and file=="config.txt" then return true end
 return false
end
local function currentFilePath() return MAP[A.kind].dir.."/"..A.file end
local function loadCurrent(file)
 A.file=file
 if not file then A.doc=nil; A.section="root"; return end
 local data=readFile(MAP[A.kind].dir.."/"..file)
 A.doc=parseDoc(data or ""); A.section="root"; A.scroll=0; A.message=data and "Loaded "..file or "New unsaved definition"
end
local function refreshFiles(prefer)
 A.files=listFiles(MAP[A.kind].dir)
 A.fileScroll=0
 if A.kind=="Player" and #A.files>0 then
  for i,f in ipairs(A.files) do if f==masterFile() then A.fileIndex=i; break end end
 end
 local chosen=prefer or A.files[A.fileIndex or 1]
 local found=false; for i,f in ipairs(A.files) do if f==chosen then A.fileIndex=i; found=true end end
 if not found and #A.files>0 then A.fileIndex=1; chosen=A.files[1] end
 if chosen then loadCurrent(chosen) else A.fileIndex=1; A.file=nil; A.doc=initialDoc(A.kind,"new") end
end
function A.open(R)
 A.R=R; A.active=true; A.kind=A.kind or "NPCs"; A.fileIndex=1; A.fileScroll=0; A.scroll=0; A.flagScroll=0; A.section="root"; A.menu=nil; A.input=nil; A.message="Choose a definition to edit"; refreshFiles()
end
function A.close() A.active=false; A.menu=nil; A.input=nil end
function A.isActive() return A.active end
local function renameFile(old,new)
 local oldPath=MAP[A.kind].dir.."/"..old; local newPath=MAP[A.kind].dir.."/"..new
 local data=readFile(oldPath); if not data then return false end
 local ok,err=writePath(newPath,data); if not ok then return false,err end
 if old~=new then
  local src=sourcePath(); if src then os.remove(src.."/"..oldPath) end
 end
 return true
end
local function save()
 if not A.doc then return end
 A.file=A.file or (A.kind=="Player" and masterFile()) or (clean(A.newName,"new_asset")..".txt")
 if not A.file:lower():match("%.txt$") then A.file=A.file..".txt" end
 local ok,err=writePath(currentFilePath(),serializeDoc(A.doc))
 if ok then
  A.message="Saved "..A.file
  A.files=listFiles(MAP[A.kind].dir)
  for i,f in ipairs(A.files) do if f==A.file then A.fileIndex=i end end
  if A.R and A.R.load then
   local success,result=pcall(A.R.load)
   if success then A.message=A.message.." · assets reloaded" else A.message="Saved, but reload failed: "..tostring(result) end
  end
  if A.kind=="Core" then pcall(O.load) end
 else A.message="Save failed: "..tostring(err) end
end
local function addSection(name)
 name=clean(name,"section")
 for _,s in ipairs(A.doc.sectionOrder) do if s.id==name then A.message="Section already exists"; return end end
 local s={id=name,props={},order={},comments={}}
 A.doc.sectionOrder[#A.doc.sectionOrder+1]=s; A.doc.sections=A.doc.sectionOrder; A.section=name; A.message="Added ["..name.."]"
end
local function setSectionValue(name,key,value)
 for _,s in ipairs(A.doc.sectionOrder) do if s.id==name then setValue(s.props,s.order,key,value); return end end
end
local function ask(label,value,done)
 A.input={label=label,text=tostring(value or ""),done=done}; A.skip=true
end
local function popup(x,y,opts,done)
 A.menu={x=x,y=y,items=opts,done=done,scroll=0}
end
local function deleteCurrent()
 if isProtectedFile(A.kind,A.file) then A.message=tostring(A.file).." is a protected master/core definition and cannot be deleted"; return end
 if not A.file then A.message="No saved file selected"; return end
 local src=sourcePath(); if src then os.remove(src.."/"..currentFilePath()) end
 A.message="Deleted "..A.file; refreshFiles()
end
local function duplicateCurrent()
 if not A.doc then return end
 ask("Copy name (without .txt)",A.file and A.file:gsub("%.txt$","_copy") or "new_copy",function(v)
  local name=clean(v,"new_copy")..".txt"
  local path=MAP[A.kind].dir.."/"..name
  if readFile(path) then A.message="That file already exists"; return end
  local ok,err=writePath(path,serializeDoc(A.doc)); if ok then refreshFiles(name); A.message="Created "..name else A.message="Copy failed: "..tostring(err) end
 end)
end
local function newCurrent()
 if A.kind=="Player" then
  ask("New form name", "new_form", function(v)
   local name=clean(v,"new_form"); addSection(name)
   local sec
   for _,s in ipairs(A.doc.sectionOrder) do if s.id==name then sec=s end end
   if sec then sec.props.w=12; sec.props.h=24; sec.props.down="small"; sec.order={"w","h","down"} end
  end)
  return
 end
 ask("New definition filename", "new_"..A.kind:lower(), function(v)
  local name=clean(v,"new_asset")..".txt"
  A.doc=initialDoc(A.kind,name); A.file=name; A.newName=nil; A.section="root"; A.message="New definition: "..name
 end)
end
local function fieldRows()
 local p,order=activeProps(); local out={}
 if not p then return out end
 for _,k in ipairs(orderedKeys(p,order)) do out[#out+1]=k end
 return out
end
local function rectHit(x,y,r) return x>=r.x and y>=r.y and x<r.x+r.w and y<r.y+r.h end
local function bounds()
 local w,h=love.graphics.getDimensions()
 return 10,10,w-20,h-20
end
local function layout()
 local x,y,w,h=bounds(); local out={}; local function add(id,rx,ry,rw,rh,fn,kind,key) out[#out+1]={id=id,x=rx,y=ry,w=rw,h=rh,fn=fn,kind=kind,key=key} end
 -- type tabs: two rows of seven
 local tabCols=7; local tabw=(w-12)/tabCols
 for i,t in ipairs(TYPES) do
  local row=floor((i-1)/tabCols); local col=(i-1)%tabCols
  add("type:"..t,x+6+col*tabw,y+30+row*27,tabw-2,25,function() A.kind=t; A.fileIndex=1; A.fileScroll=0; A.scroll=0; A.flagScroll=0; refreshFiles() end,"tab",t)
 end
 -- file list and top controls
 local listX,listY,listW,listH=x+6,y+92,190,h-122
 local mainX,mainW=x+204,w-210
 local compact=mainW<500
 if not compact then
  add("New",mainX,listY,42,24,newCurrent,"button")
  add("Copy",mainX+44,listY,42,24,duplicateCurrent,"button")
  add("Rename",mainX+88,listY,54,24,function()
   if not A.file then A.message="Save the new definition first"; return end
   ask("Rename file",A.file:gsub("%.txt$",""),function(v)
    if isProtectedFile(A.kind,A.file) then A.message=tostring(A.file).." is a protected file and cannot be renamed"; return end
    local nn=clean(v,"asset")..".txt"; local ok,err=renameFile(A.file,nn)
    if ok then refreshFiles(nn); A.message="Renamed to "..nn else A.message="Rename failed: "..tostring(err) end
   end)
  end,"button")
  add("Delete",mainX+144,listY,44,24,deleteCurrent,"button")
  add("Save",mainX+190,listY,42,24,save,"button")
  add("Reload",mainX+234,listY,48,24,function() if A.R then local ok,r=pcall(A.R.load); if A.kind=="Core" then pcall(O.load) end; A.message=ok and "Assets rescanned" or tostring(r) end; refreshFiles(A.file) end,"button")
  add("Add field",mainX+284,listY,66,24,function()
   ask("New property (key=value)","custom=value",function(v)
    local k,val=v:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if not k then A.message="Use key=value"; return end
    local p,o=activeProps(); setValue(p,o,k,parseValue(val)); A.message="Added "..k
   end)
  end,"button")
  add(A.kind=="Player" and "+ State" or "+ Sect",mainX+352,listY,62,24,function()
   if A.kind=="Player" then
    ask("New player state name (state_ prefix added)","state_new",function(v)
     local name=clean(v,"state_new"); if not name:match("^state_") then name="state_"..name end; addSection(name)
    end)
   else ask("New section name","layer",addSection) end
  end,"button")
  add("- Sect",mainX+416,listY,62,24,function()
   if A.section=="root" then A.message="Select a section first"; return end
   for i,s in ipairs(A.doc.sectionOrder) do if s.id==A.section then table.remove(A.doc.sectionOrder,i); break end end
   A.doc.sections=A.doc.sectionOrder; A.section="root"; A.message="Section removed"
  end,"button")
 else
  -- Two compact rows keep all controls reachable in smaller editor windows.
  add("New",mainX,listY,42,24,newCurrent,"button")
  add("Copy",mainX+44,listY,42,24,duplicateCurrent,"button")
  add("Rename",mainX+88,listY,54,24,function()
   if not A.file then A.message="Save the new definition first"; return end
   ask("Rename file",A.file:gsub("%.txt$",""),function(v)
    if isProtectedFile(A.kind,A.file) then A.message=tostring(A.file).." is a protected file and cannot be renamed"; return end
    local nn=clean(v,"asset")..".txt"; local ok,err=renameFile(A.file,nn)
    if ok then refreshFiles(nn); A.message="Renamed to "..nn else A.message="Rename failed: "..tostring(err) end
   end)
  end,"button")
  add("Delete",mainX+144,listY,44,24,deleteCurrent,"button")
  add("Save",mainX+190,listY,42,24,save,"button")
  add("Reload",mainX,listY+26,48,24,function() if A.R then local ok,r=pcall(A.R.load); if A.kind=="Core" then pcall(O.load) end; A.message=ok and "Assets rescanned" or tostring(r) end; refreshFiles(A.file) end,"button")
  add("Add field",mainX+50,listY+26,66,24,function()
   ask("New property (key=value)","custom=value",function(v)
    local k,val=v:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if not k then A.message="Use key=value"; return end
    local p,o=activeProps(); setValue(p,o,k,parseValue(val)); A.message="Added "..k
   end)
  end,"button")
  add(A.kind=="Player" and "+ State" or "+ Sect",mainX+118,listY+26,62,24,function()
   if A.kind=="Player" then
    ask("New player state name (state_ prefix added)","state_new",function(v)
     local name=clean(v,"state_new"); if not name:match("^state_") then name="state_"..name end; addSection(name)
    end)
   else ask("New section name","layer",addSection) end
  end,"button")
  add("- Sect",mainX+182,listY+26,62,24,function()
   if A.section=="root" then A.message="Select a section first"; return end
   for i,s in ipairs(A.doc.sectionOrder) do if s.id==A.section then table.remove(A.doc.sectionOrder,i); break end end
   A.doc.sections=A.doc.sectionOrder; A.section="root"; A.message="Section removed"
  end,"button")
 end
 -- list rows
 local top=listY+26
 local visible=max(1,floor((listH-30)/21))
 A.fileScroll=max(0,min(max(0,#(A.files or {})-visible),A.fileScroll or 0))
 for i=(A.fileScroll or 0)+1,min(#(A.files or {}),(A.fileScroll or 0)+visible) do
  local f=A.files[i]
  local rowY=top+(i-(A.fileScroll or 0)-1)*21
  add("file:"..f,listX,rowY,listW,20,function() A.fileIndex=i; loadCurrent(f) end,"file",f)
 end
 -- selected file name / section picker
 local infoY=compact and listY+54 or listY+29
 add("fileinfo",mainX,infoY,mainW,18,nil,"label",(MAP[A.kind].dir.."/"..(A.file or "(new)")))
 local secs={{id="root",label="ROOT"}}
 for _,s in ipairs((A.doc and A.doc.sectionOrder) or {}) do secs[#secs+1]={id=s.id,label="["..s.id.."]"} end
 local secY=infoY+20
 add("section-picker",mainX,secY,min(240,mainW),21,function()
  local opts={}; for _,s in ipairs(secs) do opts[#opts+1]=s.id end
  popup(mainX,secY+21,opts,function(v) A.section=v; A.scroll=0; A.flagScroll=0 end)
 end,"section",A.section)
 -- Flag chips have their own scroll region so large NPC flag lists never push
 -- the editable properties off-screen on smaller windows.
 local flags=flagsFor(); local chipY=secY+27; local chipW=108; local chipH=20; local per=max(1,floor(mainW/chipW))
 local rowH=23; local bottomY=y+h-24
 local maxFlagRows=max(1,floor((bottomY-chipY-18-4*rowH)/chipH))
 local allFlagRows=math.ceil(#flags/per)
 local visibleFlagRows=min(allFlagRows,maxFlagRows)
 A.maxFlagScroll=max(0,allFlagRows-visibleFlagRows)
 A.flagScroll=max(0,min(A.maxFlagScroll,A.flagScroll or 0))
 local firstFlag=(A.flagScroll or 0)*per+1
 local lastFlag=min(#flags,firstFlag+visibleFlagRows*per-1)
 for i=firstFlag,lastFlag do
  local k=flags[i]; local row=floor((i-firstFlag)/per); local col=(i-firstFlag)%per
  add("flag:"..k,mainX+col*chipW,chipY+row*chipH,chipW-3,chipH,function()
   local p,o=activeProps(); local was=p[k]==true or tonumber(p[k])==1
   setValue(p,o,k,was and 0 or 1)
  end,"flag",k)
 end
 local flagsHeight=visibleFlagRows*chipH
 local fieldY=chipY+flagsHeight+8
 add("flagtitle",mainX,chipY-1,mainW,18,nil,"subhead",("FLAGS  ·  %d/%d rows"):format(min((A.flagScroll or 0)+visibleFlagRows,allFlagRows),allFlagRows))
 add("fieldtitle",mainX,fieldY,mainW,18,nil,"subhead","PROPERTIES / INPUTS / OUTPUTS")
 fieldY=fieldY+20
 local fields=fieldRows(); local visibleFields=max(1,floor((bottomY-fieldY)/rowH)); A.maxScroll=max(0,#fields-visibleFields)
 for i=1,visibleFields do
  local idx=i+A.scroll; local k=fields[idx]
  if k then
   local rowY=fieldY+(i-1)*rowH; local p=activeProps(); local val=p[k]
   add("key:"..k,mainX,rowY,138,rowH-2,function() ask("Property key",k,function(v)
    local np,no=activeProps(); if v=="" or v==k then return end
    local value=np[k]; np[k]=nil; for n,z in ipairs(no) do if z==k then no[n]=v end end; setValue(np,no,v,value); A.message="Renamed property"
   end) end,"key",k)
   add("value:"..k,mainX+141,rowY,mainW-176,rowH-2,function()
    local np,no=activeProps(); local opts=optionsFor(np,k)
    if opts and #opts>0 then popup(mainX+141,rowY+rowH,opts,function(v) setValue(np,no,k,parseValue(v)); A.message=k.." = "..v end)
    else ask(k,np[k],function(v) setValue(np,no,k,parseValue(v)); A.message="Updated "..k end) end
   end,"value",k)
   add("remove:"..k,mainX+mainW-31,rowY,29,rowH-2,function() local np,no=activeProps(); np[k]=nil; for n,z in ipairs(no) do if z==k then table.remove(no,n); break end end; A.message="Removed "..k end,"remove",k)
  end
 end
 return out,{x=x,y=y,w=w,h=h,listX=listX,listY=listY,listW=listW,listH=listH,visible=visible,mainX=mainX,mainW=mainW,top=top,chipY=chipY,fieldY=fieldY,bottomY=bottomY}
end
function A.mouse(mx,my,b)
 if not A.active then return end
 if A.input then return end
 local m=A.menu
 if m then
  A.menu=nil
  local i=floor((my-m.y)/19)+1+m.scroll
  if mx>=m.x and mx<m.x+192 and my>=m.y and my<m.y+min(14,#m.items-m.scroll)*19 and m.items[i] then m.done(m.items[i]) end
  return
 end
 local widgets,meta=layout()
 if b==2 then
  for _,w in ipairs(widgets) do
   if (w.kind=="key" or w.kind=="value") and rectHit(mx,my,w) then
    local p,o=activeProps(); p[w.key]=nil; for i,k in ipairs(o) do if k==w.key then table.remove(o,i); break end end; A.message="Removed "..w.key; return
   end
  end
  return
 end
 if b~=1 then return end
 for _,w in ipairs(widgets) do if rectHit(mx,my,w) and w.fn then w.fn(); return end end
end
function A.wheel(y)
 if not A.active then return end
 if A.menu then A.menu.scroll=max(0,min(#A.menu.items-1,A.menu.scroll-y)); return end
 local mx=love.mouse.getX(); local my=love.mouse.getY and love.mouse.getY() or 0
 local _,meta=layout()
 if mx<meta.listX+meta.listW then A.fileScroll=max(0,min(max(0,#(A.files or {})-(meta.visible or 10)),(A.fileScroll or 0)-y))
 elseif my>=meta.chipY and my<meta.fieldY then A.flagScroll=max(0,min(A.maxFlagScroll or 0,(A.flagScroll or 0)-y))
 else A.scroll=max(0,min(A.maxScroll or 0,A.scroll-y)) end
end
local function uiConfirm(k)
	return O.matches("ui_confirm",k) or (k=="kpenter" and O.get("ui_confirm")=="return")
end

function A.key(k)
	if not A.active then return end

	if A.input then
		local q=A.input
		if uiConfirm(k) then
			A.input=nil
			q.done(q.text)
		elseif O.matches("ui_cancel",k) then
			A.input=nil
		elseif O.matches("ui_backspace",k) then
			q.text=q.text:sub(1,-2)
		end
	elseif A.menu and O.matches("ui_cancel",k) then
		A.menu=nil
	elseif O.matches("ui_cancel",k) then
		A.close()
	elseif uiConfirm(k) and A.doc then
		save()
	elseif O.matches("ui_up",k) or O.matches("ui_down",k) then
		A.scroll=max(0,min(A.maxScroll or 0,A.scroll+(O.matches("ui_down",k) and 1 or -1)))
	end
end
function A.text(t) if A.input and not A.skip then A.input.text=A.input.text..t end end
local function readDropped(file)
 local filename
 if file and file.getFilename then local ok,v=pcall(file.getFilename,file); if ok then filename=v end end
 if filename then local d=readPath(filename); if d then return d,filename end end
 if file and file.read then
  if file.open then pcall(file.open,file,"r") end
  local ok,d=pcall(file.read,file); if file.close then pcall(file.close,file) end
  if ok and type(d)=="string" then return d,filename end
 end
 return nil,filename
end
function A.drop(file)
 if not A.active then return false end
 local data,filename=readDropped(file); local name=base(filename or (file and file.getFilename and file:getFilename()) or "import.txt")
 local extn=(ext(name) or ""):lower()
 if extn=="txt" then
  if not data then A.message="Could not read dropped text file"; return true end
  if A.kind=="Player" and clean(name)~=masterStem() then
   -- Legacy power-up definitions can be dropped onto Player and merged as
   -- named sections in the master player TXT instead of replacing it.
   if not A.doc or A.file~=masterFile() then loadCurrent(masterFile()) end
   local incoming=parseDoc(data)
   if incoming.root.image then A.doc.root.image=incoming.root.image end
   local merged=0
   if #incoming.sectionOrder>0 then
    for _,sec in ipairs(incoming.sectionOrder) do
     local found
     for _,oldSec in ipairs(A.doc.sectionOrder) do if oldSec.id==sec.id then found=oldSec end end
     if found then found.props,found.order=sec.props,sec.order
     else A.doc.sectionOrder[#A.doc.sectionOrder+1]=sec end
     merged=merged+1
    end
   else
    local secName=clean(name,"form"); local found
    for _,oldSec in ipairs(A.doc.sectionOrder) do if oldSec.id==secName then found=oldSec end end
    local sec={id=secName,props=incoming.root,order=incoming.rootOrder,comments=incoming.leading}
    if found then found.props,found.order=sec.props,sec.order else A.doc.sectionOrder[#A.doc.sectionOrder+1]=sec end
    merged=1
   end
   A.doc.sections=A.doc.sectionOrder; A.file=masterFile(); A.section=clean(name,"form"); A.scroll=0
   A.message="Merged "..merged.." player section(s) from "..name.." into "..masterFile()
  else
   local target= A.kind=="Player" and masterFile() or (clean(name)..".txt")
   A.file=target; A.doc=parseDoc(data); A.section="root"; A.scroll=0; A.message="Imported "..name.." — save to write into "..MAP[A.kind].dir
  end
  return true
 elseif extn=="png" or extn=="jpg" or extn=="jpeg" then
  if not data then A.message="Could not read dropped image"; return true end
  local targetName=clean(name,"image").."."..extn
  if A.kind=="NPCs" or A.kind=="Player" or A.kind=="Particles" or A.kind=="Backgrounds" or A.kind=="Weather" or A.kind=="Parallax" or A.kind=="Post" then
   local target=MAP[A.kind].dir.."/"..targetName
   local ok,err=writePath(target,data)
   if not ok then A.message="Image import failed: "..tostring(err); return true end
   local p,o=activeProps()
   setValue(p,o,"image",targetName)
   A.message="Imported image "..targetName
  else
   A.message="Images are not used by this asset type"
  end
  return true
 end
 A.message="Drop a .txt definition or PNG/JPG image"; return true
end
local function drawButton(g,r,text,on)
 g.setColor(on and 0.68 or 0.19,on and 0.43 or 0.2,on and 0.16 or 0.27,0.98); g.rectangle("fill",r.x,r.y,r.w,r.h,3,3)
 g.setColor(1,1,1); g.printf(text,r.x+3,r.y+4,r.w-6,"center")
end
function A.draw()
 if not A.active then return end
 A.skip=false
 local g=love.graphics; local widgets,meta=layout(); local x,y,w,h=bounds()
 g.setColor(0,0,0,0.88); g.rectangle("fill",0,0,g.getWidth(),g.getHeight())
 g.setColor(0.12,0.13,0.18,1); g.rectangle("fill",x,y,w,h,6,6)
 g.setColor(0.22,0.25,0.34,1); g.rectangle("fill",x,y,w,27,6,6)
 g.setColor(1,1,1); g.print("ASSET DEFINITION EDITOR  ·  plain text / live reload",x+9,y+6)
 -- tabs and panes
 for _,r in ipairs(widgets) do
  if r.id:match("^type:") then drawButton(g,r,r.key,A.kind==r.key) end
 end
 g.setColor(0.08,0.09,0.13); g.rectangle("fill",meta.listX,meta.listY,meta.listW,meta.listH)
 g.setColor(0.85,0.86,0.9); g.print("FILES  ·  "..#(A.files or {}),meta.listX+6,meta.listY+6)
 local listTop=meta.listY+26; local visible=meta.visible or max(1,floor((meta.listH-30)/21))
 for i=(A.fileScroll or 0)+1,min(#(A.files or {}),(A.fileScroll or 0)+visible) do
  local f=A.files[i]; local ry=listTop+(i-(A.fileScroll or 0)-1)*21
  local rr={x=meta.listX+2,y=ry,w=meta.listW-4,h=19}
  if f==A.file then g.setColor(0.38,0.3,0.15) else g.setColor(0.16,0.17,0.22) end
  g.rectangle("fill",rr.x,rr.y,rr.w,rr.h,2,2); g.setColor(1,1,1); g.setScissor(rr.x+4,rr.y,rr.w-8,rr.h); g.print(f,rr.x+5,rr.y+2); g.setScissor()
 end
 g.setColor(0.08,0.09,0.13); g.rectangle("fill",meta.mainX,meta.listY,meta.mainW,meta.listH)
 for _,r in ipairs(widgets) do
  if r.id:match("^type:") then
  elseif r.id:match("^file:") then
   -- file rows are drawn from the scrolled list above
  elseif r.id=="section-picker" then drawButton(g,r,"Section: "..tostring(r.key).."  ▾",false)
  elseif r.kind=="button" then drawButton(g,r,r.id,false)
  elseif r.kind=="file" then
   -- file list rows are drawn separately with their selected state
  elseif r.kind=="label" or r.kind=="subhead" then g.setColor(0.78,0.82,0.92); g.print(r.key or "",r.x+3,r.y+2)
  elseif r.kind=="flag" then
   local p=activeProps(); local on=p and (tonumber(p[r.key])==1 or p[r.key]==true)
   g.setColor(on and 0.2 or 0.16,on and 0.47 or 0.18,on and 0.25 or 0.23); g.rectangle("fill",r.x,r.y,r.w,r.h,2,2)
   g.setColor(1,1,1); g.print((on and "[x] " or "[ ] ")..r.key,r.x+4,r.y+3)
  elseif r.kind=="key" then
   g.setColor(0.16,0.18,0.25); g.rectangle("fill",r.x,r.y,r.w,r.h,2,2); g.setColor(0.9,0.92,0.97); g.printf(r.key,r.x+5,r.y+4,r.w-10,"left")
  elseif r.kind=="value" then
   local p=activeProps(); local val=tostring(p and p[r.key] or "")
   local opts=optionsFor(p,r.key); local label=val..((opts and #opts>0) and "  ▾" or "")
   g.setColor(0.08,0.1,0.15); g.rectangle("fill",r.x,r.y,r.w,r.h,2,2); g.setColor(1,1,1); g.setScissor(r.x+5,r.y,r.w-10,r.h); g.print(label,r.x+5,r.y+4); g.setScissor()
  elseif r.kind=="remove" then drawButton(g,r,"×",false) end
 end
 g.setColor(0.86,0.9,0.98); g.printf(A.message or "",meta.mainX,meta.y+meta.h-22,meta.mainW,"left")
 if A.input then
  g.setColor(0,0,0,0.92); g.rectangle("fill",g.getWidth()/2-220,g.getHeight()/2-38,440,76,5,5)
  g.setColor(1,1,1); g.print(A.input.label.."  (Enter / Esc)",g.getWidth()/2-206,g.getHeight()/2-29)
  g.setColor(0.12,0.14,0.2); g.rectangle("fill",g.getWidth()/2-206,g.getHeight()/2-4,412,24)
  g.setColor(1,1,1); g.print(A.input.text.."_",g.getWidth()/2-200,g.getHeight()/2)
 end
 if A.menu then
  local m=A.menu; local n=min(14,#m.items-m.scroll)
  m.x,m.y=max(4,min(m.x,g.getWidth()-196)),max(4,min(m.y,g.getHeight()-n*19-8))
  g.setColor(0.03,0.04,0.07,1); g.rectangle("fill",m.x,m.y,192,n*19+4)
  for i=1,n do g.setColor(1,1,1); g.print(tostring(m.items[i+m.scroll]),m.x+5,m.y+(i-1)*19+2) end
 end
end
return A
