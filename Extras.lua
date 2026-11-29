-- WeaveTrainer: minimap button, Key Bindings entry, sound cues, score
-- history and (opt-in) guild score sharing.

local ADDON, ns = ...

local X = {}
ns.Extras = X

------------------------------------------------------------------------
-- WoW's Key Bindings menu (Bindings.xml calls these)

BINDING_HEADER_WEAVETRAINER = "Weave Trainer"
BINDING_NAME_WEAVETRAINER_TOGGLE = "Open / close the trainer"
BINDING_NAME_WEAVETRAINER_START = "Start / pause a drill"

function WeaveTrainer_Toggle() ns.UI:Toggle_Window() end
function WeaveTrainer_Start()
	ns.UI:Create()
	if not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
	ns.UI:StartOrPause()
end

------------------------------------------------------------------------
-- minimap button (drag to move around the minimap, click to open)

function X.CreateMinimapButton()
	if X.mini or not Minimap then return end
	local db = ns.db
	db.minimap = db.minimap or { angle = 200, hide = false }
	local b = CreateFrame("Button", "WeaveTrainerMinimapButton", Minimap)
	X.mini = b
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local icon = b:CreateTexture(nil, "BACKGROUND")
	icon:SetTexture("Interface\\Icons\\Ability_Hunter_RunningShot")
	icon:SetSize(20, 20)
	icon:SetPoint("TOPLEFT", 7, -5)
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")

	local function place()
		local a = math.rad(db.minimap.angle)
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
	end
	place()
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local sc = Minimap:GetEffectiveScale()
			db.minimap.angle = math.deg(math.atan2(cy / sc - my, cx / sc - mx))
			place()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			ns.UI:Create(); ns.UI.frame:Show(); ns.Settings.Open()
		else
			ns.UI:Toggle_Window()
		end
	end)
	b:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Weave Trainer")
		GameTooltip:AddLine("Left-click: open / close", 1, 1, 1)
		GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
		GameTooltip:AddLine("Drag: move", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	X.UpdateMinimap()
end

function X.UpdateMinimap()
	if not X.mini then return end
	if ns.db.minimap.hide then X.mini:Hide() else X.mini:Show() end
end

------------------------------------------------------------------------
-- sound cues: a sound when the coach switches to GO IN / GO OUT / ...

local SOUNDS = {
	IN = 856,      -- igMainMenuOptionCheckBoxOn
	OUT = 857,     -- igMainMenuOptionCheckBoxOff
	ATTACK = 3081, -- TellMessage
	AUTO = 3081,
	MECH = 8959,   -- RaidWarning
}
local lastCue

function X.Cue(cue)
	if cue == lastCue then return end
	lastCue = cue
	if not ns.db.sound or not cue then return end
	local id = SOUNDS[cue]
	if id and PlaySound then pcall(PlaySound, id, "Master") end
end

function X.Sound(kind)
	if ns.db.sound and SOUNDS[kind] and PlaySound then pcall(PlaySound, SOUNDS[kind], "Master") end
end

------------------------------------------------------------------------
-- score history

local MAX_HISTORY = 100

function X.Record(sm, mode, duration, encounter)
	local h = ns.db.history
	h[#h + 1] = {
		t = time and time() or 0, mode = mode, dur = duration, enc = encounter,
		score = sm.score, grade = sm.grade, waste = sm.waste, per = sm.wastePerWeave,
		weaves = sm.weaves, clean = sm.clean, streak = sm.bestStreak, rot = sm.rotationScore,
	}
	while #h > MAX_HISTORY do table.remove(h, 1) end
	if sm.bestStreak and sm.bestStreak > (ns.db.bestStreak or 0) then ns.db.bestStreak = sm.bestStreak end
end

------------------------------------------------------------------------
-- guild sharing (opt-in): best scores go to guildmates who run the addon

local PREFIX = "WeaveTrnr"
local lastSend = 0

function X.InitComm()
	local reg = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
	if reg then pcall(reg, PREFIX) end
	local f = CreateFrame("Frame")
	f:RegisterEvent("CHAT_MSG_ADDON")
	f:SetScript("OnEvent", function(_, _, prefix, msg, channel, sender) X.OnComm(prefix, msg, channel, sender) end)
end

local function send(msg)
	if not ns.db.share or not (IsInGuild and IsInGuild()) then return end
	local fn = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
	if fn then pcall(fn, PREFIX, msg, "GUILD") end
end

-- "B:<drill>:<score>:<waste>:<grade>"  drill = "<mode>-<duration>"
function X.ShareBest(key, best)
	send(("B:%s:%d:%.2f:%s"):format(key, best.score, best.waste or 0, best.grade or "?"))
end

function X.AskGuild()
	if GetTime and GetTime() - lastSend < 30 then return end
	lastSend = GetTime and GetTime() or 0
	send("Q")
end

function X.OnComm(prefix, msg, channel, sender)
	if prefix ~= PREFIX or channel ~= "GUILD" or not ns.db then return end
	local me = UnitName and UnitName("player")
	local name = sender and sender:match("^([^%-]+)") or sender
	if name == me then return end
	if msg == "Q" then
		-- Someone asked: send our bests, spread out a little.
		if not ns.db.share then return end
		local function reply()
			for key, best in pairs(ns.db.best) do X.ShareBest(tostring(key), best) end
		end
		if C_Timer then C_Timer.After(1 + math.random() * 4, reply) else reply() end
		return
	end
	local key, score, waste, grade = msg:match("^B:([^:]+):(%d+):([%d%.]+):(%a)$")
	if key then
		ns.db.guild[name] = ns.db.guild[name] or {}
		ns.db.guild[name][key] = { score = tonumber(score), waste = tonumber(waste), grade = grade }
		if ns.History and ns.History.Refresh then ns.History.Refresh() end
	end
end
