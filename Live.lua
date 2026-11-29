-- WeaveTrainer: live mode. Grades your weaving in real fights from the
-- combat log: your Auto Shots and melee swings. Each weave's waste is the
-- time from the shot to your swing beyond the ideal walk-in time, plus how
-- late the next Auto Shot came after the swing restarted the bow.

local ADDON, ns = ...

local Live = {}
ns.Live = Live

local AUTO_SHOT = 75
local TOLERANCE = 0.1 -- latency / log jitter we don't count as waste

local fight

local function newFight()
	return {
		start = GetTime(), weaves = 0, clean = 0, waste = 0, wasteIn = 0, wasteShot = 0,
		shots = 0, lastShot = nil, swingAfterShot = nil, lastText = "",
	}
end

local function settings()
	local s, d = ns.db.settings, ns.Engine.DEFAULTS
	local function g(k) if s[k] == nil then return d[k] end return s[k] end
	local melee, minRange = ns.Engine.TargetRanges(g("targetSize"))
	local spot = (minRange or g("minRange")) + g("spotSlack")
	return (spot - (melee or g("meleeRange"))) / g("runSpeed"), g("weaveTolerance")
end

local function rangedSpeed()
	local sp = UnitRangedDamage and UnitRangedDamage("player")
	return (sp and sp > 0) and sp or 3
end

------------------------------------------------------------------------
-- events

function Live.OnShot(t)
	local f = fight
	f.shots = f.shots + 1
	if f.swingAfterShot then
		-- A weave: shot -> swing -> this shot.
		local idealIn, tol = settings()
		local swing = f.swingAfterShot
		local wasteIn = math.max(0, (swing - f.lastShot) - idealIn - TOLERANCE)
		local wasteShot = math.max(0, (t - swing) - rangedSpeed() - TOLERANCE)
		local w = wasteIn + wasteShot
		f.weaves = f.weaves + 1
		f.waste, f.wasteIn, f.wasteShot = f.waste + w, f.wasteIn + wasteIn, f.wasteShot + wasteShot
		if w <= tol then f.clean = f.clean + 1 end
		f.lastText = ("last weave %s%.2fs|r wasted  (walk-in +%.2f, Auto Shot +%.2f)"):format(
			w <= tol and "|cff40ff40" or (w < 0.5 and "|cffffd100" or "|cffff6040"), w, wasteIn, wasteShot)
		Live.Show()
	elseif f.lastShot then
		-- No weave: just check the shot came on time.
		local late = math.max(0, (t - f.lastShot) - rangedSpeed() - TOLERANCE)
		if late > 0.2 then
			f.waste, f.wasteShot = f.waste + late, f.wasteShot + late
			f.lastText = ("Auto Shot came |cffff6040%.2fs|r late"):format(late)
		end
	end
	f.lastShot, f.swingAfterShot = t, nil
	Live.Refresh()
end

function Live.OnSwing(t)
	local f = fight
	if f.lastShot and not f.swingAfterShot then f.swingAfterShot = t end
end

function Live.OnEvent(event)
	if event == "PLAYER_REGEN_DISABLED" then
		fight = newFight()
	elseif event == "PLAYER_REGEN_ENABLED" then
		Live.EndFight()
	elseif event == "COMBAT_LOG_EVENT_UNFILTERED" and fight then
		local _, sub, _, src, _, _, _, _, _, _, _, spellId, spellName = CombatLogGetCurrentEventInfo()
		if src ~= Live.guid then return end
		local t = GetTime()
		if sub == "RANGE_DAMAGE" or sub == "RANGE_MISSED" then
			if spellId == AUTO_SHOT or spellName == Live.autoShotName then Live.OnShot(t) end
		elseif sub == "SWING_DAMAGE" or sub == "SWING_MISSED" then
			Live.OnSwing(t)
		elseif (sub == "SPELL_DAMAGE" or sub == "SPELL_MISSED") and spellName == Live.raptorName then
			Live.OnSwing(t) -- Raptor Strike replaces the swing
		end
	end
end

function Live.EndFight()
	local f = fight
	fight = nil
	if not f or f.weaves == 0 then return end
	local per = f.waste / f.weaves
	local score = math.floor(math.max(0, 100 - 40 * per) + 0.5)
	local grade = score >= 95 and "S" or score >= 85 and "A" or score >= 70 and "B" or score >= 50 and "C" or "D"
	ns.msg(("fight: %d weaves, %d clean, %.2fs wasted per weave (walk-in %.2f, Auto Shot %.2f) - grade %s"):format(
		f.weaves, f.clean, per, f.wasteIn / f.weaves, f.wasteShot / f.weaves, grade))
	ns.Extras.Record({ score = score, grade = grade, waste = f.waste, wastePerWeave = per, weaves = f.weaves, clean = f.clean },
		"live", math.floor(GetTime() - f.start), "live")
	if Live.frame then
		Live.frame.text:SetText(("Fight over: %d weaves, %.2fs per weave, grade %s"):format(f.weaves, per, grade))
		if C_Timer then C_Timer.After(15, function() if not fight then Live.frame:Hide() end end) end
	end
end

------------------------------------------------------------------------
-- the small live panel

function Live.Show()
	if not ns.db.liveShow then return end
	if not Live.frame then Live.Create() end
	Live.frame:Show()
end

function Live.Create()
	local f = CreateFrame("Frame", "WeaveTrainerLiveFrame", UIParent)
	Live.frame = f
	f:SetSize(330, 46)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	local pos = ns.db.livePos
	if pos then f:SetPoint(pos[1], UIParent, pos[4] or pos[1], pos[2], pos[3])
	else f:SetPoint("TOP", 0, -140) end
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint()
		ns.db.livePos = { p, x, y, rp }
	end)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.6)
	bg:SetAllPoints()
	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.title:SetPoint("TOPLEFT", 6, -5)
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
	f:Hide()
end

function Live.Refresh()
	if not Live.frame or not fight then return end
	local f = fight
	local per = f.weaves > 0 and f.waste / f.weaves or 0
	Live.frame.title:SetText(("Weave Trainer live  -  %d weaves, %d clean, %.2fs per weave"):format(f.weaves, f.clean, per))
	Live.frame.text:SetText(f.lastText)
end

------------------------------------------------------------------------

function Live.Init()
	Live.guid = UnitGUID and UnitGUID("player")
	local function name(id) return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or (GetSpellInfo and GetSpellInfo(id)) end
	Live.autoShotName = name(AUTO_SHOT) or "Auto Shot"
	Live.raptorName = name(14266) or name(2973) or "Raptor Strike"
	local _, class = UnitClass("player")
	if class ~= "HUNTER" or not CombatLogGetCurrentEventInfo then return end
	local ev = CreateFrame("Frame")
	Live.events = ev
	ev:SetScript("OnEvent", function(_, e) Live.OnEvent(e) end)
	Live.SetEnabled(ns.db.live)
end

function Live.SetEnabled(on)
	local ev = Live.events
	if not ev then return end
	local events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "COMBAT_LOG_EVENT_UNFILTERED" }
	for _, e in ipairs(events) do
		if on then pcall(ev.RegisterEvent, ev, e) else ev:UnregisterEvent(e) end
	end
	if not on and Live.frame then Live.frame:Hide() end
end
