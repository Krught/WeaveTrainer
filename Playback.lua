-- WeaveTrainer: playing a recording back.
-- Pure Lua, no WoW API calls (tested outside the game, like Engine.lua).
--
-- A recording (Engine.rec) has:
--   c       columns sampled every 0.05 s, whole numbers: t, d, rr, mr, gcd (1/100 s or yd),
--           mana, fl (flags), mv (movement), cue and adv (strings, "" = none)
--   events  { t, kind, a, b, c, d, e }:
--             shot    delay, cycleWaste, streak, amount, crit
--             swing / raptor   amount, crit
--             spell / item     id, amount, crit
--             weave   waste, startT, parts (see Engine:RecordCycle)
--             cd      id, readyAt, group, groupReadyAt
--             cast    id, duration          castend  id, "done" | "interrupted"
--             buff    key, duration         aura     key, duration
--             lit     duration (0 = used)   speed    duration (Strider Kick's run speed)
--             haste   ranged, melee         queue    (Raptor Strike queued)
--             error   message               warn     text      mech  what
--             swap    "melee" | "ranged" (auto-swap)
--   base    state events from before a free-mode recording's window
--   s, seed, timeline, duration, summary
--
-- Playback.New(rec) makes a stand-in engine: it has the fields the UI reads
-- (dist, rr, mr, casting, cooldowns...) for any moment of the recording, and
-- the Engine's own methods for the rest (Blocker, Ready, Upcoming...).

local _, ns = ...
ns = ns or {}
local Engine = ns.Engine

local Playback = {}
ns.Playback = Playback

local max, min, floor = math.max, math.min, math.floor

local PB = setmetatable({}, { __index = Engine })
PB.__index = PB
Playback.PB = PB

-- rec: a recording; source: the engine still writing it (watching the bot), or nil.
function Playback.New(rec, source)
	local o = setmetatable({}, PB)
	o.rec, o.source = rec, source
	o.s = rec.s
	o.data = ns.Data
	o.running, o.paused, o.finished = true, false, false
	o.input = {}
	o.timeline = rec.timeline or {}
	o.nextEnc, o.noMeleeUntil, o.noMeleeHit = #o.timeline + 1, -1, false
	o.quiet = true
	o.st = {
		shots = 0, melee = 0, raptors = 0, kicks = 0, mongoose = 0, crits = 0, damage = 0,
		weaves = 0, clean = 0, skipped = 0, streak = 0, bestStreak = 0,
		reactIn = 0, reactOut = 0, extra = 0, meleeWait = 0, clip = 0,
		extraYards = 0, deadZone = 0, tripTime = 0, trips = 0,
		gcdBusy = 0, gcdIdle = 0, oom = 0, mechHits = 0, used = {}, autoSwaps = 0, toggleWait = 0,
	}
	o.idx = 1
	o.t = o:StartT()
	o:ResetState()
	o:Seek(o.t)
	return o
end

function PB:StartT()
	local T = self.rec.c.t
	return T[1] and T[1] / 100 or 0
end

-- The last moment there is to show.
function PB:EndT()
	if self.source then return self.source.t end
	local T = self.rec.c.t
	return self.rec.duration or (T[#T] and T[#T] / 100) or 0
end

-- The whole drill's length (for the overview), even while the bot is still playing it.
function PB:FullT()
	local d = self.s.duration or 0
	if self.source and d > 0 then return d end
	return self:EndT()
end

function PB:ResetState()
	local s = self.s
	self.readyAt, self.groupReadyAt = {}, {}
	self.buffUntil, self.auraUntil = {}, {}
	self.litUntil, self.speedUntil, self.raptorAt = -1, -1, -1e9
	self.casting = nil
	self.haste = 1 + (s.rangedHaste or 0) / 100
	self.meleeHaste = 1
	self.st.streak = 0
	self.lastShotT = nil
	self.resetT = {}             -- when each timer (rr, mr, gcd) last restarted
	self.evIdx = 1
	self.stateT = -1e9
	self.evList = self.rec.events
	for _, e in ipairs(self.rec.base or {}) do self:ApplyEvent(e) end
end

function PB:ApplyEvent(e)
	local t, k = e[1], e[2]
	if k == "cd" then
		if e[4] then self.readyAt[e[3]] = e[4] end
		if e[5] and e[6] then self.groupReadyAt[e[5]] = e[6] end
	elseif k == "cast" then
		self.casting = { id = e[3], start = t, dur = e[4], endAt = t + e[4] }
		local a = self.data and self.data.abilities[e[3]]
		if a and a.gcd then self.resetT.gcd = t end
	elseif k == "spell" or k == "item" then
		local a = self.data and self.data.abilities[e[3]]
		if a and a.gcd and (a.cast or 0) <= 0 then self.resetT.gcd = t end
	elseif k == "swing" or k == "raptor" then
		self.resetT.mr = t
		if self.s.meleeResetsRanged then self.resetT.rr = t end
	elseif k == "castend" then
		self.casting = nil
	elseif k == "buff" then
		self.buffUntil[e[3]] = t + e[4]
	elseif k == "aura" then
		self.auraUntil[e[3]] = t + e[4]
	elseif k == "lit" then
		self.litUntil = t + e[3]
	elseif k == "speed" then
		self.speedUntil = t + e[3]
	elseif k == "haste" then
		self.haste, self.meleeHaste = e[3], e[4]
	end
	if k == "raptor" then
		self.raptorAt = t
	elseif k == "shot" then
		self.resetT.rr = t
		self.st.streak = e[5] or 0
		self.lastShotT = t
	end
end

-- Find sample i with t[i] <= target (1/100 s) < t[i + 1].
function PB:FindSample(target)
	local T = self.rec.c.t
	local n = #T
	if n == 0 then return nil end
	local i = self.idx
	if T ~= self.lastT or not T[i] or T[i] > target then
		local lo, hi = 1, n
		while lo < hi do
			local mid = floor((lo + hi + 1) / 2)
			if T[mid] <= target then lo = mid else hi = mid - 1 end
		end
		i = lo
	else
		while i < n and T[i + 1] <= target do i = i + 1 end
	end
	self.idx, self.lastT = i, T
	return i
end

local function lerp(a, b, f) return a + (b - a) * f end

-- Jump to drill time t. If `crossed` is a table, the events passed on the way
-- (going forward) are added to it, for the effects and the narration.
function PB:Seek(t, crossed)
	t = max(self:StartT(), min(self:EndT(), t))
	if t < self.stateT - 1e-9 or self.evList ~= self.rec.events then
		self:ResetState()
		crossed = nil
	end
	local evs = self.rec.events
	while evs[self.evIdx] and evs[self.evIdx][1] <= t + 1e-9 do
		local e = evs[self.evIdx]
		self:ApplyEvent(e)
		if crossed then crossed[#crossed + 1] = e end
		self.evIdx = self.evIdx + 1
	end
	self.stateT = t
	self.t = t

	local c, s = self.rec.c, self.s
	local i = self:FindSample(t * 100)
	if not i then return end
	local j = c.t[i + 1] and i + 1 or i
	local span = c.t[j] - c.t[i]
	local f = span > 0 and min(1, max(0, (t * 100 - c.t[i]) / span)) or 0
	local since = max(0, t - c.t[i] / 100)
	-- Timers count down between samples. When one restarts in between: before
	-- the restart keep counting the old one down, after it count back from the next sample.
	local ti, tj = c.t[i] / 100, c.t[j] / 100
	local function countdown(col, key)
		local a, b = col[i] / 100, col[j] / 100
		if b <= a then return lerp(a, b, f) end
		local r = self.resetT[key]
		if r and r > ti - 1e-9 and r <= t + 1e-9 then return max(0, b + (tj - t)) end
		return max(0, a - since)
	end
	self.dist = lerp(c.d[i], c.d[j], f) / 100
	self.rr = countdown(c.rr, "rr")
	self.mr = countdown(c.mr, "mr")
	self.gcdLeft = countdown(c.gcd, "gcd")
	self.mana = lerp(c.mana[i], c.mana[j], f)
	local fl = c.fl[i]
	local function bit(v) return floor(fl / v) % 2 == 1 end
	self.meleeOn, self.autoShotOn, self.blocked = bit(1), bit(2), bit(4)
	self.windingUp, self.raptorQueued, self.moving = bit(8), bit(16), bit(32)
	self.cycleMelee = bit(64) and 1 or 0
	local mv = c.mv[i]
	self.dir = mv % 3 - 1
	local strafe = floor(mv / 3) % 3 - 1
	self.strafe = strafe ~= 0 and strafe or false
	self.side = floor(mv / 9) % 2 == 1
	self.face = lerp(floor(mv / 18), floor(c.mv[j] / 18), f) / 100
	self.cue = c.cue[i] ~= "" and c.cue[i] or nil
	self.adv = c.adv[i] ~= "" and c.adv[i] or nil

	self.shotSpeed = s.rangedSpeed / self.haste
	self.windup = s.windup / self.haste
	self.buffs = {}
	for k, u in pairs(self.buffUntil) do self.buffs[k] = max(0, u - t) end
	self.auras = {}
	for k, u in pairs(self.auraUntil) do
		if u - t > 0 then self.auras[k] = { left = u - t } end
	end
	if s.markAlways then self.auras.mark = { left = math.huge, always = true } end
	self.mongooseLit = max(0, self.litUntil - t)
	self.speedBuff = max(0, self.speedUntil - t)
	self.raptorCD = max(0, self.raptorAt + (s.raptorCD or 6) - t)
	if self.casting and t > self.casting.endAt + 0.1 then self.casting = nil end
end

-- The engine's methods that change things do nothing here.
function PB:Step() end
function PB:Press() return false end
function PB:Error() return false end
function PB:Finish() end
function PB:Later() end
function PB:Record() end
function PB:Sample() end
function PB:BotStep() end
function PB:StartAttack() end
function PB:SetPaused(p) if self.onPause then self.onPause(p) end end
-- What the coach said and advised at the time.
function PB:GetCue() return self.cue end
function PB:Advice() return self.adv end

------------------------------------------------------------------------
-- the ghost for a saved recording: worked out again a slice per frame

function Playback.GhostJob(rec)
	local s = {}
	for k, v in pairs(rec.s or {}) do s[k] = v end
	local e = Engine.New(s, rec.seed)
	e:Start()
	local T = rec.c.t
	local job = { eng = e, target = rec.duration or (T[#T] and T[#T] / 100) or 0, done = false }
	function job:Step(budget)
		if self.done then return true end
		e:BotAdvance(self.target, budget or 1500)
		if not e.running or e.t + 0.02 > self.target + 1e-9 then
			if e.running then e:Finish() end
			self.done = true
		end
		return self.done
	end
	function job:Progress() return self.target > 0 and min(1, e.t / self.target) or 1 end
	return job
end

------------------------------------------------------------------------
-- packing a recording for the saved variables: each column as one string,
-- differences run-length coded ("5*120" = +5, 120 times)

local function encNum(col)
	local out, prev, last, run = {}, 0, nil, 0
	local function flush()
		if last == nil then return end
		out[#out + 1] = run > 1 and (last .. "*" .. run) or tostring(last)
	end
	for i = 1, #col do
		local d = col[i] - prev
		prev = col[i]
		if d == last then run = run + 1 else flush(); last, run = d, 1 end
	end
	flush()
	return table.concat(out, ",")
end

local function decNum(str)
	local col, prev = {}, 0
	for tok in (str or ""):gmatch("[^,]+") do
		local v, n = tok:match("^(-?%d+)%*(%d+)$")
		v, n = tonumber(v or tok) or 0, tonumber(n) or 1
		for _ = 1, n do
			prev = prev + v
			col[#col + 1] = prev
		end
	end
	return col
end

local function encStr(col)
	local out, last, run = {}, nil, 0
	local function flush() if last ~= nil then out[#out + 1] = last .. "*" .. run end end
	for i = 1, #col do
		local v = col[i]
		if v == last then run = run + 1 else flush(); last, run = v, 1 end
	end
	flush()
	return table.concat(out, ",")
end

local function decStr(str)
	local col = {}
	for tok in (str or ""):gmatch("[^,]+") do
		local v, n = tok:match("^(.-)%*(%d+)$")
		for _ = 1, tonumber(n) or 1 do col[#col + 1] = v or tok end
	end
	return col
end

local STR_COLS = { cue = true, adv = true }
Playback.encNum, Playback.decNum, Playback.encStr, Playback.decStr = encNum, decNum, encStr, decStr

local function round3(x) return type(x) == "number" and floor(x * 1000 + 0.5) / 1000 or x end

local function copyEvents(list)
	local out = {}
	for i, e in ipairs(list or {}) do
		local c = {}
		for k = 1, 7 do c[k] = round3(e[k]) end
		out[i] = c
	end
	return out
end

-- meta: what the replay list shows (mode, score, grade, date...).
function Playback.Pack(rec, meta)
	local c = rec.c
	local cols = {}
	for _, name in ipairs(Engine.SAMPLE_COLS) do
		cols[name] = STR_COLS[name] and encStr(c[name]) or encNum(c[name])
	end
	local T = c.t
	local t0, t1 = (T[1] or 0) / 100, rec.duration or ((T[#T] or 0) / 100)
	local tl = {}
	for _, e in ipairs(rec.timeline or {}) do
		if e[1] >= t0 - 30 and e[1] <= t1 + 5 then tl[#tl + 1] = e end
	end
	return {
		v = 2, s = rec.s, seed = rec.seed, duration = rec.duration, summary = rec.summary, maxSpan = rec.maxSpan,
		timeline = tl, base = copyEvents(rec.base), events = copyEvents(rec.events), cols = cols, meta = meta or {},
	}
end

function Playback.Unpack(p)
	if type(p) ~= "table" or p.v ~= 2 or type(p.cols) ~= "table" then return nil end
	local c = {}
	for _, name in ipairs(Engine.SAMPLE_COLS) do
		c[name] = STR_COLS[name] and decStr(p.cols[name]) or decNum(p.cols[name])
	end
	local n = #c.t
	if n == 0 then return nil end
	for _, name in ipairs(Engine.SAMPLE_COLS) do
		if #c[name] ~= n then return nil end
	end
	return {
		version = 2, c = c, events = p.events or {}, base = p.base or {}, s = p.s or {}, seed = p.seed,
		duration = p.duration, summary = p.summary, timeline = p.timeline or {}, maxSpan = p.maxSpan, meta = p.meta,
	}
end

return Playback
