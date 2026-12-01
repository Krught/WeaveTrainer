-- WeaveTrainer: playback in the main window.
--   Watch the bot: the perfect player plays your current drill live (it plays
--     a little ahead of what you see), looping until you stop it.
--   Replay: one of your recorded drills, with the perfect ghost on the same
--     drill to compare: its marker, its line on the strip, a see-through model,
--     or the whole view switched to the ghost's run.
-- While it plays, the window's view, bars and action bars show the playback
-- (UI.eng is a Playback stand-in engine), the buttons under the view become
-- playback controls with a strip of your distance over time, and a feed in
-- the view says what just happened and why.

local ADDON, ns = ...

local Player = {}
ns.Player = Player

local max, min, floor = math.max, math.min, math.floor

local W, STRIP_H, PAGE = 576, 34, 20  -- strip width / height, seconds per strip page
local SPEEDS = { 0.25, 0.5, 1, 2 }
local FEED_MAX = 14

local P -- the playback in progress (Player.active), or nil

local function fmtTime(t)
	t = max(0, t or 0)
	return ("%d:%04.1f"):format(floor(t / 60), t % 60)
end

local function tip(b, title, text)
	b:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(title)
		if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

------------------------------------------------------------------------
-- building the controls (once)

function Player.Create()
	if Player.ctl then return end
	local UI = ns.UI
	local f, view = UI.frame, UI.view
	local tex, text, button = UI.tex, UI.text, UI.button

	-- Controls where the buttons under the view are.
	local ctl = CreateFrame("Frame", nil, f)
	Player.ctl = ctl
	ctl:SetSize(W, 92)
	ctl:SetPoint("BOTTOMLEFT", 12, 8)
	ctl:SetFrameLevel(f:GetFrameLevel() + 5)
	ctl:Hide()

	local B = {}
	Player.btn = B
	B.play = button(ctl, "Pause", 52, function() Player.TogglePlay() end)
	tip(B.play, "Play / pause", "Your Start key does it too.")
	B.prev = button(ctl, "< Prev", 56, function() Player.JumpMistake(-1) end)
	tip(B.prev, "Previous mistake", "Back to the last weave that wasted time.")
	B.next = button(ctl, "Next >", 56, function() Player.JumpMistake(1) end)
	tip(B.next, "Next mistake", "On to the next weave that wasted time (or skipped).")
	B.speed = button(ctl, "1x", 60, function() Player.CycleSpeed() end)
	tip(B.speed, "Speed", "0.25x, 0.5x, 1x or 2x.")
	B.tour = button(ctl, "Step", 70, function() Player.ToggleTour() end)
	B.show = button(ctl, "View: You", 80, function() Player.ToggleShow() end)
	tip(B.show, "Whose run the view shows", "Your run, or the perfect ghost's run on the same drill at the same moment.")
	B.ghost = button(ctl, "Ghost", 76, function() Player.ToggleGhostModel() end)
	tip(B.ghost, "Ghost model", "A see-through second character on the lane: the other run (the ghost, or you while you view the ghost).")
	B.newrun = button(ctl, "New run", 64, function() Player.NewBotRun() end)
	tip(B.newrun, "New run", "The bot starts the drill again (a new boss timeline and new procs).")
	B.loop = button(ctl, "Loop: On", 70, function()
		if not P then return end
		P.loop = not P.loop
		ns.db.simLoop = P.loop
		Player.RefreshControls()
	end)
	tip(B.loop, "Loop", "Start the WoWSims run again from the top when it ends.")
	B.feed = button(ctl, "Feed", 46, function() ns.db.playFeed = ns.db.playFeed == false; Player.RefreshControls() end)
	tip(B.feed, "Feed", "Show or hide the steps and 'What just happened' in the view.")
	B.exit = button(ctl, "Exit", 44, function() Player.Exit() end)
	tip(B.exit, "Exit", "Back to the trainer (Esc does it too).")

	-- Strip: distance over PAGE seconds; overview: the whole run.
	local strip = CreateFrame("Button", nil, ctl)
	Player.strip = strip
	strip:SetSize(W, STRIP_H)
	strip:SetPoint("BOTTOMLEFT", 0, 40)
	strip:RegisterForClicks("LeftButtonUp")
	tex(strip, "BACKGROUND", 0, 1, 1, 1, 0.05):SetAllPoints()
	strip.melee = tex(strip, "BORDER", 0, 0.2, 0.8, 0.2, 0.18)
	strip.dead = tex(strip, "BORDER", 0, 0.9, 0.15, 0.15, 0.22)
	strip.spot = tex(strip, "BORDER", 1, 1, 0.8, 0.1, 0.5)
	strip.spot:SetHeight(1)
	strip.head = tex(strip, "OVERLAY", 5, 1, 1, 1, 0.95)
	strip.head:SetWidth(2)
	strip.you, strip.other, strip.ticks, strip.bands = {}, {}, {}, {}
	strip:SetScript("OnMouseDown", function() Player.drag = "strip"; Player.DragSeek() end)
	strip:SetScript("OnMouseUp", function() Player.drag = nil end)
	tip(strip, "Timeline", "Your distance from the boss over 20 s: white you, grey the ghost. Blue ticks on top: Auto Shots. Orange below: swings (yellow: Raptor Strike). Red: weaves that wasted time. Click or drag to jump.")

	local ov = CreateFrame("Button", nil, ctl)
	Player.ov = ov
	ov:SetSize(W, 8)
	ov:SetPoint("BOTTOMLEFT", 0, 29)
	ov:RegisterForClicks("LeftButtonUp")
	tex(ov, "BACKGROUND", 0, 1, 1, 1, 0.1):SetAllPoints()
	ov.view = tex(ov, "BORDER", 0, 1, 1, 1, 0.25)
	ov.head = tex(ov, "OVERLAY", 2, 1, 1, 1, 1)
	ov.head:SetWidth(2)
	ov.ticks = {}
	ov:SetScript("OnMouseDown", function() Player.drag = "ov"; Player.DragSeek() end)
	ov:SetScript("OnMouseUp", function() Player.drag = nil end)
	tip(ov, "The whole run", "Red: weaves that wasted time. The light box is the part the strip shows. Click or drag to jump.")

	Player.info = text(ctl, "GameFontHighlightSmall")
	Player.info:SetPoint("BOTTOMLEFT", strip, "TOPLEFT", 0, 3)
	Player.legend = text(ctl, "GameFontDisableSmall")
	Player.legend:SetPoint("BOTTOMRIGHT", strip, "TOPRIGHT", 0, 3)

	-- The feed: the weave's four steps and what just happened, in the view.
	local fp = CreateFrame("Frame", nil, view)
	Player.feedPanel = fp
	fp:SetSize(196, 172)
	fp:SetPoint("TOPRIGHT", view, "TOPRIGHT", -6, -48)
	fp:SetFrameLevel(view:GetFrameLevel() + 9)
	tex(fp, "BACKGROUND", 0, 0, 0, 0, 0.62):SetAllPoints()
	fp.steps = {}
	for i = 1, 4 do
		local l = text(fp, "GameFontHighlightSmall")
		l:SetPoint("TOPLEFT", 8, -6 - (i - 1) * 13)
		fp.steps[i] = l
	end
	fp.detail = text(fp, "GameFontHighlightSmall")
	fp.detail:SetPoint("TOPLEFT", 8, -60)
	fp.detail:SetWidth(182)
	fp.detail:SetJustifyH("LEFT")
	fp.head = text(fp, "GameFontNormalSmall")
	fp.head:SetPoint("TOPLEFT", 8, -86)
	fp.head:SetText("What just happened")
	fp.feed = text(fp, "GameFontHighlightSmall")
	fp.feed:SetPoint("TOPLEFT", 8, -100)
	fp.feed:SetWidth(182)
	fp.feed:SetHeight(68)
	fp.feed:SetJustifyH("LEFT")
	fp.feed:SetJustifyV("TOP")
	if fp.feed.SetWordWrap then fp.feed:SetWordWrap(true) end
	fp:Hide()

	-- The tour's pop-up.
	local pop = CreateFrame("Frame", nil, view)
	Player.pop = pop
	pop:SetSize(340, 128)
	pop:SetPoint("CENTER", view, "CENTER", -60, 6)
	pop:SetFrameLevel(view:GetFrameLevel() + 14)
	pop:EnableMouse(true)
	tex(pop, "BACKGROUND", 0, 0.03, 0.03, 0.05, 0.94):SetAllPoints()
	for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
		{ "TOPLEFT", "BOTTOMLEFT", "w" }, { "TOPRIGHT", "BOTTOMRIGHT", "w" } }) do
		local l = tex(pop, "BORDER", 0, 0.85, 0.7, 0.35, 1)
		l:SetPoint(e[1]); l:SetPoint(e[2])
		if e[3] == "h" then l:SetHeight(1) else l:SetWidth(1) end
	end
	pop.step = text(pop, "GameFontDisableSmall")
	pop.step:SetPoint("TOPLEFT", 12, -8)
	pop.title = text(pop, "GameFontNormalLarge")
	pop.title:SetPoint("TOPLEFT", 12, -22)
	pop.text = text(pop, "GameFontHighlight")
	pop.text:SetPoint("TOPLEFT", 12, -44)
	pop.text:SetWidth(316)
	pop.text:SetJustifyH("LEFT")
	pop.next = button(pop, "Continue", 90, function() Player.Continue() end)
	pop.next:SetPoint("BOTTOMLEFT", 12, 8)
	pop.skip = button(pop, "Skip the tour", 100, function() Player.SkipTour() end)
	pop.skip:SetPoint("LEFT", pop.next, "RIGHT", 8, 0)
	pop:Hide()

	-- The ghost model: a see-through second you.
	local okModel, m = pcall(CreateFrame, "PlayerModel", nil, view)
	if okModel and m then
		Player.ghostModel = m
		m:SetSize(190, 240)
		m:SetFrameLevel(view:GetFrameLevel() + 2)
		if m.SetModelAlpha then pcall(m.SetModelAlpha, m, 0.45) end
		m:SetAlpha(0.5)
		m:Hide()
	end
end

------------------------------------------------------------------------
-- starting and stopping

local function newState(kind)
	return {
		kind = kind, t = 0, speed = ns.db.playSpeed or 1, playing = true, show = "you",
		feed = {}, lastKey = {}, voice = kind == "bot" and "coach" or "review",
		ghostModel = ns.db.ghostModel ~= false, stripKey = nil, ovKey = nil,
	}
end

local function begin()
	local UI = ns.UI
	UI:Create()
	if not UI.frame:IsShown() then UI.frame:Show() end
	Player.Create()
	ns.Tutorial.Stop()
	ns.Overlay.HideAll()
	UI:CancelTargeting()
	if UI.eng and UI.eng.running and not UI.eng.source and not Player.active then
		-- A drill in progress is thrown away (like Restart).
		UI.eng.running = false
	end
	UI.challenge = nil
	if UI.ghostEng then UI.ghostEng = nil end
end

local function attach(pb)
	pb.onPause = function(p) if p then Player.SetPlaying(false) end end
	return pb
end

-- Watch the perfect player play your current drill.
function Player.StartBot()
	if InCombatLockdown and InCombatLockdown() then ns.msg("can't start in combat."); return end
	begin()
	P = newState("bot")
	Player.active = P
	Player.NewBotRun(true)
	if not ns.db.botTourSeen then
		P.tour, P.tourAuto = true, true
		Player.Popup("intro", ns.Narrate.TITLE.intro, ns.Narrate.INTRO[ns.Narrate.Variant(P.you.s)], "Step by step")
	end
	Player.RefreshControls()
end

function Player.NewBotRun(first)
	if not P or P.kind ~= "bot" then return end
	local UI = ns.UI
	local settings = UI:DrillSettings()
	local seed = floor((GetTime and GetTime() or 1) * 1000) % 100000 + 1
	local bot = ns.Engine.New(settings, seed)
	bot:Start()
	P.bot = bot
	P.you = attach(ns.Playback.New(bot.rec, bot))
	P.t, P.prev, P.stripKey, P.ovKey = 0, nil, nil, nil
	P.cycle = { fires = 0, phases = {} }
	if not first then Player.AddFeed({ text = "New run.", color = "dim", t = 0 }) end
	Player.SetTime(0, false)
	UI:RefreshButtons()
end

-- Play a recording. ghostRec: the ghost's recording if there is one (else it's
-- worked out again, a slice per frame). opts.seek: start there; opts.label;
-- opts.coach: the coach explains it (an imported WoWSims run), no mistakes.
function Player.StartReplay(rec, ghostRec, opts)
	if not rec or not rec.c or not rec.c.t[1] then ns.msg("nothing to replay yet: finish a drill first."); return end
	if InCombatLockdown and InCombatLockdown() then ns.msg("can't start in combat."); return end
	opts = opts or {}
	begin()
	P = newState("replay")
	Player.active = P
	P.label = opts.label
	P.coachRun = opts.coach and true or false
	if P.coachRun then P.voice = "coach"; P.loop = ns.db.simLoop ~= false end
	P.you = attach(ns.Playback.New(rec))
	if ghostRec == rec then ghostRec = nil end
	-- Who the ghost is: the perfect bot, or the imported WoWSims run.
	P.ghostName = ns.Sim.IsSim(ghostRec) and "sim" or "ghost"
	if ghostRec and ghostRec.c and ghostRec.c.t[1] then
		P.ghost = attach(ns.Playback.New(ghostRec))
	elseif rec.seed and rec.s then
		local ok, job = pcall(ns.Playback.GhostJob, rec)
		if ok then P.ghostJob = job end
	end
	-- Mistakes: weaves that wasted more than your tolerance, skipped weaves, walking without swinging.
	P.mistakes = {}
	local tol = rec.s.weaveTolerance or 0.15
	for _, e in ipairs(P.coachRun and {} or rec.events) do
		if e[2] == "weave" then
			local p = e[5] or {}
			if p.kind ~= "weave" or (e[3] or 0) > tol then
				P.mistakes[#P.mistakes + 1] = { t = e[4] or (e[1] - 2), endT = e[1], waste = e[3] or 0, kind = p.kind }
			end
		elseif e[2] == "mech" then
			P.mistakes[#P.mistakes + 1] = { t = e[1] - 1, endT = e[1], waste = 0, kind = "mech" }
		end
	end
	table.sort(P.mistakes, function(a, b) return a.t < b.t end)
	local t0 = P.you:StartT()
	Player.SetTime(opts.seek and max(t0, opts.seek) or t0, false)
	Player.RefreshControls()
	ns.UI:RefreshButtons()
end

-- Back to the trainer. silent: the caller makes the new engine itself.
function Player.Exit(silent)
	if not P then return end
	P = nil
	Player.active = nil
	Player.drag = nil
	if Player.ctl then
		Player.ctl:Hide(); Player.feedPanel:Hide(); Player.pop:Hide()
		if Player.ghostModel then Player.ghostModel:Hide() end
	end
	if not silent then ns.UI:NewEngine() end
	ns.UI:RefreshButtons()
end

------------------------------------------------------------------------
-- the clock

function Player.IsPlaying() return P and P.playing and not P.waiting end

function Player.SetPlaying(on)
	if not P then return end
	P.playing = on and true or false
	Player.RefreshControls()
end

function Player.TogglePlay()
	if not P then return end
	if P.waiting then Player.Continue(); return end
	if not P.playing and P.kind == "replay" and P.t >= P.you:EndT() - 0.01 then
		Player.Seek(P.you:StartT())
	end
	Player.SetPlaying(not P.playing)
end

function Player.Restart()
	if not P then return end
	if P.kind == "bot" then Player.NewBotRun(); P.playing = true
	else Player.Seek(P.you:StartT()); P.playing = true end
	Player.RefreshControls()
end

function Player.Seek(t)
	if not P then return end
	if P.kind == "bot" then t = min(t, P.bot.t) end
	P.feed = {}
	ns.Recent.Clear()
	Player.HidePopup()
	Player.SetTime(t, false)
end

function Player.CycleSpeed()
	if not P then return end
	local nxt = SPEEDS[1]
	for i, v in ipairs(SPEEDS) do if v == P.speed then nxt = SPEEDS[i % #SPEEDS + 1] end end
	P.speed = nxt
	ns.db.playSpeed = nxt
	Player.RefreshControls()
end

function Player.ToggleTour()
	if not P then return end
	P.tour = not P.tour
	P.tourAuto = false
	if not P.tour then Player.HidePopup() end
	Player.RefreshControls()
end

function Player.ToggleShow()
	if not P or not P.ghost then return end
	P.show = P.show == "you" and "ghost" or "you"
	P.voice = P.show == "ghost" and "coach" or "review"
	P.prev = nil
	Player.AddFeed({ text = P.show == "ghost" and ("Now showing the " .. P.ghostName .. "'s run.") or "Now showing your run.", color = "dim", t = P.t })
	Player.SetTime(P.t, false)
	Player.RefreshControls()
end

function Player.ToggleGhostModel()
	if not P then return end
	P.ghostModel = not P.ghostModel
	ns.db.ghostModel = P.ghostModel
	Player.RefreshControls()
end

function Player.JumpMistake(dir)
	if not P or not P.mistakes then return end
	local pick
	if dir > 0 then
		for _, m in ipairs(P.mistakes) do
			if m.t - 1 > P.t + 0.05 then pick = m; break end
		end
	else
		for i = #P.mistakes, 1, -1 do
			local m = P.mistakes[i]
			if m.t - 1 < P.t - 1.5 then pick = m; break end
		end
	end
	if not pick then ns.UI:Feedback(dir > 0 and "No more mistakes after this." or "No mistakes before this.", 0.8, 0.8, 0.8); return end
	Player.Seek(pick.t - 1)
	P.playing = true
	Player.RefreshControls()
end

-- The run the view shows, and the other one.
function Player.Shown() return P and (P.show == "ghost" and P.ghost or P.you) end
function Player.Other()
	if not P then return nil end
	if P.show == "ghost" then return P.you end
	return P.ghost
end

-- The position bar's label: who the white mark and the grey mark are.
function Player.PosLabel()
	if not P then return nil end
	if P.kind == "bot" then return "|cffffffffbot|r" end
	local g = P.ghostName or "ghost"
	if P.coachRun then return "|cffffffffsim|r" end
	if P.show == "ghost" then return "|cffffffff" .. g .. "|r |cffaaaaaayou|r" end
	return P.ghost and ("|cffffffffyou|r |cffaaaaaa" .. g .. "|r") or "|cffffffffyou|r"
end

-- Called by the UI every frame while playing back.
function Player.Update(dt)
	if not P then return end
	-- The ghost of a saved replay, worked out a slice per frame.
	local job = P.ghostJob
	if job and not job.done then
		local ok = pcall(job.Step, job, 1500)
		if not ok then P.ghostJob = nil
		elseif job.done then
			P.ghost = attach(ns.Playback.New(job.eng.rec))
			P.ghost:Seek(P.t)
			P.ghostJob = nil
			P.stripKey, P.ovKey = nil, nil
			Player.RefreshControls()
		end
	end
	-- Dragging on the strip / overview.
	if Player.drag then
		if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then Player.DragSeek() else Player.drag = nil end
	end
	local adv = (P.playing and not P.waiting and not Player.drag) and dt * P.speed or 0
	local target = P.t + adv
	if P.kind == "bot" then
		local bot = P.bot
		bot:BotAdvance(target + 0.05, 4000)
		if not bot.running and target >= bot.t - 1e-6 then
			-- The drill is over: the bot goes again.
			Player.NewBotRun()
			return
		end
	end
	local endT = P.you:EndT()
	if target >= endT and P.kind == "replay" and P.playing and P.loop then
		-- Looping the WoWSims run: back to the top, still playing.
		Player.Seek(P.you:StartT())
		Player.AddFeed({ text = "From the top again (Loop).", color = "dim", t = P.t })
		Player.Draw()
		return
	end
	if target >= endT and P.kind == "replay" and P.playing then
		target = endT
		P.playing = false
		Player.AddFeed({ text = "End of the replay.", color = "dim", t = endT })
		Player.RefreshControls()
	end
	Player.SetTime(target, adv > 0 and adv < 0.6)
	Player.Draw()
end

-- Move both runs to t; going forward a little, play the effects and narrate.
function Player.SetTime(t, forward)
	if not P then return end
	local cy, cg = forward and {} or nil, forward and {} or nil
	P.you:Seek(t, cy)
	if P.ghost then P.ghost:Seek(t, cg) end
	P.t = P.you.t
	local shown = Player.Shown()
	ns.UI.eng = shown
	if not forward then
		P.prev = ns.Narrate.Snapshot(shown)
		return
	end
	local crossed = shown == P.you and cy or cg
	local UI = ns.UI
	for _, e in ipairs(crossed) do Player.Effect(e) end
	-- The see-through model swings / shoots with the other run.
	local other = Player.Other()
	local oc = other == P.you and cy or cg
	for _, e in ipairs(oc or {}) do
		if e[2] == "swing" or e[2] == "raptor" then P.otherAnim = { kind = "attack", untilT = P.t + 0.9 }
		elseif e[2] == "shot" then P.otherAnim = { kind = "fire", untilT = P.t + 0.45 } end
	end
	-- Narration.
	local NR = ns.Narrate
	local list = NR.Detect(P, shown, crossed)
	local stopAt
	for _, m in ipairs(list) do
		local last = P.lastKey[m.key]
		if not last or math.abs(P.t - last) > 0.25 then
			P.lastKey[m.key] = P.t
			Player.AddFeed(m)
			if m.stop and P.tour and not stopAt then stopAt = m end
			if P.cycle and m.key == "fire" then P.cycle.fires = P.cycle.fires + 1 end
		end
	end
	if P.cycle then P.cycle.phases[NR.Phase(shown)] = true end
	if stopAt then
		Player.Popup(stopAt.key, NR.TITLE[stopAt.key] or stopAt.key, stopAt.text,
			("Step %d of 4: %s"):format(NR.Phase(shown), NR.STEPS[NR.Variant(shown.s)][NR.Phase(shown)][1]))
	end
	-- The first tour ends after one whole weave.
	if P.tourAuto and P.cycle and P.cycle.fires >= 2 and P.cycle.phases[1] and P.cycle.phases[2]
		and P.cycle.phases[3] and P.cycle.phases[4] and not P.waiting then
		P.tourAuto, P.tour = false, false
		ns.db.botTourSeen = true
		Player.Popup("end", "That's one weave",
			"It keeps looping now. Slow it down with the speed button, drag the strip to go back, or turn 'Step' on to stop at every action again.",
			"End of the tour", true)
		Player.RefreshControls()
	end
end

-- A recorded event as the live drill's effects (arrows, swings, floats, cast bar).
function Player.Effect(e)
	local UI = ns.UI
	local k = e[2]
	if k == "shot" then UI:OnEngineEvent("shot", e[6] or 0, e[7], e[3] or 0, P.voice == "review" and e[4] or nil, e[5])
	elseif k == "swing" then UI:OnEngineEvent("melee", e[3] or 0, e[4], false)
	elseif k == "raptor" then UI:OnEngineEvent("melee", e[3] or 0, e[4], true)
	elseif k == "spell" or k == "item" then UI:OnEngineEvent("ability", e[3], e[4], e[5])
	elseif k == "cast" then UI:OnEngineEvent("cast", e[3], e[4])
	elseif k == "queue" then UI:OnEngineEvent("queue")
	elseif k == "warn" then UI:OnEngineEvent("warn", e[3])
	elseif k == "mech" then UI:OnEngineEvent("mech", e[3] == "breath" and "Hit by Flame Breath!" or "Knocked back!")
	elseif k == "error" and P.voice == "review" then UI:OnEngineEvent("error", e[3])
	end
end

------------------------------------------------------------------------
-- the tour

function Player.Popup(key, title, body, step, endOnly)
	if not P or not Player.pop then return end
	local pop = Player.pop
	pop.step:SetText(step or "")
	pop.title:SetText(title or "")
	pop.text:SetText(body or "")
	pop.skip:SetShown(not endOnly and (P.tour or P.tourAuto) and true or false)
	pop.next:SetText(endOnly and "OK" or "Continue")
	pop:Show()
	P.waiting = true
	Player.RefreshControls()
end

function Player.HidePopup()
	if Player.pop then Player.pop:Hide() end
	if P then P.waiting = false end
end

function Player.Continue()
	Player.HidePopup()
	if P then P.playing = true end
	Player.RefreshControls()
end

function Player.SkipTour()
	if not P then return end
	P.tour, P.tourAuto = false, false
	if P.kind == "bot" then ns.db.botTourSeen = true end
	Player.Continue()
end

------------------------------------------------------------------------
-- the feed

function Player.AddFeed(m)
	if not P then return end
	local C = ns.Narrate.COLOR
	table.insert(P.feed, 1, ("|cff888888%s|r %s%s|r"):format(fmtTime(m.t or P.t), C[m.color] or C.info, m.text))
	while #P.feed > FEED_MAX do table.remove(P.feed) end
	P.feedDirty = true
end

------------------------------------------------------------------------
-- drawing

function Player.RefreshControls()
	if not Player.ctl then return end
	local B = Player.btn
	if not P then Player.ctl:Hide(); return end
	Player.ctl:Show()
	local bot = P.kind == "bot"
	B.play:SetText(P.waiting and "Continue" or (P.playing and "Pause" or "Play"))
	B.speed:SetText(("%gx"):format(P.speed))
	if bot or P.coachRun then
		B.tour:SetText("Step: " .. (P.tour and "On" or "Off"))
		tip(B.tour, "Step by step", "Stop at every action with what happened and why.")
	else
		B.tour:SetText("Stops: " .. (P.tour and "On" or "Off"))
		tip(B.tour, "Stop at mistakes", "Pause at each weave that wasted time, each error and each boss hit, with what went wrong.")
	end
	if P.ghost then
		B.show:Enable(); B.show:SetText(P.show == "ghost" and (P.ghostName == "sim" and "View: Sim" or "View: Ghost") or "View: You")
		B.ghost:Enable(); B.ghost:SetText("Ghost: " .. (P.ghostModel and "On" or "Off"))
	else
		B.show:Disable(); B.show:SetText("View: You")
		B.ghost:Disable()
		B.ghost:SetText(P.ghostJob and ("Ghost %d%%"):format(floor(P.ghostJob:Progress() * 100)) or "No ghost")
	end
	B.feed:SetText(ns.db.playFeed == false and "|cff999999Feed|r" or "Feed")
	B.loop:SetText("Loop: " .. (P.loop and "On" or "Off"))
	local order = bot and { B.play, B.speed, B.tour, B.newrun, B.feed, B.exit }
		or P.coachRun and { B.play, B.speed, B.tour, B.show, B.ghost, B.loop, B.feed, B.exit }
		or { B.play, B.prev, B.next, B.speed, B.tour, B.show, B.ghost, B.feed, B.exit }
	for _, b in pairs(B) do b:Hide() end
	local prev
	for _, b in ipairs(order) do
		b:ClearAllPoints()
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("BOTTOMLEFT", 0, 2) end
		b:Show()
		prev = b
	end
	if not bot and P.mistakes then
		if #P.mistakes > 0 then B.prev:Enable(); B.next:Enable() else B.prev:Disable(); B.next:Disable() end
	end
	Player.feedPanel:SetShown(ns.db.playFeed ~= false)
	Player.legend:SetText(bot and "|cffffffffbot|r   ticks: |cff5aa5ffAuto Shot|r |cffff8c26swing|r |cffffd100Raptor|r"
		or P.coachRun and "|cffffffffsim|r   ticks: |cff5aa5ffAuto Shot|r |cffff8c26swing|r |cffffd100Raptor|r"
		or ("|cffffffffyou|r |cffaaaaaa%s|r   |cff5aa5ffshot|r |cffff8c26swing|r |cffff4040wasted|r"):format(P.ghostName or "ghost"))
end

local function bsearch(T, target)
	local lo, hi = 1, #T
	if hi == 0 then return nil end
	while lo < hi do
		local mid = floor((lo + hi + 1) / 2)
		if T[mid] <= target then lo = mid else hi = mid - 1 end
	end
	return lo
end

local function poolLine(pool, i, parent, r, g, b, a, thick)
	local l = pool[i]
	if not l then
		if parent.CreateLine then l = parent:CreateLine(nil, "ARTWORK") else l = parent:CreateTexture(nil, "ARTWORK") end
		pool[i] = l
	end
	if l.SetThickness then l:SetThickness(thick) end
	l:SetColorTexture(r, g, b, a)
	l:Show()
	return l
end

local function drawPath(pool, rec, p0, yOf, r, g, b, a, thick)
	local strip, n = Player.strip, 0
	local c = rec and rec.c
	if c then
		local T, D = c.t, c.d
		local i = bsearch(T, p0 * 100) or 1
		local px, py
		while T[i] and T[i] <= (p0 + PAGE) * 100 + 10 do
			local x = (T[i] / 100 - p0) / PAGE * W
			local y = yOf(D[i] / 100)
			if px and x >= -2 then
				n = n + 1
				local l = poolLine(pool, n, strip, r, g, b, a, thick)
				if l.SetStartPoint then
					l:SetStartPoint("BOTTOMLEFT", strip, max(0, px), py)
					l:SetEndPoint("BOTTOMLEFT", strip, min(W, x), y)
				else
					l:ClearAllPoints(); l:SetSize(2, 2); l:SetPoint("CENTER", strip, "BOTTOMLEFT", x, y)
				end
			end
			px, py = x, y
			i = i + 2 -- every 0.1 s is plenty for 20 s across the strip
		end
	end
	for k = n + 1, #pool do pool[k]:Hide() end
end

local TICK = {
	shot = { 0.35, 0.65, 1, "TOP", 10 }, swing = { 1, 0.55, 0.15, "BOTTOM", 9 }, raptor = { 1, 0.85, 0.1, "BOTTOM", 11 },
	mech = { 1, 0.2, 0.2, "TOP", STRIP_H },
}

function Player.DrawStrip()
	local strip, UI = Player.strip, ns.UI
	local you = P.you
	local s = you.s
	local p0 = floor(P.t / PAGE) * PAGE
	local liveEnd = P.kind == "bot" and floor(P.bot.t * 4) or 0
	local key = p0 .. ":" .. P.show .. ":" .. (P.ghost and 1 or 0) .. ":" .. liveEnd
	strip.p0 = p0
	if key ~= P.stripKey then
		P.stripKey = key
		local spot = s.minRange + (s.spotSlack or 1)
		local top = spot + 4
		local function yOf(d) return min(STRIP_H, max(0, d / top * STRIP_H)) end
		strip.melee:ClearAllPoints()
		strip.melee:SetPoint("BOTTOMLEFT"); strip.melee:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, yOf(s.meleeRange))
		strip.dead:ClearAllPoints()
		strip.dead:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, yOf(s.meleeRange))
		strip.dead:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, yOf(s.minRange))
		strip.spot:ClearAllPoints()
		strip.spot:SetPoint("LEFT", strip, "BOTTOMLEFT", 0, yOf(spot)); strip.spot:SetPoint("RIGHT", strip, "BOTTOMRIGHT", 0, yOf(spot))
		drawPath(strip.other, P.ghost and P.ghost.rec, p0, yOf, 0.7, 0.7, 0.7, 0.5, 3)
		drawPath(strip.you, you.rec, p0, yOf, 1, 1, 1, 1, 1.5)
		-- Ticks (you bold, the ghost faint) and wasted-time bands.
		local nt, nb = 0, 0
		local tol = s.weaveTolerance or 0.15
		local function tick(e, faint)
			local d = TICK[e[2]]
			if not d or e[1] < p0 or e[1] > p0 + PAGE then return end
			nt = nt + 1
			local m = strip.ticks[nt]
			if not m then m = strip:CreateTexture(nil, "OVERLAY"); strip.ticks[nt] = m end
			m:SetColorTexture(d[1], d[2], d[3], faint and 0.4 or 1)
			m:SetSize(2, faint and floor(d[5] / 2) or d[5])
			m:ClearAllPoints()
			m:SetPoint(d[4], strip, d[4] .. "LEFT", (e[1] - p0) / PAGE * W, 0)
			m:Show()
		end
		local function band(t0, t1, r, g, b, a)
			t0, t1 = max(t0, p0), min(t1, p0 + PAGE)
			if t1 <= t0 then return end
			nb = nb + 1
			local m = strip.bands[nb]
			if not m then m = strip:CreateTexture(nil, "BORDER", nil, 2); strip.bands[nb] = m end
			m:SetColorTexture(r, g, b, a)
			m:ClearAllPoints()
			m:SetPoint("TOPLEFT", strip, "TOPLEFT", (t0 - p0) / PAGE * W, 0)
			m:SetPoint("BOTTOMRIGHT", strip, "BOTTOMLEFT", max((t0 - p0) / PAGE * W + 1, (t1 - p0) / PAGE * W), 0)
			m:Show()
		end
		for _, e in ipairs(you.rec.events) do
			tick(e, false)
			if e[2] == "weave" and P.kind ~= "bot" then
				local p = e[5] or {}
				if p.kind ~= "weave" then band(e[4] or e[1] - 2, e[1], 1, 0.5, 0.1, 0.25)
				elseif (e[3] or 0) > tol then band(e[4] or e[1] - 2, e[1], 1, 0.15, 0.15, min(0.45, 0.12 + (e[3] or 0) * 0.3)) end
			end
		end
		if P.ghost then for _, e in ipairs(P.ghost.rec.events) do tick(e, true) end end
		for k = nt + 1, #strip.ticks do strip.ticks[k]:Hide() end
		for k = nb + 1, #strip.bands do strip.bands[k]:Hide() end
	end
	strip.head:ClearAllPoints()
	local hx = (P.t - p0) / PAGE * W
	strip.head:SetPoint("TOP", strip, "TOPLEFT", hx, 0)
	strip.head:SetPoint("BOTTOM", strip, "BOTTOMLEFT", hx, 0)
end

function Player.DrawOverview()
	local ov = Player.ov
	local t0, full = P.you:StartT(), max(1, P.you:FullT())
	local span = max(1, full - t0)
	local function xOf(t) return max(0, min(W, (t - t0) / span * W)) end
	local key = t0 .. ":" .. full .. ":" .. #(P.mistakes or {})
	if key ~= P.ovKey then
		P.ovKey = key
		local n = 0
		for _, m in ipairs(P.mistakes or {}) do
			n = n + 1
			local tk = ov.ticks[n]
			if not tk then tk = ov:CreateTexture(nil, "ARTWORK"); ov.ticks[n] = tk end
			if m.kind == "weave" then tk:SetColorTexture(1, 0.2, 0.2, 0.9) else tk:SetColorTexture(1, 0.6, 0.1, 0.9) end
			tk:ClearAllPoints()
			tk:SetPoint("TOPLEFT", ov, "TOPLEFT", xOf(m.t), 0)
			tk:SetSize(2, 8)
			tk:Show()
		end
		for k = n + 1, #ov.ticks do ov.ticks[k]:Hide() end
	end
	local p0 = Player.strip.p0 or 0
	ov.view:ClearAllPoints()
	ov.view:SetPoint("TOPLEFT", ov, "TOPLEFT", xOf(p0), 0)
	ov.view:SetPoint("BOTTOMRIGHT", ov, "BOTTOMLEFT", max(xOf(p0) + 2, xOf(p0 + PAGE)), 0)
	ov.head:ClearAllPoints()
	ov.head:SetPoint("TOP", ov, "TOPLEFT", xOf(P.t), 0)
	ov.head:SetPoint("BOTTOM", ov, "BOTTOMLEFT", xOf(P.t), 0)
end

function Player.DragSeek()
	if not P then return end
	local frame = Player.drag == "ov" and Player.ov or Player.strip
	local left = frame:GetLeft()
	if not left then return end
	local x = GetCursorPosition() / frame:GetEffectiveScale() - left
	x = max(0, min(W, x))
	local t
	if Player.drag == "ov" then
		local t0 = P.you:StartT()
		t = t0 + x / W * max(1, P.you:FullT() - t0)
	else
		t = (Player.strip.p0 or 0) + x / W * PAGE
	end
	Player.Seek(t)
end

function Player.DrawFeed()
	local fp = Player.feedPanel
	if not fp:IsShown() then return end
	local NR = ns.Narrate
	local shown = Player.Shown()
	local steps = NR.STEPS[NR.Variant(shown.s)]
	local ph = NR.Phase(shown)
	for i = 1, 4 do
		local cur = i == ph
		fp.steps[i]:SetText((cur and "|cffffd100> " or "|cff888888  ") .. i .. ". " .. steps[i][1] .. "|r")
	end
	fp.detail:SetText("|cffcccccc" .. steps[ph][2] .. "|r")
	if P.feedDirty then
		P.feedDirty = false
		fp.feed:SetText(table.concat(P.feed, "\n"))
	end
end

function Player.DrawGhostModel()
	local m = Player.ghostModel
	if not m then return end
	local other = Player.Other()
	if not (P.ghostModel and other) then m:Hide(); return end
	if not m.unitSet and m.SetUnit then m:SetUnit("player"); m.unitSet = true end
	m:Show()
	local UI = ns.UI
	if not UI:PlaceExtraModel(m, other.dist, other.face) then m:Hide(); return end
	local A = UI.ANIM
	local set = UI.animSet or UI:WeaponAnims()
	local anim = A.stand
	local s = other.s
	local oa = P.otherAnim
	if oa and (P.t > oa.untilT or P.t < oa.untilT - 2) then oa, P.otherAnim = nil, nil end
	if other.dir ~= 0 then anim = A.run
	elseif oa then anim = set[oa.kind] or A.stand
	elseif other.windingUp then anim = set.aim
	elseif other.dist <= s.meleeRange and other.meleeOn then anim = set.ready
	elseif other.autoShotOn and other.dist >= s.minRange then anim = set.readyRanged end
	if anim ~= m.anim and m.SetAnimation then
		m.anim = anim
		pcall(m.SetAnimation, m, anim)
	end
end

function Player.Draw()
	if not P or not Player.ctl then return end
	Player.DrawStrip()
	Player.DrawOverview()
	Player.DrawFeed()
	Player.DrawGhostModel()
	local endT = P.kind == "bot" and P.you:FullT() or P.you:EndT()
	local who = P.kind == "bot" and "|cffffd100Watching the bot|r" or ("|cffffd100Replay|r" .. (P.label and (" · " .. P.label) or ""))
	if P.ghostJob then who = who .. ("   |cff999999working out the ghost %d%%|r"):format(floor(P.ghostJob:Progress() * 100)) end
	Player.info:SetText(("%s   %s / %s"):format(who, fmtTime(P.t), fmtTime(endT)))
	if P.ghostJob then Player.btn.ghost:SetText(("Ghost %d%%"):format(floor(P.ghostJob:Progress() * 100))) end
end

return Player
