-- Geometry helpers for custom floor, roof and vertical-wall collision lines.
-- Kept pure so line behavior can be tested independently of the LÖVE renderer.
local C={}
local abs,min,max=math.abs,math.min,math.max

function C.isVertical(line)
 return abs((line.x2 or 0)-(line.x1 or 0))<=0.001
end

function C.allows(line,face)
 local mode=tostring(line.collision or "auto"):lower()
 local vertical=C.isVertical(line)
 if mode=="auto" then
  if vertical then return face=="wall" end
  return face=="floor"
 end
 if mode=="all" then return true end
 if mode=="both" then return face=="floor" or face=="roof" end
 return mode==face
end

-- Returns the exact Y coordinate of a non-vertical segment at x, or nil
-- when x lies outside its finite extent.
function C.yAt(line,x)
 local dx=(line.x2 or 0)-(line.x1 or 0)
 if abs(dx)<=0.001 then return nil end
 local lo,hi=min(line.x1,line.x2),max(line.x1,line.x2)
 if x<lo-0.001 or x>hi+0.001 then return nil end
 local u=(x-line.x1)/dx
 return line.y1+(line.y2-line.y1)*u
end

-- Return horizontal contact samples that include both character edges and any
-- segment endpoints inside the character span. This prevents short segments
-- or narrow overlaps from being missed by center-only collision sampling.
function C.overlapSamples(line,left,right,center)
 local xs={left,right,center or (left+right)/2}
 for _,x in ipairs({line.x1,line.x2}) do
  if x and x>left+0.001 and x<right-0.001 then xs[#xs+1]=x end
 end
 return xs
end

-- Resolves a character crossing a vertical segment while moving horizontally.
-- oldTop/newTop/height sample the character at the exact horizontal crossing
-- time, avoiding false positives when it is jumping past only part of a wall.
-- Returns the corrected X position, or nil when there is no collision.
function C.verticalWall(line,oldX,newX,width,velocity,oldTop,newTop,height)
 if abs(velocity or 0)<=0.0001 or not C.allows(line,"wall") or not C.isVertical(line) then return nil end
 local dy=(line.y2 or 0)-(line.y1 or 0)
 if abs(dy)<=0.001 then return nil end
 local x=((line.x1 or 0)+(line.x2 or 0))/2
 local ymin,ymax=min(line.y1,line.y2),max(line.y1,line.y2)
 local t
 if velocity>0 and oldX+width<=x+0.01 and newX+width>=x-0.01 then
  t=(x-(oldX+width))/((newX+width)-(oldX+width))
 elseif velocity<0 and oldX>=x-0.01 and newX<=x+0.01 then
  t=(oldX-x)/(oldX-newX)
 else return nil end
 t=max(0,min(1,t or 0))
 local top=(oldTop or 0)+((newTop or oldTop or 0)-(oldTop or 0))*t
 local bottom=top+(height or 0)
 if bottom<=ymin or top>=ymax then return nil end
 if velocity>0 then return x-width end
 return x
end

-- Detects an upward crossing of a roof line at one or more sampled head Xs.
-- Returns the collision Y and X sample. The highest crossed point (largest Y
-- in screen coordinates) is selected so a wide sprite cannot penetrate it.
function C.roofCross(line,samples,oldTop,newTop)
 if not C.allows(line,"roof") or C.isVertical(line) then return nil end
 local bestY,bestX
 local xs={}
 for _,x in ipairs(samples) do xs[#xs+1]=x end
 if #samples>=2 then
  local left,right=min(samples[1],samples[#samples]),max(samples[1],samples[#samples])
  for _,x in ipairs({line.x1,line.x2}) do
   if x and x>left+0.001 and x<right-0.001 then xs[#xs+1]=x end
  end
 end
 for _,x in ipairs(xs) do
  local y=C.yAt(line,x)
  if y and oldTop>=y-0.01 and newTop<=y+0.01 and (not bestY or y>bestY) then
   bestY,bestX=y,x
  end
 end
 return bestY,bestX
end

return C
