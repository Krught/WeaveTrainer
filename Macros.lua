-- WeaveTrainer: WoW-style macros. One key press runs every line, like the
-- game: /cast (with ; alternatives and [mod] conditions), /startattack,
-- /stopattack, /stopmacro, #showtooltip. Only one spell on the global
-- cooldown goes off per press, because the engine's GCD stops the rest.

local ADDON, ns = ...

local M = {}
ns.Macros = M

local MAX_MACROS = 8
local MAX_CHARS = 255 -- same as the game
local sel = 1          -- the macro selected in the editor

-- Spells the trainer simulates, by lower-case name.
local SPELLS = {
	["raptor strike"] = "raptor",
	["auto shot"] = "autoshot",
	["attack"] = "attack",
	["strider kick"] = "kick",
	["mongoose bite"] = "mongoose",
	["wing clip"] = "wingclip",
	["immolation trap"] = "immolation",
	["serpent sting"] = "serpent",
	["arcane shot"] = "arcane",
	["multi-shot"] = "multi",
	["aimed shot"] = "aimed",
	["rapid fire"] = "rapidfire",
	["hunter's mark"] = "mark",
	-- items (for /use)
	["major mana potion"] = "manapot",
	["superior mana potion"] = "manapot",
	["demonic rune"] = "rune",
	["goblin sapper charge"] = "sapper",
	["dense dynamite"] = "dynamite",
	["thorium grenade"] = "grenade",
	["major frenzy potion"] = "frenzy",
	["ez-thro dynamite ii"] = "ezthro",
	["major healing potion"] = "healpot",
}

-- Commands that are fine in a real macro but have nothing to do here.
local NOOPS = {
	targetenemy = true, target = true, tar = true, assist = true, focus = true, cleartarget = true,
	petattack = true, petfollow = true, petpassive = true, petdefensive = true, petstay = true,
	stopcasting = true, cancelaura = true, script = true, run = true, say = true, s = true,
	equip = true, use = false, -- /use is handled like /cast
}

local DEFAULTS = {
	{ name = "Melee", keys = { "1" }, body = "#showtooltip\n/stopcasting\n/cast Raptor Strike\n/startattack\n/cast Mongoose Bite" },
	{ name = "Shoot", keys = { "2" }, body = "#showtooltip\n/cast !Auto Shot" },
}

------------------------------------------------------------------------
-- data

local function copyMacro(m)
	return { name = m.name, body = m.body, keys = { m.keys and m.keys[1], m.keys and m.keys[2] } }
end

-- Called once the saved variables are loaded.
function M.Init(db)
	if type(db.macros) ~= "table" then
		db.macros = {}
		for _, m in ipairs(DEFAULTS) do db.macros[#db.macros + 1] = copyMacro(m) end
		-- The default macros take 1 / 2 from the built-in actions.
		M.FreeKeys({ "1", "2" }, true)
	end
	for _, m in ipairs(db.macros) do
		m.name, m.body, m.keys = m.name or "", m.body or "", m.keys or {}
	end
end

-- Remove keys from the built-in actions (and, unless macrosToo is false, other macros).
function M.FreeKeys(keys, builtinOnly, except)
	local set = {}
	for _, k in pairs(keys) do set[k] = true end
	for _, a in ipairs(ns.Keybinds.AllActions()) do
		if (not builtinOnly or not a.macro) and a.macro ~= except then
			local ks = ns.Keybinds.Keys(a.id)
			for slot = 1, 2 do
				if ks[slot] and set[ks[slot]] then ks[slot] = nil end
			end
		end
	end
end

-- Keybind "Defaults" button: put the default macros back on their keys.
function M.BindDefaults()
	for _, d in ipairs(DEFAULTS) do
		for _, m in ipairs(ns.db.macros) do
			if m.name == d.name then m.keys = { d.keys[1] } end
		end
	end
end

function M.Import(name, body, keys)
	local target
	for _, m in ipairs(ns.db.macros) do
		if m.name == name then target = m end
	end
	if not target then
		if #ns.db.macros >= MAX_MACROS then
			ns.msg("no room for macro '" .. name .. "' (max " .. MAX_MACROS .. ").")
			return
		end
		target = { name = name, body = "", keys = {} }
		ns.db.macros[#ns.db.macros + 1] = target
	end
	target.body = body:sub(1, MAX_CHARS)
	local idx
	for i, m in ipairs(ns.db.macros) do if m == target then idx = i end end
	M.FreeKeys(keys, false, idx)
	target.keys = { keys[1], keys[2] }
	M.Refresh()
end

------------------------------------------------------------------------
-- copying to and from the game's own macros (out of combat)

local QUESTION_ICON = 134400 -- INV_Misc_QuestionMark

-- Your game macros: { index, name, icon, body, char = true for character macros }.
function M.GameMacros()
	local list = {}
	if not GetNumMacros or not GetMacroInfo then return list end
	local numAccount, numChar = GetNumMacros()
	local maxAccount = MAX_ACCOUNT_MACROS or 120
	local function add(index, char)
		local name, icon, body = GetMacroInfo(index)
		if name then list[#list + 1] = { index = index, name = name, icon = icon, body = body or "", char = char } end
	end
	for i = 1, numAccount or 0 do add(i, false) end
	for i = maxAccount + 1, maxAccount + (numChar or 0) do add(i, true) end
	return list
end

-- The keys your game binds to the action-bar button holding game macro `index`.
local function gameKeysFor(index)
	if not GetActionInfo or not GetBindingKey then return {} end
	for slot = 1, 72 do
		local kind, id = GetActionInfo(slot)
		local cmd = kind == "macro" and id == index and ns.Keybinds.ActionSlotBinding(slot)
		if cmd then
			local k1, k2 = GetBindingKey(cmd)
			if k1 then return { k1, k2 } end
		end
	end
	return {}
end

-- Copy game macro `gm` into the trainer: over the one with the same name, else a
-- new slot, else over the selected one. Its key comes too if it's on a bar.
function M.CopyFromGame(gm)
	local macros = ns.db.macros
	local target, idx
	for i, m in ipairs(macros) do if m.name == gm.name then target, idx = m, i end end
	local how = "updated"
	if not target then
		if #macros < MAX_MACROS then
			target = { name = gm.name, body = "", keys = {} }
			macros[#macros + 1] = target
			idx, how = #macros, "copied"
		elseif macros[sel] then
			target, idx, how = macros[sel], sel, "replaced " .. (macros[sel].name ~= "" and macros[sel].name or "the selected macro") .. " with"
			target.name = gm.name
		else
			return
		end
	end
	target.body = gm.body:sub(1, MAX_CHARS)
	local keys = gameKeysFor(gm.index)
	if keys[1] then
		M.FreeKeys(keys, false, idx)
		target.keys = { keys[1], keys[2] }
	end
	sel = idx
	ns.UI:BuildKeymap()
	M.Refresh(("|cff40ff40%s '%s'|r%s"):format(how:gsub("^%l", string.upper), gm.name,
		keys[1] and (" on " .. ns.Keybinds.Pretty(keys[1])) or ""))
end

-- Save trainer macro `m` as a game macro (same name: updated; else a new
-- account macro, or a character macro if the account ones are full) and open
-- the game's macro window on it.
function M.ExportToGame(m, perChar)
	if not m then return end
	if InCombatLockdown and InCombatLockdown() then
		M.Refresh("|cffff6040Can't change game macros in combat.|r"); return
	end
	if not CreateMacro or not GetMacroIndexByName then
		M.Refresh("|cffff6040This client can't create macros from an addon.|r"); return
	end
	local name = (m.name ~= "" and m.name or "WeaveMacro"):sub(1, 16)
	local index = GetMacroIndexByName(name)
	local ok, err
	if index and index > 0 then
		local _, icon = GetMacroInfo(index)
		ok, err = pcall(EditMacro, index, name, icon or QUESTION_ICON, m.body)
	else
		local numAccount, numChar = GetNumMacros()
		local maxAccount, maxChar = MAX_ACCOUNT_MACROS or 120, MAX_CHARACTER_MACROS or 18
		if perChar == nil then perChar = numAccount >= maxAccount end
		if (perChar and numChar >= maxChar) or (not perChar and numAccount >= maxAccount) then
			M.Refresh("|cffff6040Your game macros are full.|r"); return
		end
		ok, err = pcall(CreateMacro, name, QUESTION_ICON, m.body, perChar)
		if ok then index = err end
	end
	if not ok then M.Refresh("|cffff6040Couldn't save it: " .. tostring(err) .. "|r"); return end
	M.Refresh(("|cff40ff40Saved '%s' to your game macros|r (/macro). Drag it to a bar to use it."):format(name))
	-- Open the game's macro window on it.
	if not (MacroFrame and MacroFrame:IsShown()) then
		if ShowMacroFrame then pcall(ShowMacroFrame)
		elseif MacroFrame_LoadUI then pcall(MacroFrame_LoadUI); if MacroFrame then ShowUIPanel(MacroFrame) end end
	end
	if index and MacroFrame_SelectMacro then
		local maxAccount = MAX_ACCOUNT_MACROS or 120
		if index > maxAccount and MacroFrameTab2 then pcall(MacroFrameTab2.Click, MacroFrameTab2)
		elseif MacroFrameTab1 then pcall(MacroFrameTab1.Click, MacroFrameTab1) end
		pcall(MacroFrame_SelectMacro, index > maxAccount and (index - maxAccount) or index)
		if MacroFrame_Update then pcall(MacroFrame_Update) end
	end
end

-- The list of your game macros to copy from.
local PICK_ROWS = 8
local pickPage = 1
function M.OpenPicker()
	local p = M.picker
	if not p then
		local UI = ns.UI
		p = CreateFrame("Frame", nil, M.panel)
		M.picker = p
		p:SetAllPoints()
		p:SetFrameLevel(M.panel:GetFrameLevel() + 10)
		p:EnableMouse(true)
		local bg = p:CreateTexture(nil, "BACKGROUND")
		bg:SetColorTexture(0, 0, 0, 0.97)
		bg:SetAllPoints()
		local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		t:SetPoint("TOPLEFT", 16, -10)
		t:SetText("Copy a game macro")
		p.note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		p.note:SetPoint("LEFT", t, "RIGHT", 10, 0)
		local cancel = UI.button(p, "Cancel", 64, function() p:Hide() end)
		cancel:SetPoint("TOPRIGHT", -10, -8)
		p.rows = {}
		for i = 1, PICK_ROWS do
			local b = UI.button(p, "", 540, nil)
			b:SetSize(540, 20)
			b:SetPoint("TOPLEFT", 16, -36 - (i - 1) * 22)
			local fs = b:GetFontString()
			if fs then fs:SetJustifyH("LEFT") end
			b:SetScript("OnEnter", function(self)
				if not self.gm then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(self.gm.name)
				GameTooltip:AddLine(self.gm.body, 1, 1, 1, true)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			b:SetScript("OnClick", function(self)
				if self.gm then p:Hide(); M.CopyFromGame(self.gm) end
			end)
			p.rows[i] = b
		end
		p.prev = UI.button(p, "<", 30, function() pickPage = pickPage - 1; M.OpenPicker() end)
		p.prev:SetPoint("BOTTOMLEFT", 16, 8)
		p.next = UI.button(p, ">", 30, function() pickPage = pickPage + 1; M.OpenPicker() end)
		p.next:SetPoint("LEFT", p.prev, "RIGHT", 4, 0)
		p.pageText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		p.pageText:SetPoint("LEFT", p.next, "RIGHT", 8, 0)
	end
	local list = M.GameMacros()
	local pages = math.max(1, math.ceil(#list / PICK_ROWS))
	pickPage = math.min(math.max(pickPage, 1), pages)
	for i, b in ipairs(p.rows) do
		local gm = list[(pickPage - 1) * PICK_ROWS + i]
		b.gm = gm
		if gm then
			local first = gm.body:sub(1, 60):gsub("|", "||"):gsub("\n", "  |cff777777/|r  ")
			b:SetText(("%s|cffffd100%s|r  |cff999999%s|r"):format(gm.char and "|cff80c0ff[char]|r " or "", gm.name, first))
			b:Show()
		else
			b:Hide()
		end
	end
	p.note:SetText(#list == 0 and "You have no game macros." or "Click one to copy it (hover to see it all).")
	if pickPage > 1 then p.prev:Enable() else p.prev:Disable() end
	if pickPage < pages then p.next:Enable() else p.next:Disable() end
	p.pageText:SetText(("page %d / %d"):format(pickPage, pages))
	p:Show()
end

------------------------------------------------------------------------
-- parsing

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- "[mod:shift,nocombat][mod:ctrl] Strider Kick" -> conds, rest
local function splitConds(str)
	local conds = {}
	str = trim(str)
	while str:sub(1, 1) == "[" do
		local group = str:match("^(%b[])")
		if not group then break end
		conds[#conds + 1] = group:sub(2, -2)
		str = trim(str:sub(#group + 1))
	end
	return conds, str
end

-- [@player] / [target=player] = at your feet, [@cursor] = where the mouse points.
local function targetOf(conds)
	for _, g in ipairs(conds) do
		local l = g:lower()
		if l:find("@player") or l:find("target=player") then return "player" end
		if l:find("@cursor") or l:find("target=cursor") then return "cursor" end
	end
end

local function spellAction(name)
	name = trim((name or ""):gsub("%(%s*[Rr]ank%s*%d+%s*%)", ""))
	return SPELLS[name:lower()], name
end

local function parseClauses(rest)
	local clauses = {}
	for part in (rest .. ";"):gmatch("([^;]*);") do
		local conds, spell = splitConds(part)
		local bang = false
		if spell:sub(1, 1) == "!" then bang, spell = true, trim(spell:sub(2)) end
		spell = trim(spell:gsub("%(%s*[Rr]ank%s*%d+%s*%)", ""))
		if spell ~= "" or #conds > 0 then
			clauses[#clauses + 1] = { conds = conds, name = spell, action = SPELLS[spell:lower()], bang = bang, target = targetOf(conds) }
		end
	end
	return clauses
end

local cache = {}
function M.Parse(body)
	if cache[body] then return cache[body] end
	local lines = {}
	for raw in (body .. "\n"):gmatch("([^\n]*)\n") do
		local line = trim(raw)
		if line ~= "" then
			local item = { text = line }
			if line:sub(1, 1) == "#" then
				item.kind = "meta"
			else
				local cmd, rest = line:match("^/(%S+)%s*(.*)$")
				cmd = cmd and cmd:lower()
				if not cmd then
					item.kind = "bad"
				elseif cmd == "cast" or cmd == "use" then
					item.kind, item.clauses = "cast", parseClauses(rest)
				elseif cmd == "castsequence" then
					-- /castsequence [conds] reset=5/target/combat Spell A, Spell B
					local conds, r = splitConds(rest)
					local reset = r:match("^reset=(%S+)%s*")
					if reset then r = trim(r:gsub("^reset=%S+%s*", "")) end
					item.kind, item.conds, item.target = "castsequence", conds, targetOf(conds)
					item.reset = reset and tonumber(reset:match("(%d+%.?%d*)"))
					item.steps = {}
					for name in (r .. ","):gmatch("([^,]*),") do
						if trim(name) ~= "" then
							local action, clean = spellAction(name)
							item.steps[#item.steps + 1] = { action = action, name = clean }
						end
					end
				elseif cmd == "startattack" or cmd == "stopattack" or cmd == "stopmacro" then
					item.kind = cmd
					item.conds = splitConds(rest)
				elseif NOOPS[cmd] then
					item.kind = "noop"
				else
					item.kind = "unknown"
				end
			end
			lines[#lines + 1] = item
		end
	end
	cache[body] = lines
	return lines
end

------------------------------------------------------------------------
-- conditions

local MOD_CHECK = {
	shift = function() return IsShiftKeyDown() end,
	ctrl = function() return IsControlKeyDown() end,
	alt = function() return IsAltKeyDown() end,
}

local function modDown(which)
	if not which then return IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown() end
	for w in which:gmatch("[^/]+") do
		local f = MOD_CHECK[w:lower()]
		if f and f() then return true end
	end
	return false
end

-- Things that are always true / false against a training dummy.
local ALWAYS = { combat = true, harm = true, exists = true, nodead = true, nohelp = true, noflying = true }
local NEVER = { nocombat = true, help = true, dead = true, noexists = true, noharm = true, flying = true, mounted = true }

local function atomTrue(atom)
	atom = trim(atom):lower()
	if atom == "" or atom:sub(1, 1) == "@" or atom:match("^target=") then return true end
	local name, arg = atom:match("^([%a]+):?(.*)$")
	if not name then return true end
	if arg == "" then arg = nil end
	if name == "mod" or name == "modifier" then return modDown(arg) end
	if name == "nomod" or name == "nomodifier" then return not modDown(arg) end
	if ALWAYS[name] then return true end
	if NEVER[name] then return false end
	return true
end

local function condsTrue(conds)
	if #conds == 0 then return true end
	for _, group in ipairs(conds) do
		local ok = true
		for atom in (group .. ","):gmatch("([^,]*),") do
			if not atomTrue(atom) then ok = false; break end
		end
		if ok then return true end
	end
	return false
end

------------------------------------------------------------------------
-- running

M.seq = {} -- /castsequence positions: ["<macro>:<line>"] = { step, lastTime }

-- Press `action` with the macro's target; ground throws without a target
-- open the targeting circle, like clicking the spell does in the game.
local function cast(eng, action, bang, target)
	local what = (action == "autoshot" and bang) and "autoshot!" or action
	local tgt
	if target == "player" then
		tgt = { kind = "player" }
	elseif target == "cursor" then
		local point = ns.UI:CursorPoint()
		if not point then return eng:Error("Invalid target") end
		tgt = { kind = "ground", dist = point }
	end
	local r = eng:Press(what, tgt)
	if r == "needtarget" then
		ns.UI:BeginTargeting(action)
		return true
	end
	return r
end

function M.Run(index)
	local m = ns.db.macros[index]
	local eng = ns.UI.eng
	if not m or not eng.running or eng.paused then return end
	eng.quiet, eng.lastError = true, nil
	local did = false
	for lineNo, item in ipairs(M.Parse(m.body)) do
		if item.kind == "cast" then
			-- Like the game: the first clause whose conditions hold is the one cast.
			for _, c in ipairs(item.clauses) do
				if condsTrue(c.conds) then
					if c.action and cast(eng, c.action, c.bang, c.target) then did = true end
					break
				end
			end
		elseif item.kind == "castsequence" then
			if condsTrue(item.conds) and #item.steps > 0 then
				local key = index .. ":" .. lineNo
				local st = M.seq[key] or { step = 1, last = 0 }
				M.seq[key] = st
				local now = eng.t
				if item.reset and now - st.last > item.reset then st.step = 1 end
				local step = item.steps[st.step]
				if step and step.action and cast(eng, step.action, false, item.target) then
					did = true
					st.step = st.step % #item.steps + 1
					st.last = now
				end
			end
		elseif item.kind == "startattack" or item.kind == "stopattack" then
			if condsTrue(item.conds) then
				eng:Press(item.kind)
				did = true
			end
		elseif item.kind == "stopmacro" then
			if condsTrue(item.conds) then break end
		end
	end
	eng.quiet = false
	if not did and eng.lastError then eng:Error(eng.lastError) end
end

-- The key to show for something the coach asks for: a macro that does it
-- if there is one with a key, else the built-in action.
function M.KeyFor(action)
	local KB = ns.Keybinds
	for i, m in ipairs(ns.db.macros or {}) do
		local k = m.keys[1] or m.keys[2]
		if k then
			for _, item in ipairs(M.Parse(m.body)) do
				if item.kind == action then return KB.Pretty(k) end
				if item.kind == "cast" then
					for _, c in ipairs(item.clauses) do
						if c.action == action then return KB.Pretty(k) end
					end
				elseif item.kind == "castsequence" then
					for _, st in ipairs(item.steps) do
						if st.action == action then return KB.Pretty(k) end
					end
				end
			end
		end
	end
	return KB.Pretty(KB.First(action))
end

-- The first trainer action a macro casts (for its icon), like #showtooltip.
function M.FirstAction(index)
	local m = ns.db.macros and ns.db.macros[index]
	if not m then return nil end
	for _, item in ipairs(M.Parse(m.body)) do
		if item.kind == "cast" then
			for _, c in ipairs(item.clauses) do if c.action then return c.action end end
		elseif item.kind == "castsequence" then
			for _, st in ipairs(item.steps) do if st.action then return st.action end end
		elseif item.kind == "startattack" then
			return "attack"
		end
	end
end

-- One line per macro line: what the trainer does with it.
function M.Explain(body)
	local out = {}
	for _, item in ipairs(M.Parse(body)) do
		local t
		if item.kind == "meta" then t = "|cff777777" .. item.text .. "  (ignored)|r"
		elseif item.kind == "cast" then
			local names = {}
			for _, c in ipairs(item.clauses) do
				local cond = #c.conds > 0 and ("[" .. table.concat(c.conds, "][") .. "] ") or ""
				local where = (c.target == "player" and " at your feet") or (c.target == "cursor" and " at the cursor") or ""
				if c.action then names[#names + 1] = "|cff40ff40" .. cond .. (c.bang and "!" or "") .. c.name .. where .. "|r"
				else names[#names + 1] = "|cffff8040" .. cond .. (c.name ~= "" and c.name or "?") .. " (not simulated)|r" end
			end
			t = "cast " .. table.concat(names, "  or  ")
		elseif item.kind == "castsequence" then
			local names = {}
			for _, st in ipairs(item.steps) do
				names[#names + 1] = (st.action and "|cff40ff40" or "|cffff8040") .. st.name .. "|r"
			end
			t = "sequence " .. table.concat(names, " > ") .. (item.reset and (" (reset after %gs)"):format(item.reset) or "")
		elseif item.kind == "startattack" then t = "|cff40ff40start melee attack|r (stops Auto Shot)"
		elseif item.kind == "stopattack" then t = "|cff40ff40stop melee attack|r"
		elseif item.kind == "stopmacro" then t = "|cff40ff40stop here|r if the conditions hold"
		elseif item.kind == "noop" then t = "|cff777777" .. item.text .. "  (no effect here)|r"
		elseif item.kind == "bad" then t = "|cffff4040" .. item.text .. "  (not a /command)|r"
		else t = "|cffff8040" .. item.text .. "  (not simulated)|r" end
		out[#out + 1] = t
	end
	if #out == 0 then return "|cff777777empty macro|r" end
	return table.concat(out, "\n")
end

------------------------------------------------------------------------
-- editor panel


function M.Open()
	local UI = ns.UI
	if not M.panel then M.Create(UI) end
	if UI.results then UI.results:Hide() end
	if ns.Keybinds.panel then ns.Keybinds.panel:Hide() end
	ns.Overlay.HideAll(M)
	if UI.eng.running then UI.eng:SetPaused(true) end
	sel = math.min(math.max(sel, 1), math.max(1, #ns.db.macros))
	M.panel:Show()
	M.Refresh()
	UI:RefreshButtons()
end

function M.Close()
	if not M.panel then return end
	if M.picker then M.picker:Hide() end
	M.name:ClearFocus(); M.body:ClearFocus()
	ns.Keybinds.capturing = nil
	M.panel:Hide()
	ns.UI:BuildKeymap()
end

local function editBox(parent, multi, w, h)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(w, h)
	e:SetAutoFocus(false)
	e:SetFontObject(ChatFontNormal or GameFontHighlight)
	if multi then e:SetMultiLine(true) end
	e:SetTextInsets(6, 6, 4, 4)
	local bg = e:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0.12, 0.12, 0.14, 1)
	bg:SetAllPoints()
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	if not multi then e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end) end
	return e
end

function M.Create(UI)
	local p = CreateFrame("Frame", nil, UI.view)
	M.panel = p
	p:SetAllPoints()
	p:SetFrameLevel(UI.view:GetFrameLevel() + 20)
	p:EnableMouse(true)
	p:EnableMouseWheel(true)
	local bg = p:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.94)
	bg:SetAllPoints()

	local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -10)
	title:SetText("Macros")
	local note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	note:SetPoint("LEFT", title, "RIGHT", 10, 0)
	note:SetText("/cast /use /castsequence /startattack /stopattack /stopmacro [mod] [@player] [@cursor]")
	local done = UI.button(p, "Done", 60, M.Close)
	done:SetPoint("TOPRIGHT", -10, -8)

	-- Macro list
	M.list = {}
	for i = 1, MAX_MACROS do
		local b = UI.button(p, "", 128, function()
			sel = i
			M.name:ClearFocus(); M.body:ClearFocus()
			M.Refresh()
		end)
		b:SetSize(128, 20)
		b:SetPoint("TOPLEFT", 14, -36 - (i - 1) * 22)
		M.list[i] = b
	end
	local new = UI.button(p, "New", 62, function()
		if #ns.db.macros >= MAX_MACROS then return end
		ns.db.macros[#ns.db.macros + 1] = { name = "Macro " .. (#ns.db.macros + 1), body = "/cast Raptor Strike\n/startattack", keys = {} }
		sel = #ns.db.macros
		M.Refresh()
		ns.UI:BuildKeymap()
	end)
	new:SetSize(62, 20)
	new:SetPoint("TOPLEFT", 14, -36 - MAX_MACROS * 22)
	local del = UI.button(p, "Delete", 62, function()
		if not ns.db.macros[sel] then return end
		table.remove(ns.db.macros, sel)
		sel = math.max(1, sel - 1)
		ns.Keybinds.capturing = nil
		M.Refresh()
		ns.UI:BuildKeymap()
	end)
	del:SetSize(62, 20)
	del:SetPoint("LEFT", new, "RIGHT", 4, 0)

	-- Editor
	local x = 156
	local nameLabel = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	nameLabel:SetPoint("TOPLEFT", x, -40)
	nameLabel:SetText("Name")
	M.name = editBox(p, false, 150, 20)
	M.name:SetPoint("TOPLEFT", x + 34, -36)
	M.name:SetMaxLetters(16)
	M.name:SetScript("OnTextChanged", function(self, user)
		local m = ns.db.macros[sel]
		if user and m then
			-- Bars store macros by name: follow the rename.
			local old, new = m.name, self:GetText()
			for _, bar in ipairs(ns.db.bars or {}) do
				for k = 1, 6 do
					if bar.slots[k] == "macro:" .. old then bar.slots[k] = "macro:" .. new end
				end
			end
			m.name = new
			M.RefreshList()
			if ns.Bars.extra[1] then ns.Bars.Refresh() end
		end
	end)

	local keyLabel = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	keyLabel:SetPoint("LEFT", M.name, "RIGHT", 12, 0)
	keyLabel:SetText("Keys")
	M.slots = {}
	for slot = 1, 2 do
		local b = UI.button(p, "", 92, nil)
		b:SetSize(92, 20)
		b:SetPoint("LEFT", keyLabel, "RIGHT", 6 + (slot - 1) * 96, 0)
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		b:SetScript("OnClick", function(_, button)
			local m = ns.db.macros[sel]
			if not m then return end
			M.name:ClearFocus(); M.body:ClearFocus()
			if button == "RightButton" then
				m.keys[slot] = nil
				ns.Keybinds.capturing = nil
				ns.UI:BuildKeymap()
			else
				ns.Keybinds.capturing = { action = "m" .. sel, slot = slot }
			end
			M.Refresh()
		end)
		M.slots[slot] = b
	end

	M.body = editBox(p, true, 404, 104)
	M.body:SetPoint("TOPLEFT", x, -62)
	M.body:SetMaxLetters(MAX_CHARS)
	M.body:SetScript("OnTextChanged", function(self, user)
		local m = ns.db.macros[sel]
		if user and m then
			m.body = self:GetText()
			M.RefreshExplain()
		end
	end)
	-- Clicking anywhere in the box focuses it.
	local hit = CreateFrame("Button", nil, p)
	hit:SetAllPoints(M.body)
	hit:SetFrameLevel(M.body:GetFrameLevel() - 1)
	hit:SetScript("OnClick", function() M.body:SetFocus() end)

	M.count = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	M.count:SetPoint("TOPRIGHT", M.body, "BOTTOMRIGHT", 0, -2)

	M.explain = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	M.explain:SetPoint("TOPLEFT", M.body, "BOTTOMLEFT", 2, -4)
	M.explain:SetWidth(300)
	M.explain:SetJustifyH("LEFT")
	M.explain:SetJustifyV("TOP")
	M.explain:SetMaxLines(6)

	-- Copy from / save to the game's own macros.
	local fromGame = UI.button(p, "From game", 96, function()
		M.name:ClearFocus(); M.body:ClearFocus(); M.OpenPicker()
	end)
	fromGame:SetPoint("TOPRIGHT", M.body, "BOTTOMRIGHT", 0, -16)
	fromGame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Copy one of your game macros")
		GameTooltip:AddLine("Pick from your /macro list. Its key comes too if it's on an action bar.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	fromGame:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local toGame = UI.button(p, "To game", 96, function()
		M.name:ClearFocus(); M.body:ClearFocus()
		M.ExportToGame(ns.db.macros[sel], IsShiftKeyDown and IsShiftKeyDown() or nil)
	end)
	toGame:SetPoint("TOP", fromGame, "BOTTOM", 0, -4)
	toGame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Save this macro to your game macros")
		GameTooltip:AddLine("Same name: it's updated. Otherwise a new account macro (Shift-click: character macro). Opens /macro on it.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	toGame:SetScript("OnLeave", function() GameTooltip:Hide() end)
	M.toGame = toGame

	M.status = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	M.status:SetPoint("BOTTOMRIGHT", -12, 8)

	p:SetScript("OnMouseWheel", function(_, delta)
		if ns.Keybinds.capturing then ns.Keybinds.Capture(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end
	end)
	p:Hide()
end

function M.RefreshList()
	if not M.panel then return end
	for i, b in ipairs(M.list) do
		local m = ns.db.macros[i]
		if m then
			local k = m.keys[1] or m.keys[2]
			local label = (m.name ~= "" and m.name or ("Macro " .. i)) .. (k and ("  |cff999999" .. ns.Keybinds.Pretty(k) .. "|r") or "")
			b:SetText(i == sel and ("|cffffd100> " .. label .. "|r") or label)
			b:Show()
		else
			b:Hide()
		end
	end
end

function M.RefreshExplain()
	local m = ns.db.macros[sel]
	if not m then
		M.explain:SetText("|cff777777No macros. Click New.|r")
		M.count:SetText("")
		return
	end
	M.explain:SetText(M.Explain(m.body))
	M.count:SetText(#m.body .. " / " .. MAX_CHARS)
end

-- Refresh everything (also called after a key is captured, with a status note).
function M.Refresh(note)
	if not M.panel or not M.panel:IsShown() then return end
	local m = ns.db.macros[sel]
	M.RefreshList()
	if m then
		if not M.name:HasFocus() then M.name:SetText(m.name) end
		if not M.body:HasFocus() then M.body:SetText(m.body) end
		M.name:Show(); M.body:Show()
	else
		M.name:SetText(""); M.body:SetText("")
	end
	local c = ns.Keybinds.capturing
	for slot = 1, 2 do
		if c and c.action == "m" .. sel and c.slot == slot then
			M.slots[slot]:SetText("|cffffd100press a key...|r")
		else
			M.slots[slot]:SetText(m and ns.Keybinds.SlotText("m" .. sel, slot) or "")
		end
	end
	M.RefreshExplain()
	if note then M.status:SetText(note) end
end
