-- WeaveTrainer: simulation engine.
-- Pure Lua, no WoW API calls, so it can be tested outside the game.
-- The UI drives it with Step(dt), Press(action) and the input table, and
-- listens through the onEvent callback. Spells and items come from Data.lua.
--
-- Default rules follow WoWSims Forever (SV Weave preset) and the Forever
-- hunter wiki:
--   melee 5 yd, Auto Shot from 11.67 yd (boss), run 7 yd/s
--   Auto Shot windup 0.5 s / haste; moving restarts it; a held shot retries every 0.5 s
--   a melee swing restarts the Auto Shot timer; starting the windup stops melee attack
--   Raptor Strike: next swing, off the GCD; spell queue window 0.4 s
-- Scoring is wasted time (plus GCD use in the full rotation), not damage.

local _, ns = ...
ns = ns or {}

local Engine = {}
Engine.__index = Engine
ns.Engine = Engine

local max, min, floor, abs = math.max, math.min, math.floor, math.abs

Engine.DEFAULTS = {
	duration          = 60,       -- seconds; 0 = free mode (endless, until you end it)
	mode              = "weave",  -- "weave" or "rotation"
	rotationStyle     = "max",    -- "max" or "normal" (the guide's two weaves)
	encounter         = "dummy",  -- "dummy", "boss" or "moving"
	targetSize        = "boss",   -- "boss", "player" or "large"
	rangedSpeed       = 3.1,      -- Deep Jungle Rifle (the sim's preset)
	rangedHaste       = 15,       -- quiver
	meleeSpeed        = 3.8,      -- Arcanite Reaper
	windup            = 0.5,
	meleeResetsRanged = true,
	needStartAttack   = true,
	needAutoShot      = true,
	-- Weapon toggling: "manual" = melee attack and Auto Shot only change when you
	-- press them (macros / keys), like the game with auto-swap off (the guide's
	-- advice); "auto" = the game's Auto Attack/Auto Shot auto-swap: walking into
	-- melee range starts your melee attack, walking back into Auto Shot range turns
	-- Auto Shot on; "always" = both stay on (simplified, the old rule).
	weaponToggle      = "manual",
	autoSwapDelay     = 0,        -- s from crossing the range line to the swap (not confirmed)
	retryInterval     = 0.5,
	runSpeed          = 7.0,
	backpedal         = false,
	backpedalSpeed    = 4.5,
	turnTime          = 0.25,     -- seconds to turn around (mouse turn); 0 = instant
	sideIn            = "left",   -- standing sideways: "left" = left / strafe left goes in, "right" = it goes out
	kickSpeedBonus    = 30,
	kickSpeedTime     = 3,
	meleeRange        = 5,        -- set from targetSize
	minRange          = 11.67,    -- set from targetSize
	maxRange          = 35,
	spotSlack         = 1.0,
	startDist         = 13,
	rangedMin         = 280, rangedMax = 340,
	meleeMin          = 380, meleeMax  = 460,
	raptorBonus       = 70,
	raptorCD          = 6,
	useKick           = true,
	useMongoose       = true,
	mongooseProc      = 10,       -- Expose Prey: % per attack on a Marked target
	mongooseLitTime   = 10,
	markAlways        = false,    -- Hunter's Mark is kept on the boss for you (another hunter / raid)
	gcd               = 1.5,
	queueWindow       = 0.4,
	critChance        = 20,
	coachMargin       = 0.2,
	weaveTolerance    = 0.15,
	latency           = 0,        -- ms; the UI delays presses by this
	preMove           = true,     -- moving in the last `latency` ms of the windup doesn't stop the shot
	manaMax           = 4245,     -- the sim's SV weave character, raid buffed
	mp5               = 97,
	spiritRegen       = 24.5,     -- 6.25 + Spirit/8 per second, outside the five-second rule
}

-- Target sizes: melee range and where Auto Shot starts working.
-- The 8 yd minimum is between hitbox edges, so it grows with the target.
local SIZES = {
	player = { 5, 11 },
	boss   = { 5, 11.67 },
	large  = { 7, 13.67 },
}
function Engine.TargetRanges(size)
	local r = SIZES[size or "boss"] or SIZES.boss
	return r[1], r[2]
end

-- Tiny seeded random generator, so a run (and its ghost) can be repeated.
local function makeRng(seed)
	local x = (seed or 12345) % 2147483647
	if x <= 0 then x = x + 2147483646 end
	return function()
		x = (x * 16807) % 2147483647
		return (x - 1) / 2147483646
	end
end
Engine.MakeRng = makeRng

function Engine.New(settings, seed)
	local self = setmetatable({}, Engine)
	self.s = {}
	for k, v in pairs(Engine.DEFAULTS) do self.s[k] = v end
	if settings then
		for k, v in pairs(settings) do
			if Engine.DEFAULTS[k] ~= nil and type(v) == type(Engine.DEFAULTS[k]) then self.s[k] = v end
		end
	end
	local s = self.s
	s.meleeRange, s.minRange = Engine.TargetRanges(s.targetSize)
	if s.weaponToggle == "always" then s.needStartAttack, s.needAutoShot = false, false end
	self.data = ns.Data
	self.seed = seed or floor(((os and os.time and os.time()) or 1) % 100000)
	self.rng = makeRng(self.seed)
	self.input = { fwd = false, back = false }
	self:Reset()
	return self
end

function Engine:Emit(ev, ...)
	if self.onEvent then self.onEvent(ev, ...) end
end

-- Events for the replay: { t, kind, a, b, c, d, e } (see Playback.lua for each kind).
function Engine:Record(kind, a, b, c, d, e)
	local rec = self.rec
	if not rec then return end
	local ev = rec.events
	ev[#ev + 1] = { self.t, kind, a, b, c, d, e }
end

-- A snapshot of the state every 0.05 s, in columns of whole numbers (1/100 s,
-- 1/100 yd) so a recording stays small. Playback.lua reads them back.
local function q(x) return floor(x * 100 + 0.5) end
Engine.SAMPLE_COLS = { "t", "d", "rr", "mr", "gcd", "mana", "fl", "mv", "cue", "adv" }

function Engine:Sample()
	local rec = self.rec
	local c = rec.c
	local n = #c.t + 1
	c.t[n] = q(self.t)
	c.d[n] = q(self.dist)
	c.rr[n] = q(self.rr)
	c.mr[n] = q(self.mr)
	c.gcd[n] = q(self.gcdLeft)
	c.mana[n] = floor(self.mana + 0.5)
	c.fl[n] = (self.meleeOn and 1 or 0) + (self.autoShotOn and 2 or 0) + (self.blocked and 4 or 0)
		+ (self.windingUp and 8 or 0) + (self.raptorQueued and 16 or 0) + (self.moving and 32 or 0)
		+ (self.cycleMelee > 0 and 64 or 0)
	local strafe = self.strafe or 0
	c.mv[n] = (self.dir + 1) + 3 * (strafe + 1) + 9 * (self.side and 1 or 0) + 18 * floor(self.face * 100 + 0.5)
	c.cue[n] = (self.running and self:GetCue()) or ""
	c.adv[n] = (self.running and self:Advice()) or ""
	rec.nextSample = self.t + 0.05
	if rec.maxSpan and c.t[n] - c.t[1] > (rec.maxSpan + 60) * 100 then self:TrimRecording() end
end

-- Events that the replay needs to rebuild the state (cooldowns, buffs, casts...).
local STATE_KINDS = { cd = true, buff = true, aura = true, lit = true, speed = true, haste = true,
	raptor = true, cast = true, castend = true, shot = true }
local function stateKeys(e)
	local k = e[2]
	if k == "cd" then return "cd:" .. tostring(e[3]), e[5] and ("cdg:" .. tostring(e[5])) end
	if k == "buff" or k == "aura" then return k .. ":" .. tostring(e[3]) end
	if k == "castend" then return "cast" end
	return k
end
Engine.STATE_KINDS = STATE_KINDS

-- Free mode keeps only the last `maxSpan` seconds: older samples go, and the
-- state events before the cut fold into rec.base (the latest of each).
function Engine:TrimRecording()
	local rec = self.rec
	local c = rec.c
	local n = #c.t
	local cut = c.t[n] - rec.maxSpan * 100
	local k = 1
	while k < n and c.t[k] < cut do k = k + 1 end
	for _, name in ipairs(Engine.SAMPLE_COLS) do
		local old, new = c[name], {}
		for i = k, n do new[#new + 1] = old[i] end
		c[name] = new
	end
	local cutT = c.t[1] / 100
	local map = {}
	for _, e in ipairs(rec.base) do
		local a, b = stateKeys(e)
		map[a] = e
		if b then map[b] = e end
	end
	local keep = {}
	for _, e in ipairs(rec.events) do
		if e[1] < cutT then
			if STATE_KINDS[e[2]] then
				local a, b = stateKeys(e)
				map[a] = e
				if b then map[b] = e end
			end
		else
			keep[#keep + 1] = e
		end
	end
	local seen, base = {}, {}
	for _, e in pairs(map) do
		if not seen[e] then seen[e] = true; base[#base + 1] = e end
	end
	table.sort(base, function(x, y) return x[1] < y[1] end)
	rec.base, rec.events = base, keep
end

------------------------------------------------------------------------
-- state

function Engine:Reset()
	local s = self.s
	self.t = 0
	self.running, self.paused, self.finished = false, false, false
	self.dist = s.startDist
	self.moving, self.dir = false, 0
	self.moveStartAt = nil      -- when you started moving (the server sees it `latency` later)
	self.face = 0               -- 0 = facing the target, 0.5 = sideways, 1 = turned away
	self.side = false           -- turned sideways (turn keys)
	self.strafe = false         -- strafing: -1 in, 1 out (still facing the target)
	self.lockUntil = 0          -- knocked back: no control until then
	self.buffs = {}             -- on you: rapidfire, frenzy
	self.auras = {}             -- on the target: serpent, mark, immolation
	self.baseHaste = 1 + s.rangedHaste / 100
	self.shotSpeed, self.rr = nil, nil
	self:UpdateHaste()
	self.rr = self.windup
	self.dueAt = self.windup
	self.blocked, self.windingUp = false, false
	self.heldSince, self.retryAt = nil, nil
	self.mr = 0
	self.meleeOn = not s.needStartAttack
	self.autoShotOn = true
	self.raptorCD = 0
	self.raptorQueued = false
	self.mongooseLit = 0
	self.speedBuff = 0
	self.gcdLeft = 0
	self.readyAt, self.groupReadyAt = {}, {}
	self.casting = nil
	self.queued = nil
	self.pending = {}
	self.mana = s.manaMax
	self.lastSpend = -10
	self.cycleMelee = 0
	self.lastShot = nil
	self.timeline, self.nextEnc = {}, 1
	self.bossVel, self.bossMoveLeft, self.noMeleeUntil, self.noMeleeHit = 0, 0, -1, false
	self.st = {
		shots = 0, melee = 0, raptors = 0, kicks = 0, mongoose = 0, crits = 0, damage = 0,
		weaves = 0, clean = 0, skipped = 0, streak = 0, bestStreak = 0,
		reactIn = 0, reactOut = 0, extra = 0, meleeWait = 0, clip = 0,
		extraYards = 0, deadZone = 0, tripTime = 0, trips = 0,
		gcdBusy = 0, gcdIdle = 0, oom = 0, mechHits = 0, used = {},
		autoSwaps = 0,    -- switches auto-swap made for you
		toggleWait = 0,   -- s lost because melee attack / Auto Shot was off when it was needed
	}
	self.swapZone, self.swapTo, self.swapAt = nil, nil, nil
	if s.markAlways then self.auras.mark = { left = math.huge, always = true } end
	local cols = {}
	for _, name in ipairs(Engine.SAMPLE_COLS) do cols[name] = {} end
	-- Free mode keeps the last 10 minutes for the replay.
	self.rec = { version = 2, c = cols, events = {}, base = {}, nextSample = 0, maxSpan = s.duration == 0 and 600 or nil }
	self:NewCycle()
	self.summary = nil
end

function Engine:NewCycle()
	self.cy = { inStart = nil, swingAt = nil, outStart = nil, backAt = nil, yards = 0, waste = 0,
		mw = 0,                     -- melee wait this cycle
		mrAtStart = self.mr or 0,   -- swing timer left when the cycle began
		startDist = self.dist,      -- where you stood when the cycle began
		bossShift = 0,              -- yards the boss moved you / itself this cycle
		parts = { reactIn = 0, reactOut = 0, meleeWait = 0, extra = 0, clip = 0 }, -- waste by kind
	}
end

function Engine:Start()
	self:Reset()
	self.running = true
	self:BuildEncounter()
	local rec = self.rec
	rec.s, rec.seed, rec.timeline = {}, self.seed, self.timeline
	for k, v in pairs(self.s) do rec.s[k] = v end
	self:Sample()
	self:Emit("start")
end

function Engine:SetPaused(p)
	if self.running then self.paused = p and true or false end
end

function Engine:Rotation() return self.s.mode == "rotation" end

-- Haste from gear and buffs (Rapid Fire). The bow timer rescales when it changes.
function Engine:UpdateHaste()
	local h, mh = self.baseHaste or 1, 1
	for key, left in pairs(self.buffs) do
		local b = self.data and self.data.buffs[key]
		if left > 0 and b then
			if b.haste then h = h * (1 + b.haste) end
			if b.melee then mh = mh * (1 + b.melee) end
		end
	end
	local oldSpeed = self.shotSpeed
	if self.rec and self.running and (h ~= self.haste or mh ~= self.meleeHaste) then self:Record("haste", h, mh) end
	self.haste, self.meleeHaste = h, mh
	self.shotSpeed = self.s.rangedSpeed / h
	self.windup = self.s.windup / h
	if oldSpeed and self.rr and oldSpeed ~= self.shotSpeed then
		local f = self.shotSpeed / oldSpeed
		self.rr = self.rr * f
		self.dueAt = self.t + (self.dueAt - self.t) * f
	end
end

function Engine:Roll(lo, hi)
	local amt = floor(lo + self.rng() * (hi - lo) + 0.5)
	local crit = self.rng() * 100 < self.s.critChance
	if crit then amt = amt * 2; self.st.crits = self.st.crits + 1 end
	return amt, crit
end

function Engine:Speed(dir)
	local s = self.s
	local v = (dir > 0 and s.backpedal) and s.backpedalSpeed or s.runSpeed
	if self.speedBuff > 0 then v = v * (1 + s.kickSpeedBonus / 100) end
	return v
end

-- Run fn after `delay` seconds of drill time (used for latency).
function Engine:Later(delay, fn)
	if delay <= 0 then fn(); return end
	self.pending[#self.pending + 1] = { self.t + delay, fn }
end

-- Expose Prey: attacks on a Marked target can light Mongoose Bite.
-- (In the weaving-only drill the target counts as Marked.)
function Engine:ExposePrey()
	local s = self.s
	if s.useMongoose and self.auras.mark and self.rng() * 100 < s.mongooseProc then
		self.mongooseLit = s.mongooseLitTime
		self:Record("lit", s.mongooseLitTime)
	end
end

------------------------------------------------------------------------
-- encounters

-- How far ahead an encounter is planned: the drill, or 4 hours in free mode.
function Engine:Horizon()
	return self.s.duration > 0 and self.s.duration or 4 * 3600
end

function Engine:BuildEncounter()
	local s, tl, r = self.s, self.timeline, self.rng
	local horizon = self:Horizon()
	if s.encounter == "boss" then
		local t = 12 + r() * 6
		local kinds = { "breath", "buffet", "move" }
		local i = 0
		while t < horizon - 3 do
			i = i + 1
			local k = kinds[(i - 1) % 3 + 1]
			if k == "breath" then
				tl[#tl + 1] = { t - 2, "warn", "Flame Breath! Stay out of melee" }
				tl[#tl + 1] = { t, "nomelee", 3 }
			elseif k == "buffet" then
				tl[#tl + 1] = { t - 1.5, "warn", "Wing Buffet: knockback incoming" }
				tl[#tl + 1] = { t, "knockback", 8 }
			else
				local yd = (r() < 0.5 and -1 or 1) * (5 + r() * 4)
				tl[#tl + 1] = { t - 1, "warn", yd > 0 and "The boss backs off" or "The boss steps toward you" }
				tl[#tl + 1] = { t, "move", yd, 2 }
			end
			t = t + 15 + r() * 10
		end
	elseif s.encounter == "moving" then
		local t = 2
		while t < horizon do
			-- Half the time it stands still, otherwise it drifts up to 0.6 yd/s.
			tl[#tl + 1] = { t, "drift", r() < 0.5 and 0 or (r() * 2 - 1) * 0.6 }
			t = t + 3 + r() * 2
		end
	end
	table.sort(tl, function(a, b) return a[1] < b[1] end)
end

function Engine:EncounterTick(h)
	local s, tl = self.s, self.timeline
	while self.nextEnc <= #tl and tl[self.nextEnc][1] <= self.t do
		local e = tl[self.nextEnc]
		self.nextEnc = self.nextEnc + 1
		if e[2] == "warn" then
			self:Emit("warn", e[3])
			self:Record("warn", e[3])
		elseif e[2] == "nomelee" then
			self.noMeleeUntil, self.noMeleeHit = self.t + e[3], false
		elseif e[2] == "knockback" then
			if self.dist <= 15 then
				local before = self.dist
				self.dist = min(s.maxRange, self.dist + e[3])
				self.cy.bossShift = self.cy.bossShift + (self.dist - before)
				self.lockUntil = self.t + 0.6
				self:Emit("mech", "Knocked back!")
				self:Record("mech", "knockback")
			end
		elseif e[2] == "move" then
			self.bossVel, self.bossMoveLeft = e[3] / e[4], e[4]
		elseif e[2] == "drift" then
			self.bossVel, self.bossMoveLeft = e[3], 999
		end
	end
	if self.bossMoveLeft > 0 then
		self.bossMoveLeft = self.bossMoveLeft - h
		local before = self.dist
		self.dist = min(s.maxRange + 5, max(0.5, self.dist + self.bossVel * h))
		self.cy.bossShift = self.cy.bossShift + abs(self.dist - before)
		if s.encounter == "moving" and ((self.dist < 3 and self.bossVel < 0) or (self.dist > 25 and self.bossVel > 0)) then
			self.bossVel = -self.bossVel
		end
	end
	if self.t < self.noMeleeUntil and self.dist <= s.meleeRange and not self.noMeleeHit then
		self.noMeleeHit = true
		self.st.mechHits = self.st.mechHits + 1
		self:Emit("mech", "Hit by Flame Breath!")
		self:Record("mech", "breath")
	end
end

-- Seconds until melee is forbidden (0 while it is), or nil.
function Engine:NoMeleeSoon()
	if self.t < self.noMeleeUntil then return 0 end
	local tl = self.timeline
	for i = self.nextEnc, #tl do
		local e = tl[i]
		if e[1] - self.t > 2.5 then break end
		if e[2] == "nomelee" then return e[1] - self.t end
	end
end

------------------------------------------------------------------------
-- the clock

local SUB = 0.01
function Engine:Step(dt)
	if not self.running or self.paused then return end
	dt = min(dt, 0.25)
	while dt > 1e-9 and self.running do
		local h = min(SUB, dt)
		self:Tick(h)
		dt = dt - h
	end
end

function Engine:Waste(kind, secs)
	if secs <= 0 then return end
	self.st[kind] = self.st[kind] + secs
	self.cy.waste = self.cy.waste + secs
	local p = self.cy.parts
	if p[kind] then p[kind] = p[kind] + secs end
end

function Engine:Tick(h)
	local s, st, cy = self.s, self.st, self.cy
	self.t = self.t + h

	-- Delayed presses (latency).
	if #self.pending > 0 then
		local keep, due = {}, {}
		for _, p in ipairs(self.pending) do
			if p[1] <= self.t then due[#due + 1] = p[2] else keep[#keep + 1] = p end
		end
		self.pending = keep
		for _, fn in ipairs(due) do fn() end
	end

	-- Movement and facing. Walking out the "turn and run" way means turning
	-- away first, and you must face the target again before shooting or swinging.
	-- Sideways: which way is in depends on how you stand (sideIn).
	--   Turn keys: you turn a quarter, run at full speed, and must turn back
	--   to face the target before you can shoot or swing.
	--   Strafe keys: no turning at all. You keep the target in front of you
	--   and move in or out at full speed, still able to shoot and swing.
	local dir, side, strafe = 0, false, false
	if self.t >= self.lockUntil then
		local inp = self.input
		if inp.fwd and not inp.back then dir = -1
		elseif inp.back and not inp.fwd then dir = 1
		else
			local leftIn = s.sideIn ~= "right"
			local SL, SR = inp.strafeleft, inp.straferight
			local TL, TR = inp.turnleft, inp.turnright
			if SL and not SR then dir, strafe = leftIn and -1 or 1, true
			elseif SR and not SL then dir, strafe = leftIn and 1 or -1, true
			elseif TL and not TR then dir, side = leftIn and -1 or 1, true
			elseif TR and not TL then dir, side = leftIn and 1 or -1, true end
		end
	end
	local wantFace = side and 0.5 or ((dir > 0 and not s.backpedal and not strafe) and 1 or 0)
	if self.face ~= wantFace then
		local step = s.turnTime > 0 and h / s.turnTime or 1
		if wantFace > self.face then self.face = min(wantFace, self.face + step) else self.face = max(wantFace, self.face - step) end
	end
	local canMove
	if side then canMove = self.face == 0.5
	elseif strafe then canMove = self.face == 0
	else canMove = (dir < 0 and self.face == 0) or (dir > 0 and (s.backpedal or self.face == 1)) end
	self.side = side
	self.strafe = strafe and canMove and dir or false -- -1 strafing in, 1 strafing out
	local before = self.dist
	if canMove then
		local v = (side or strafe) and self:Speed(-1) or self:Speed(dir) -- sideways runs at full speed
		self.dist = min(s.maxRange + 5, max(0.5, self.dist + dir * v * h))
	end
	cy.yards = cy.yards + abs(self.dist - before)
	self.dir = canMove and dir or 0
	local wasMoving = self.moving
	self.moving = dir ~= 0
	if self.moving and not wasMoving then self.moveStartAt = self.t end
	if not self.moving then self.moveStartAt = nil end

	if self.dir < 0 and not cy.inStart and self.cycleMelee == 0 then cy.inStart = self.t end
	if self.dir > 0 and cy.swingAt and not cy.outStart then cy.outStart = self.t end

	self:EncounterTick(h)

	local d = self.dist
	if d > s.meleeRange and d < s.minRange then st.deadZone = st.deadZone + h end

	-- Standing still after the swing (walking further in counts as extra steps instead).
	if cy.swingAt and not cy.outStart and d < s.minRange and dir == 0 and not self.casting
		and not (self:Rotation() and self:GetCue() == "FINISH") then
		self:Waste("reactOut", h)
	end
	if cy.swingAt and not cy.backAt and d >= s.minRange then
		cy.backAt = self.t
		if cy.inStart then st.tripTime = st.tripTime + (self.t - cy.inStart); st.trips = st.trips + 1 end
	end

	-- Casting: moving interrupts it.
	if self.casting then
		local c = self.casting
		if self.moving then
			self.casting = nil
			self:Record("castend", c.id, "interrupted")
			self:Record("error", "Interrupted")
			self:Emit("error", "Interrupted")
		elseif self.t >= c.endAt then
			self.casting = nil
			self:Record("castend", c.id, "done")
			self:Finish_Cast(c.id, c.point)
		end
	end

	-- Auto-swap (the game's Auto Attack/Auto Shot option).
	if s.weaponToggle == "auto" then self:AutoSwap(d) end

	-- Auto Shot.
	local facing = self.face == 0
	local canShoot = self.autoShotOn and not self:ServerMoving() and facing and d >= s.minRange and d <= s.maxRange
	if self.rr > self.windup then
		self.rr = self.rr - h
		self.blocked, self.windingUp = false, false
	elseif not canShoot then
		self.blocked, self.windingUp = true, false
		self.rr = self.windup
		self.heldSince = self.heldSince or self.t
	else
		if self.heldSince then
			local ri = s.retryInterval
			if ri > 0 then
				self.retryAt = self.heldSince + math.ceil((self.t - self.heldSince) / ri - 1e-9) * ri
			end
			self.heldSince = nil
		end
		if self.retryAt and self.t < self.retryAt then
			self.blocked = true
		else
			self.retryAt = nil
			self.blocked = false
			if not self.windingUp then
				self.windingUp = true
				if s.needStartAttack then self.meleeOn = false end
			end
			self.rr = self.rr - h
			if self.rr <= 0 then self:FireShot() end
		end
	end

	-- Melee swing.
	if self.mr > 0 then self.mr = max(0, self.mr - h) end
	if self.mr <= 0 and d <= s.meleeRange and self.meleeOn and facing then self:Swing() end
	-- Time lost to a weapon that wasn't switched on: in melee with the swing
	-- ready but the attack off, or at range ready to shoot but Auto Shot off.
	if facing and not self.moving and not self.casting then
		if d <= s.meleeRange and self.mr <= 0 and not self.meleeOn then
			self.st.toggleWait = self.st.toggleWait + h
		elseif d >= s.minRange and d <= s.maxRange and not self.autoShotOn and self.rr <= self.windup then
			self.st.toggleWait = self.st.toggleWait + h
		end
	end
	if not self.cy.swingAt and d <= s.meleeRange then
		self:Waste("meleeWait", h)
		self.cy.mw = self.cy.mw + h
	end

	-- Timers.
	self.raptorCD = max(0, self.raptorCD - h)
	self.mongooseLit = max(0, self.mongooseLit - h)
	self.speedBuff = max(0, self.speedBuff - h)
	local hadGcd = self.gcdLeft > 0
	self.gcdLeft = max(0, self.gcdLeft - h)
	local hasteChanged = false
	for k, left in pairs(self.buffs) do
		if left > 0 then
			self.buffs[k] = left - h
			if self.buffs[k] <= 0 then hasteChanged = true end
		end
	end
	if hasteChanged then self:UpdateHaste() end
	self:AuraTick(h)
	if hadGcd and self.gcdLeft <= 0 and self.queued then
		local q = self.queued
		self.queued = nil
		self:Press(q)
	end

	-- Mana (full rotation only).
	if self:Rotation() then
		self.mana = min(s.manaMax, self.mana + self:Regen() * h)
		self:RotationTick(h)
	end

	if self.running and self.t >= self.rec.nextSample - 1e-9 then self:Sample() end

	if s.duration > 0 and self.t >= s.duration then self:Finish() end
end

function Engine:Regen()
	local s = self.s
	local r = s.mp5 / 5
	if self.t - self.lastSpend >= 5 then r = r + s.spiritRegen end
	return r
end

------------------------------------------------------------------------
-- weave cycles

function Engine:CloseCycle()
	local s, st, cy = self.s, self.st, self.cy
	if not self.lastShot then return end
	if cy.swingAt then
		st.weaves = st.weaves + 1
		if cy.inStart then self:Waste("reactIn", cy.inStart - self.lastShot) end
		-- If the swing timer wasn't going to be ready by the time you could
		-- arrive, that part of the wait isn't your fault.
		local idealIn = max(0, min(cy.startDist, self:Spot()) - s.meleeRange) / s.runSpeed
		local unavoidable = max(0, cy.mrAtStart - idealIn)
		local credit = min(unavoidable, cy.mw)
		if credit > 0 then
			st.meleeWait = st.meleeWait - credit
			cy.waste = cy.waste - credit
			cy.parts.meleeWait = cy.parts.meleeWait - credit
			unavoidable = unavoidable - credit
		end
		if unavoidable > 0 and cy.inStart then
			-- Waiting at range for the swing timer is fine too.
			local c2 = min(unavoidable, cy.inStart - self.lastShot)
			st.reactIn = st.reactIn - c2
			cy.waste = cy.waste - c2
			cy.parts.reactIn = cy.parts.reactIn - c2
		end
		local ideal = 2 * max(0, self:Spot() - s.meleeRange) + cy.bossShift
		local extraYd = max(0, cy.yards - ideal)
		st.extraYards = st.extraYards + extraYd
		self:Waste("extra", extraYd / s.runSpeed)
		if cy.waste <= s.weaveTolerance then
			st.clean = st.clean + 1
			st.streak = st.streak + 1
			st.bestStreak = max(st.bestStreak, st.streak)
		else
			st.streak = 0
		end
		self:RecordCycle("weave", extraYd)
		return cy.waste
	elseif cy.yards > 0.5 + cy.bossShift then
		local yd = cy.yards - cy.bossShift
		st.extraYards = st.extraYards + yd
		self:Waste("extra", yd / s.runSpeed)
		st.streak = 0
		self:RecordCycle("wander", yd)
	elseif not (self:Rotation() and s.rotationStyle == "normal") and not self.noMeleeWas then
		-- No weave this cycle (waiting for Aimed Shot in the Normal weave is
		-- part of that plan, and so is staying out for a boss mechanic).
		st.skipped = st.skipped + 1
		st.streak = 0
		self:RecordCycle("skip", 0)
	end
end

-- One weave cycle for the replay: { t, "weave", waste, startT, parts }.
-- parts: kind ("weave"; "wander": walked without swinging; "skip"), the waste
-- by kind, extra yards, the walk-in delay after the shot, and when you swung
-- and started walking out (nil if you didn't).
function Engine:RecordCycle(kind, extraYd)
	local cy = self.cy
	local function r(x) return x and floor(x * 1000 + 0.5) / 1000 end
	local p = cy.parts
	local parts = {
		kind = kind, reactIn = r(p.reactIn), reactOut = r(p.reactOut), meleeWait = r(p.meleeWait),
		extra = r(p.extra), clip = r(p.clip), extraYd = r(extraYd),
		inDelay = cy.inStart and r(cy.inStart - self.lastShot), swingAt = r(cy.swingAt), outAt = r(cy.outStart),
	}
	self:Record("weave", r(cy.waste), r(self.lastShot), parts)
end

function Engine:FireShot()
	local s, st = self.s, self.st
	local firedAt = self.t + self.rr
	local delay = firedAt - self.dueAt
	if delay > 1e-6 then self:Waste("clip", delay) end
	local cycleWaste = self:CloseCycle()
	self.noMeleeWas = self:NoMeleeSoon() ~= nil
	local amt, crit = self:Roll(s.rangedMin, s.rangedMax)
	st.shots = st.shots + 1
	st.damage = st.damage + amt
	self.cycleMelee = 0
	self.lastShot = firedAt
	self:NewCycle()
	self.rr = self.shotSpeed + self.rr
	self.dueAt = firedAt + self.shotSpeed
	self:ExposePrey()
	self:Record("shot", delay, cycleWaste, st.streak, amt, crit)
	self:Emit("shot", amt, crit, delay, cycleWaste, st.streak)
end

function Engine:Swing()
	local s, st = self.s, self.st
	local amt, crit = self:Roll(s.meleeMin, s.meleeMax)
	local raptor = false
	if self.raptorQueued then
		local a = self.data and self.data.abilities.raptor
		local cost = (self:Rotation() and a and a.mana) or 0
		if self.mana >= cost then
			raptor = true
			self.mana = self.mana - cost
			if cost > 0 then self.lastSpend = self.t end
			amt = amt + s.raptorBonus * (crit and 2 or 1)
			self.raptorCD = s.raptorCD
			st.raptors = st.raptors + 1
		end
		self.raptorQueued = false
	end
	st.melee = st.melee + 1
	st.damage = st.damage + amt
	self.cycleMelee = self.cycleMelee + 1
	if not self.cy.swingAt then self.cy.swingAt = self.t end
	self.mr = s.meleeSpeed / (self.meleeHaste or 1)
	if s.meleeResetsRanged then
		self.rr = self.shotSpeed
		self.dueAt = self.t + self.shotSpeed
	end
	self:ExposePrey()
	self:Record(raptor and "raptor" or "swing", amt, crit)
	self:Emit("melee", amt, crit, raptor)
end

------------------------------------------------------------------------
-- pressing things

function Engine:Error(msg)
	if self.quiet then
		self.lastError = self.lastError or msg
		return false
	end
	self:Record("error", msg)
	self:Emit("error", msg)
	return false
end

function Engine:StartAttack()
	if not self.meleeOn then
		self.meleeOn = true
		self:Emit("attack", true)
	end
	if self.s.needAutoShot and self.autoShotOn then
		self.autoShotOn = false
		self:Emit("autoshot", false)
	end
end

-- Auto-swap: crossing into melee range starts the melee attack; crossing back
-- into Auto Shot range turns Auto Shot on (which turns the melee attack off).
function Engine:AutoSwap(d)
	local s = self.s
	local zone = d <= s.meleeRange and "melee" or (d >= s.minRange and d <= s.maxRange) and "ranged" or "none"
	if zone ~= self.swapZone then
		self.swapZone = zone
		if zone ~= "none" then self.swapTo, self.swapAt = zone, self.t + s.autoSwapDelay
		else self.swapTo = nil end
	end
	if not self.swapTo or self.t < self.swapAt - 1e-9 then return end
	local to = self.swapTo
	self.swapTo = nil
	if to == "melee" and not self.meleeOn then
		self:StartAttack()
		self.st.autoSwaps = self.st.autoSwaps + 1
		self:Record("swap", "melee")
		self:Emit("autoswap", "melee")
	elseif to == "ranged" and not self.autoShotOn then
		self.autoShotOn = true
		if s.needStartAttack and self.meleeOn then self.meleeOn = false; self:Emit("attack", false) end
		self.st.autoSwaps = self.st.autoSwaps + 1
		self:Emit("autoshot", true)
		self:Record("swap", "ranged")
		self:Emit("autoswap", "ranged")
	end
end

function Engine:CooldownLeft(id)
	if id == "raptor" then return self.raptorCD end
	local a = self.data and self.data.abilities[id]
	local left = max(0, (self.readyAt[id] or 0) - self.t)
	if a and a.cdGroup then left = max(left, (self.groupReadyAt[a.cdGroup] or 0) - self.t) end
	return left
end

-- Is the ability part of this drill?
function Engine:Available(a, id)
	local s = self.s
	if id == "kick" then return s.useKick end
	if id == "mongoose" then return s.useMongoose end
	if id == "mark" then return not s.markAlways end -- weaving too: Expose Prey needs a Marked target
	return a.weave or self:Rotation()
end

-- Why `id` can't be used right now (nil = it can).
function Engine:Blocker(id, ignoreGcd, ignoreMana)
	local s = self.s
	local a = self.data and self.data.abilities[id]
	if not a then return "unknown" end
	if not self:Available(a, id) then return a.name .. " isn't part of this drill (Settings > Drill > Mode)" end
	if self.casting then return "Another action is in progress" end
	if a.needTarget == false then return nil end
	if self:CooldownLeft(id) > 0 then return (a.item and "Item" or a.name) .. " is not ready yet" end
	if a.gcd and self.gcdLeft > 0 and not ignoreGcd then return "Ability is not ready yet" end
	if a.needs == "lit" and self.mongooseLit <= 0 then return a.name .. " can't be used right now" end
	if a.range == "melee" then
		if self.dist > s.meleeRange then return "Out of range" end
		if self.face > 0 then return "You are facing the wrong way" end
	elseif a.range == "ranged" then
		if self.dist < s.minRange then return "Target too close" end
		if self.dist > s.maxRange then return "Out of range" end
		if self.face > 0 then return "Target needs to be in front of you" end
	elseif a.range == "thrown" then
		if self.dist > (a.maxRange or 30) then return "Out of range" end
	end
	if self:Rotation() and (a.mana or 0) > self.mana and not ignoreMana then return "Not enough mana" end
	if (a.cast or 0) > 0 and self.moving then return "Can't do that while moving" end
	return nil
end

-- The boss's hitbox radius: melee range is both reaches + 4/3 yd, yours is 1.5.
function Engine:BossReach()
	return max(0.5, self.s.meleeRange - 1.5 - 4 / 3)
end

-- target (for ground-targeted throws): { kind = "player" } = at your feet,
-- { kind = "ground", dist = yards from the boss } = a spot on the lane.
-- Without a target a ground throw returns "needtarget" and the UI asks where.
function Engine:Press(what, target)
	if not self.running or self.paused then return false end
	local s = self.s
	if what == "raptor" then
		if self.raptorQueued then self:StartAttack(); return true end
		if self.raptorCD > 0 then return self:Error("Raptor Strike is not ready yet") end
		if self:Rotation() and self.mana < (self.data.abilities.raptor.mana or 0) then
			return self:Error("Not enough mana")
		end
		self.raptorQueued = true
		self:StartAttack()
		self:Record("queue")
		self:Emit("queue")
		return true
	elseif what == "startattack" then
		self:StartAttack()
		return true
	elseif what == "attack" then
		-- The Attack spell: toggles your melee auto attack, like the game.
		if self.meleeOn then
			self.meleeOn = false
			self.raptorQueued = false
			self:Emit("attack", false)
		else
			self:StartAttack()
		end
		return true
	elseif what == "stopattack" then
		if self.meleeOn then self.meleeOn = false; self:Emit("attack", false) end
		self.raptorQueued = false
		return true
	elseif what == "autoshot" or what == "autoshot!" then
		if self.autoShotOn then
			if what == "autoshot!" then return true end
			self.autoShotOn = false
			self:Emit("autoshot", false)
			return true
		end
		if self.dist < s.minRange then return self:Error("Target too close") end
		if self.dist > s.maxRange then return self:Error("Out of range") end
		self.autoShotOn = true
		if s.needStartAttack and self.meleeOn then self.meleeOn = false; self:Emit("attack", false) end
		self:Emit("autoshot", true)
		return true
	end

	local a = self.data and self.data.abilities[what]
	if not a then return false end
	-- Spell queue: a GCD ability pressed in the last 0.4 s of the GCD goes off right after.
	if a.gcd and self.gcdLeft > 0 and self.gcdLeft <= s.queueWindow and not self:Blocker(what, true) then
		self.queued = what
		return true
	end
	local why = self:Blocker(what)
	if why then return self:Error(why) end
	local point
	if a.ground then
		if not target then return "needtarget" end
		point = target.kind == "player" and self.dist or target.dist
		if not point then return self:Error("Invalid target") end
		if abs(self.dist - point) > (a.maxRange or 30) then return self:Error("Out of range") end
	end
	if a.gcd then self.gcdLeft = s.gcd end
	if (a.cast or 0) > 0 then
		local dur = a.cast / (a.hasted and self.haste or 1)
		self.casting = { id = what, endAt = self.t + dur, start = self.t, dur = dur, point = point }
		self:Record("cast", what, dur)
		self:Emit("cast", what, dur)
		return true
	end
	self:Finish_Cast(what, point)
	return true
end

function Engine:StartCooldown(id, a)
	if (a.cd or 0) > 0 then self.readyAt[id] = self.t + a.cd end
	if a.cdGroup then self.groupReadyAt[a.cdGroup] = self.t + (a.groupCd or a.cd or 0) end
	if (a.cd or 0) > 0 or a.cdGroup then
		self:Record("cd", id, self.readyAt[id], a.cdGroup, a.cdGroup and self.groupReadyAt[a.cdGroup])
	end
end

-- The ability goes off (instantly, or when its cast finishes).
function Engine:Finish_Cast(id, point)
	local s, st = self.s, self.st
	local a = self.data.abilities[id]
	if self:Rotation() and (a.mana or 0) > 0 then
		if self.mana < a.mana then self:Record("error", "Not enough mana"); self:Emit("error", "Not enough mana"); return end
		self.mana = self.mana - a.mana
		self.lastSpend = self.t
	end
	self:StartCooldown(id, a)
	st.used[id] = (st.used[id] or 0) + 1
	local amt, crit
	local dmg = a.dmg
	-- A ground throw only hurts the boss if its circle reaches the boss's hitbox.
	if a.ground and point and point > (a.radius or 5) + self:BossReach() then
		dmg = nil
		self:Emit("miss", id, point)
	end
	if dmg then
		if dmg.weapon then
			amt, crit = self:Roll(s.meleeMin * dmg.weapon, s.meleeMax * dmg.weapon)
			amt = amt + (dmg.bonus or 0)
		elseif dmg.ranged then
			amt, crit = self:Roll(s.rangedMin * dmg.ranged, s.rangedMax * dmg.ranged)
			amt = amt + (dmg.bonus or 0)
		else
			amt, crit = self:Roll(dmg[1], dmg[2])
		end
		st.damage = st.damage + amt
	end
	-- Expose Prey: any melee or ranged attack on a Marked target (swings and Auto
	-- Shots roll it in Swing / FireShot), Serpent Sting included; not traps or Mark.
	if (a.range == "melee" and dmg) or a.range == "ranged" then self:ExposePrey() end
	if a.aura then
		local au = a.aura
		self.auras[au.key] = { left = au.dur, every = au.tick, next = au.tick, dmg = au.tickDmg }
		self:Record("aura", au.key, au.dur)
	end
	if a.buff then
		self.buffs[a.buff] = self.data.buffs[a.buff].dur
		self:Record("buff", a.buff, self.buffs[a.buff])
		self:UpdateHaste()
	end
	if a.restore then
		local got = floor(a.restore[1] + self.rng() * (a.restore[2] - a.restore[1]) + 0.5)
		self.mana = min(s.manaMax, self.mana + got)
		amt = got
	end
	if id == "kick" then
		st.kicks = st.kicks + 1
		self.speedBuff = s.kickSpeedTime
		self:Record("speed", s.kickSpeedTime)
	elseif id == "mongoose" then
		st.mongoose = st.mongoose + 1
		self.mongooseLit = 0
		self:Record("lit", 0)
	end
	self:Record(a.item and "item" or "spell", id, amt, crit)
	self:Emit("ability", id, amt, crit)
end

function Engine:AuraTick(h)
	for key, au in pairs(self.auras) do
		au.left = au.left - h
		if au.every then
			au.next = au.next - h
			if au.next <= 0 and au.left > -1e-6 then
				au.next = au.next + au.every
				if au.dmg then
					self.st.damage = self.st.damage + au.dmg
					self:Emit("tick", key, au.dmg)
				end
			end
		end
		if au.left <= 0 then self.auras[key] = nil end
	end
end

------------------------------------------------------------------------
-- the full rotation: what to press next, and how well you use the GCD

function Engine:Can(id, ignoreMana)
	return self:Blocker(id, true, ignoreMana) == nil
end

-- Mana missing, counting 5 s of regeneration (how the sim decides on potions).
function Engine:ManaRoom()
	return self.s.manaMax - self.mana - 5 * (self.s.mp5 / 5)
end

-- The guide's priority lists (WoWSims Forever default.apl / normal_weave.apl).
function Engine:Advice(ignoreMana)
	if not self:Rotation() or not self.data then return nil end
	local s, d = self.s, self.dist
	local A = self.data.abilities
	local function can(id) return self:Can(id, ignoreMana) end
	local normal = s.rotationStyle == "normal"
	local inMelee, atRange = d <= s.meleeRange, d >= s.minRange

	-- "Autocast other cooldowns": Max weave only after 5 s and away from melee.
	if normal or (self.t >= 5 and d > s.meleeRange) then
		if (self.buffs.frenzy or 0) <= 0 and can("frenzy") then return "frenzy" end
		if can("sapper") then return "sapper" end
		-- Explosives with a cast go out while a GCD is running.
		if self.gcdLeft >= 1 and can("ezthro") then return "ezthro" end
		if self.gcdLeft >= 1 and can("dynamite") then return "dynamite" end
		local room = self:ManaRoom()
		if room >= A.manapot.restore[2] and can("manapot") then return "manapot" end
		if room >= A.rune.restore[2] and can("rune") then return "rune" end
	end
	if not normal and atRange and self.t >= 5 and can("rapidfire") then return "rapidfire" end
	if not self.auras.mark and can("mark") then return "mark" end
	if normal and atRange then
		if can("aimed") then return "aimed" end
		if not self.auras.serpent and can("serpent") then return "serpent" end
		if can("arcane") and self:CooldownLeft("aimed") > 0.5 then return "arcane" end
	end
	if inMelee then
		if s.useKick and can("kick") then return "kick" end
		if s.useMongoose and can("mongoose") then return "mongoose" end
		if can("immolation") then return "immolation" end
		if can("wingclip") and not self:MeleeSoon() then return "wingclip" end
		return nil
	end
	if not normal and atRange then
		if not self.auras.serpent and can("serpent") then return "serpent" end
		if can("arcane") then return "arcane" end
		if can("multi") then return "multi" end
	end
	return nil
end

-- A melee cooldown coming up within 1.5 s (Wing Clip waits for it; Normal weave stays for it).
function Engine:MeleeSoon()
	local s = self.s
	if (not s.useKick or self:CooldownLeft("kick") <= 1.5) and self:CooldownLeft("immolation") <= 1.5 then return true end
	if s.useMongoose and self.mongooseLit > 0 and self:CooldownLeft("mongoose") <= 1.5 then return true end
	return false
end

function Engine:RotationTick(h)
	local st = self.st
	if self.gcdLeft > 0 or self.casting then
		st.gcdBusy = st.gcdBusy + h
		return
	end
	local adv = self:Advice()
	local a = adv and self.data.abilities[adv]
	if a and a.gcd then
		st.gcdIdle = st.gcdIdle + h
	elseif not adv then
		local want = self:Advice(true)
		local w = want and self.data.abilities[want]
		if w and w.gcd and (w.mana or 0) > self.mana then st.oom = st.oom + h end
	end
end

------------------------------------------------------------------------
-- coach

function Engine:Zone()
	local s, d = self.s, self.dist
	if d <= s.meleeRange then return "MELEE"
	elseif d < s.minRange then return "DEAD"
	elseif d < s.minRange + 1.5 then return "WEAVE"
	elseif d <= s.maxRange then return "RANGE" end
	return "FAR"
end

-- Pre-movement (after Appel Swings Forever): your movement reaches the server
-- `latency` ms after you press the key, so moving in the last `latency` ms of
-- the windup still lets the shot go off.
function Engine:PreMoveWindow()
	if not self.s.preMove then return 0 end
	return (self.s.latency or 0) / 1000
end

-- Moving as far as Auto Shot is concerned.
function Engine:ServerMoving()
	if not self.moving then return false end
	local w = self:PreMoveWindow()
	return w <= 0 or not self.moveStartAt or self.t - self.moveStartAt >= w - 1e-9
end

function Engine:Spot() return self.s.minRange + self.s.spotSlack end

function Engine:Ready(what)
	local s = self.s
	if not self.running then return false end
	if what == "autoshot" then
		return not self.autoShotOn and self.dist >= s.minRange and self.dist <= s.maxRange
	end
	if what == "raptor" then
		return self.dist <= s.meleeRange and ((self.raptorCD <= 0 and not self.raptorQueued) or not self.meleeOn)
	end
	if what == "attack" then
		return not self.meleeOn and self.dist <= s.meleeRange
	end
	if not (self.data and self.data.abilities[what]) then return false end
	if what == "mark" and self.auras.mark and self.auras.mark.left > 10 then return false end
	return self:Blocker(what) == nil
end

-- What the coach tells you to do right now:
--   IN, HIT, ATTACK, FINISH (use the melee GCD that's coming up first), OUT,
--   STOP, AUTO, SHOOT (stand still), WAIT, STAYOUT, FAR
function Engine:GetCue()
	if not self.running then return nil end
	local s, d = self.s, self.dist
	local swung = self.cycleMelee > 0
	local spot = self:Spot()
	if d > s.maxRange then return "FAR" end
	if self:NoMeleeSoon() then
		if d < s.minRange then return "OUT" end
		return self.autoShotOn and "STAYOUT" or "AUTO"
	end
	if d >= s.minRange then
		if not self.autoShotOn then return "AUTO" end
		if swung then
			if self.dir > 0 and d >= spot then return "STOP" end
			if self.rr <= self.windup then return "SHOOT" end
			-- Right at the edge with a moving boss: step back to the spot before the windup.
			if d < spot - 0.4 and s.encounter ~= "dummy" and self.rr - self.windup > 0.4 then return "BACK" end
			return "WAIT"
		end
		if self.rr <= self.windup then return "SHOOT" end
		if self.casting then return "WAIT" end
		if self:Rotation() and s.rotationStyle == "normal" then
			-- Normal weave: only go in when Aimed and Arcane are both > 1.5 s away.
			if self:CooldownLeft("aimed") <= 1.5 or self:CooldownLeft("arcane") <= 1.5 then return "WAIT" end
		end
		local tIn = max(0, d - (s.meleeRange - 0.3)) / s.runSpeed
		local wait = max(0, self.mr - tIn)
		if s.meleeResetsRanged then
			if tIn + wait + s.coachMargin <= self.rr - self.windup then return "IN" end
		else
			local tOut = (spot - (s.meleeRange - 0.3)) / self:Speed(1) + (s.backpedal and 0 or 2 * s.turnTime)
			if tIn + wait + tOut + s.coachMargin <= self.rr - self.windup then return "IN" end
		end
		-- Too far back (the boss moved, or you overshot): close in to the spot.
		if d > spot + 0.5 then return "CLOSER" end
		return "WAIT"
	end
	if not swung then
		if d > s.meleeRange then return "IN" end
		return self.meleeOn and "HIT" or "ATTACK"
	end
	-- After the swing. Max weave: wait for a GCD / Strider Kick that's
	-- 0.4 s or less away. Normal weave: stay while a melee cooldown is near.
	if self:Rotation() and d <= s.meleeRange then
		if s.rotationStyle == "normal" then
			if self:MeleeSoon() then return "FINISH" end
		else
			-- Max weave: use a melee GCD that's ready (or 0.4 s or less away), then go.
			local adv = self:Advice()
			if adv and self.data.abilities[adv].gcd and self.gcdLeft <= s.queueWindow then return "FINISH" end
			if s.useKick and self:CooldownLeft("kick") <= s.queueWindow and self.gcdLeft <= s.queueWindow then return "FINISH" end
		end
	end
	return "OUT"
end

------------------------------------------------------------------------
-- the end

function Engine:WasteTotal()
	local st = self.st
	return st.reactIn + st.reactOut + st.extra + st.meleeWait + st.clip
end

function Engine:Finish()
	if not self.running then return end
	self.running, self.finished = false, true
	local s, st = self.s, self.st
	if self.t > self.dueAt then self:Waste("clip", self.t - self.dueAt) end
	self:Sample()
	local el = max(self.t, 0.001)
	local waste = self:WasteTotal()
	-- Weaving: wasted time per Auto Shot cycle (~1 s/cycle is what the
	-- Forever hunter wiki calls "clean" for a real player -> C here):
	--   <= 0.125 s S, <= 0.375 A, <= 0.75 B, <= 1.25 C, more D
	-- Skipped weaves -4 points each, mechanic hits -5 each.
	local cycles = max(1, st.weaves + st.skipped)
	local weaveScore = max(0, 100 - 40 * waste / cycles - 4 * st.skipped - 5 * st.mechHits)
	local rotationScore
	if self:Rotation() then
		local busy, idle = st.gcdBusy, st.gcdIdle
		rotationScore = floor(100 * busy / max(0.001, busy + idle) + 0.5)
		rotationScore = max(0, min(100, rotationScore))
	end
	local score = rotationScore and floor(0.6 * weaveScore + 0.4 * rotationScore + 0.5) or floor(weaveScore + 0.5)
	local grade = score >= 95 and "S" or score >= 85 and "A" or score >= 70 and "B" or score >= 50 and "C" or "D"
	local spot = self:Spot()
	self.summary = {
		elapsed = el, waste = waste, wastePerWeave = st.weaves > 0 and waste / st.weaves or 0,
		reactIn = st.reactIn, reactOut = st.reactOut, extra = st.extra, extraYards = st.extraYards,
		meleeWait = st.meleeWait, clip = st.clip,
		weaves = st.weaves, clean = st.clean, skipped = st.skipped, bestStreak = st.bestStreak,
		shots = st.shots, melee = st.melee, raptors = st.raptors, kicks = st.kicks, mongoose = st.mongoose,
		deadZone = st.deadZone, mechHits = st.mechHits,
		rotationScore = rotationScore, gcdIdle = st.gcdIdle, oom = st.oom, used = st.used,
		weaveScore = floor(weaveScore + 0.5), score = score, grade = grade,
		avgTrip = st.trips > 0 and st.tripTime / st.trips or 0,
		idealTrip = 2 * (spot - s.meleeRange) / s.runSpeed + (s.backpedal and 0 or 2 * s.turnTime),
		mode = s.mode,
		weaponToggle = s.weaponToggle, autoSwaps = st.autoSwaps, toggleWait = st.toggleWait,
	}
	self.rec.duration = el
	self.rec.settings = { meleeRange = s.meleeRange, minRange = s.minRange, spot = spot }
	self.rec.summary = self.summary
	self:Emit("finish", self.summary)
end

function Engine:Upcoming(window)
	local shots, melee = {}, {}
	local t = self.rr
	while t <= window do shots[#shots + 1] = t; t = t + self.shotSpeed end
	t = self.mr
	local ms = self.s.meleeSpeed / (self.meleeHaste or 1)
	while t <= window do melee[#melee + 1] = t; t = t + ms end
	return shots, melee
end

------------------------------------------------------------------------
-- a perfect player: the replay ghost (and the tests)

function Engine:BotStep()
	local s, d = self.s, self.dist
	local cue = self:GetCue()
	local inp = self.input
	inp.fwd = cue == "IN" or cue == "FAR" or cue == "CLOSER" or ((cue == "HIT" or cue == "ATTACK") and d > s.meleeRange - 0.2)
	inp.back = cue == "OUT" or cue == "BACK" or (cue == "STAYOUT" and d < s.minRange)
	if self.casting then inp.fwd, inp.back = false, false end
	self.quiet = true
	if (cue == "ATTACK" or cue == "HIT" or (cue == "IN" and d < s.meleeRange + 1.5)) then
		if not self.meleeOn or self:Ready("raptor") then
			self:Press("raptor"); self:Press("startattack")
		end
	end
	if cue == "AUTO" then self:Press("autoshot!") end
	if self:Rotation() then
		local adv = self:Advice()
		if adv and self.gcdLeft <= 0 then self:Press(adv, { kind = "ground", dist = 0 }) end
	else
		if not self.auras.mark and d >= s.minRange and self:Ready("mark") then self:Press("mark") end
		if self:Ready("kick") then self:Press("kick") end
		if self:Ready("mongoose") then self:Press("mongoose") end
	end
	self.quiet = false
end

-- Let the perfect player play until drill time `untilT`, in fixed 0.02 s
-- steps (so it plays the same whatever the frame rate). At most `budget` steps.
function Engine:BotAdvance(untilT, budget)
	local n = 0
	budget = budget or 100000
	while self.running and self.t + 0.02 <= untilT + 1e-9 and n < budget do
		self:BotStep()
		self:Step(0.02)
		n = n + 1
	end
	return n
end

-- Run a whole perfect drill offline and return its recording.
function Engine.RunGhost(settings, seed)
	-- Free mode: the ghost plays the first 10 minutes.
	if settings and settings.duration == 0 then
		local copy = {}
		for k, v in pairs(settings) do copy[k] = v end
		copy.duration = 600
		settings = copy
	end
	local e = Engine.New(settings, seed)
	e:Start()
	local guard = 0
	while e.running and guard < 200000 do
		e:BotStep()
		e:Step(0.02)
		guard = guard + 1
	end
	return e.rec
end

return Engine
