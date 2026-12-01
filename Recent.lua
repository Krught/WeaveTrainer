-- WeaveTrainer: the buttons you pressed last, as a fading row of icons in the
-- view (above the debuffs on the target). The newest is on the left; older ones
-- slide right and fade out. Walking in or out shows once per walk, not once per
-- step. Fed from the live drill and from replays (UI:OnEngineEvent), and timed on
-- the drill's clock, so it pauses, plays at the replay's speed and clears when the
-- time jumps back (seek, loop, new drill).

local ADDON, ns = ...
local Recent = {}
ns.Recent = Recent

local SIZE, GAP, MAX = 28, 3, 7
local SHOW, FADE = 5, 1.5          -- seconds fully shown, then seconds to fade out
local MERGE = 0.5                  -- a stop shorter than this keeps it the same walk
local MOVE_ICON = "Interface\\Icons\\Ability_Rogue_Sprint"

local list = {}      -- shown icons, newest first: { t, frame, x }
local pool = {}
local lastT          -- the drill clock last frame
local walk           -- { dir, lastT, item } the walk in progress

local function getFrame()
	local f = table.remove(pool)
	if f then return f end
	local UI = ns.UI
	f = CreateFrame("Frame", nil, Recent.row)
	f:SetSize(SIZE, SIZE)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints()
	f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	f.edge = {}
	for j, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
		{ "TOPLEFT", "BOTTOMLEFT", "w" }, { "TOPRIGHT", "BOTTOMRIGHT", "w" } }) do
		local l = f:CreateTexture(nil, "OVERLAY")
		l:SetPoint(e[1]); l:SetPoint(e[2])
		if e[3] == "h" then l:SetHeight(1) else l:SetWidth(1) end
		f.edge[j] = l
	end
	f.label = UI.text(f, "GameFontHighlightSmall", 10, "OUTLINE")
	f.label:SetPoint("BOTTOM", 0, 1)
	f.key = UI.text(f, "GameFontHighlightSmall", 9, "OUTLINE")
	f.key:SetPoint("TOPRIGHT", -1, -1)
	f.cross = UI.text(f, "GameFontNormalLarge", 22, "OUTLINE")
	f.cross:SetPoint("CENTER")
	f.cross:SetText("X")
	f.cross:SetTextColor(1, 0.15, 0.15)
	return f
end

local function setEdge(f, r, g, b)
	for _, l in ipairs(f.edge) do l:SetColorTexture(r, g, b, 0.9) end
end

local function release(item)
	item.frame:Hide()
	pool[#pool + 1] = item.frame
	if walk and walk.item == item then walk = nil end
end

function Recent.Clear()
	for _, item in ipairs(list) do release(item) end
	list = {}
	walk = nil
end

local function push(t, icon, label, key, r, g, b)
	if not Recent.row or ns.db.recentShow == false then return end
	local f = getFrame()
	f.icon:SetTexture(icon)
	f.icon:SetDesaturated(false)
	f.label:SetText(label or "")
	f.label:SetTextColor(r or 1, g or 1, b or 1)
	f.key:SetText(key or "")
	f.cross:Hide()
	setEdge(f, r or 0, g or 0, b or 0)
	f:SetAlpha(0)
	f:Show()
	local item = { t = t, frame = f, x = -SIZE * 0.6 }
	table.insert(list, 1, item)
	while #list > MAX do release(table.remove(list)) end
	return item
end

-- A press: an ability, Raptor Strike queued, a cast starting.
function Recent.Press(id, t)
	local UI = ns.UI
	local key = UI.KeyLabel(id)
	local item = push(t, UI.ActionIcon(id), nil, key ~= "" and key or nil)
	if item then item.id = id end
end

-- The cast was interrupted: cross out its icon.
function Recent.Interrupted(id)
	for _, item in ipairs(list) do
		if item.id == id then
			item.frame.cross:Show()
			item.frame.icon:SetDesaturated(true)
			return
		end
	end
end

-- Walking: one icon per walk in or out, kept fresh while the walk goes on.
local function watchWalk(eng, t)
	local dir = eng.dir or 0
	if dir ~= 0 then
		if walk and walk.dir == dir and t - walk.lastT <= MERGE and walk.item then
			walk.lastT = t
			walk.item.t = t -- don't fade while still walking
			return
		end
		local item = dir < 0 and push(t, MOVE_ICON, "IN", nil, 0.3, 1, 0.3)
			or push(t, MOVE_ICON, "OUT", nil, 0.35, 0.65, 1)
		walk = item and { dir = dir, lastT = t, item = item } or nil
	end
end

function Recent.Update(eng, dt)
	if not Recent.row then return end
	local show = ns.db.recentShow ~= false and eng and (eng.running or eng.finished)
	Recent.row:SetShown(show and true or false)
	if not show then
		if #list > 0 then Recent.Clear() end
		lastT = nil
		return
	end
	local t = eng.t or 0
	if lastT and t < lastT - 0.05 then Recent.Clear() end -- went back: seek, loop or a new drill
	lastT = t
	if eng.running and not eng.paused then watchWalk(eng, t) end
	local step = math.min(1, (dt or 0) * 14)
	for i = #list, 1, -1 do
		local item = list[i]
		local age = t - item.t
		if age > SHOW + FADE then
			release(table.remove(list, i))
		else
			local target = (i - 1) * (SIZE + GAP)
			item.x = item.x + (target - item.x) * step
			local f = item.frame
			f:ClearAllPoints()
			f:SetPoint("BOTTOMLEFT", Recent.row, "BOTTOMLEFT", item.x, 0)
			local a = age > SHOW and (1 - (age - SHOW) / FADE) or 1
			local enter = math.min(1, (item.x + SIZE * 0.6) / (SIZE * 0.6))
			f:SetAlpha(math.max(0, math.min(a, enter)) * (i == 1 and 1 or 0.85))
		end
	end
end

function Recent.Create(UI, anchorFrame)
	if Recent.row then return end
	local row = CreateFrame("Frame", nil, anchorFrame)
	Recent.row = row
	row:SetSize(MAX * (SIZE + GAP), SIZE)
	return row
end

Recent.HEIGHT = SIZE
