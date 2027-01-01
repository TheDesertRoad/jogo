-- World maps use the same tile/entity/section representation as levels so the
-- existing editor, palettes, inspectors, undo stack and renderers are reused.
local V=require('src.level')
local R=require('src.res')
local W={}
local function dir()
 local d=tostring(R.path('worlds_dir','assets/worlds') or 'assets/worlds'):gsub('\\','/'):gsub('/+$','')
 return d~='' and d or 'assets/worlds'
end
W.dir=dir
local function path(n) return dir()..'/'..tostring(n)..'.txt' end
function W.key(x,y) return V.key(x,y) end
function W.section()
 local s=V.section(); s.width=80; s.height=45; s.bg='bg_overworld'; s.music='Overworld'; return s
end
function W.parse(txt)
 local meta={kind='world',name='New world',start_node='start',player_x=4,player_y=4,grid=16,zoom=2,show_grid=1,show_minimap=1,wrap_x=0,wrap_y=0}
 for line in tostring(txt or ''):gmatch('[^\r\n]+') do
  local k,v=line:match('^world_([%w_]+)=(.*)$')
  if k then meta[k]=tonumber(v) or v end
 end
 local L=V.parse(txt); if not tostring(txt or ''):find('%[section%]') then L.sections={W.section()} end; for k,v in pairs(meta) do L[k]=v end
 L.kind='world'
 return L
end
function W.text(L)
 local base=V.text(L)
 local fields={'name','start_node','player_x','player_y','grid','zoom','show_grid','show_minimap','wrap_x','wrap_y'}
 local header={'; WORLD MAP - editable TXT. Coordinates are in 16px tiles.'}
 for _,k in ipairs(fields) do if L[k]~=nil then header[#header+1]='world_'..k..'='..tostring(L[k]) end end
 return table.concat(header,'\n')..'\n'..base
end
function W.load(n)
 local p=path(n); local txt=''
 if love.filesystem.getInfo(p) then txt=love.filesystem.read(p) or '' end
 local L=W.parse(txt)
 if not txt:find('%[section%]') then L.sections={W.section()} end
 return L
end
function W.save(L,n)
 L.kind='world'; local d=dir(); pcall(love.filesystem.createDirectory,d)
 local source=love.filesystem.getSource and love.filesystem.getSource()
 local f=source and io.open(source..'/'..path(n),'w')
 if f then f:write(W.text(L)); f:close() else love.filesystem.write(path(n),W.text(L)) end
end
function W.exists(n) return love.filesystem.getInfo(path(n))~=nil end
function W.list()
 local out={}; local d=dir()
 if love.filesystem.getInfo(d) then for _,f in ipairs(love.filesystem.getDirectoryItems(d)) do local n=f:match('^(.+)%.txt$'); if n then out[#out+1]=n end end end
 table.sort(out); return out
end
function W.nodes(L)
 local out={}; for _,S in ipairs((L and L.sections) or {}) do for _,e in ipairs(S.ents or {}) do local d=R.npcs[e.id]; if d and d.world_node then out[#out+1]=e end end end; table.sort(out,function(a,b) return tostring(a.p and a.p.name or a.id)<tostring(b.p and b.p.name or b.id) end); return out
end
function W.findNode(L,name) for _,e in ipairs(W.nodes(L)) do if tostring(e.p and e.p.name or '')==tostring(name) then return e end end end
function W.isUnlocked(node,progress) local required=tostring(node and node.p and node.p.required or ''); if required=='' or required=='none' then return true end; return progress and progress[required]==true or false end
function W.delete(n)
 local p=path(n); local source=love.filesystem.getSource and love.filesystem.getSource()
 if source then os.remove(source..'/'..p) end
 love.filesystem.remove(p); return not W.exists(n)
end
return W
