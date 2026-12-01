-- WeaveTrainer: importing a WoWSims Forever combat log ("Export log" on a
-- sim result) as a recording, so it plays like one of your drills: as a
-- replay to watch, as the ghost you train and compare against, and as the
-- baseline your drills are measured against (Metrics / Compare).
-- Pure Lua, no WoW API calls (tested outside the game, like Engine.lua).
--
-- The log is one line per entry, "MM:SS:mmm;[Actor] text" (negative times
-- before the pull). What is read, for the hunter (the actor that Auto Shoots):
--   Casting {OtherID: 4} (Cast Time = windup)     Auto Shot windup; fires after it
--   Casting {OtherID: 3, ...}                     a white swing
--   Casting {SpellID: 14266, Tag: 1}              Raptor Strike queued
--   Casting {SpellID: 14266}                      the swing that carried it
--   Casting {SpellID|ItemID: n} (Cast Time, GCD)  spells and items (SPELLS / ITEMS below)
--   Walking from A to B yards over Ts / Stopped walking at X yards
--   Gained / Spent N mana ... (A --> B) of MAX total
--   [Target n] {...} Hit|Crit|Glance... for N damage   the amounts
--   Aura gained / faded {SpellID: 1310726}        Expose Prey (Mongoose Bite lit)
--   Aura gained {SpellID: 1317257}                Strider Kick's run speed
--   {...} delayed by Nms, was ready at T          the swing timer (weapon speed)

local _, ns = ...
ns = ns or {}

local SimImport = {}
ns.SimImport = SimImport

local max, min, floor, abs = math.max, math.min, math.floor, math.abs

-- Spell IDs (every rank) -> the trainer's ability keys (Data.lua).
local SPELLS = {}
local function ranks(key, ...) for _, id in ipairs({ ... }) do SPELLS[id] = key end end
ranks("kick", 1317257)
ranks("mongoose", 1495, 14269, 14270, 14271)
ranks("wingclip", 2974, 14267, 14268)
ranks("immolation", 13795, 14302, 14303, 14304, 14305)
ranks("serpent", 1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295)
ranks("arcane", 3044, 14281, 14282, 14283, 14284, 14285, 14286, 14287)
ranks("multi", 2643, 14288, 14289, 14290, 25294)
ranks("aimed", 19434, 20900, 20901, 20902, 20903, 20904)
ranks("rapidfire", 3045)
ranks("mark", 1130, 14323, 14324, 14325)
SimImport.SPELLS = SPELLS

local RAPTOR = {}
for _, id in ipairs({ 2973, 14260, 14261, 14262, 14263, 14264, 14265, 14266 }) do RAPTOR[id] = true end

-- The trap going off (Immolation Trap Effect): when the burn starts.
local TRAP_FIRE = {}
for _, id in ipairs({ 13797, 14298, 14299, 14300, 14301 }) do TRAP_FIRE[id] = true end

local ITEMS = {
	[13444] = "manapot", [12662] = "rune", [13446] = "healpot",
	[10646] = "sapper", [18588] = "ezthro", [18641] = "dynamite", [15993] = "grenade",
}
SimImport.ITEMS = ITEMS

local EXPOSE_PREY, KICK_SPEED = 1310726, 1317257
local STEP = 0.05 -- seconds between samples, like the engine

------------------------------------------------------------------------
-- reading lines

local function num(x) return tonumber(x) or 0 end

-- "434.782608ms" / "1.5s" / "0s" -> seconds
local function secs(v, unit) return unit == "ms" and num(v) / 1000 or num(v) end

-- "7.662612644s" / "1m3.25s" -> seconds
local function clock(str)
	local m, s = str:match("^(%d+)m([%d%.]+)s$")
	if m then return num(m) * 60 + num(s) end
	return tonumber(str:match("^([%d%.]+)s$") or "")
end

-- "{SpellID: 14266, Tag: 1}" -> "SpellID", 14266, 1 (tag or nil)
local function actionId(body)
	local kind, id = body:match("(%a+)ID: (%d+)")
	return kind, tonumber(id), tonumber(body:match("Tag: (%-?%d+)") or "")
end

local function eachLine(text)
	return (text .. "\n"):gmatch("([^\r\n]*)\r?\n")
end

-- Pull the lines apart: everything the hunter did, in order.
local function scan(text)
	-- Every entry starts with its time ("00:12:345;[" or "-00:24:000;["). Start a new line
	-- there, in case the paste lost its line breaks.
	text = text:gsub("\r?\n?(%-?%d%d:%d%d:%d%d%d;%[)", "\n%1")
	local L = {
		walk = {}, stop = {}, shots = {}, swings = {}, queues = {}, casts = {}, gcds = {},
		mana = {}, dmg = {}, ready = {}, lit = {}, speed = {}, procs = {}, other = {}, trapFire = {},
		manaMax = nil, lastT = 0, actor = nil, lines = 0,
	}
	-- The hunter: the first actor that Auto Shoots.
	for line in eachLine(text) do
		local actor = line:match("^%-?%d+:%d+:%d+;%[([^%]]+)%] Casting {OtherID: 4}")
		if actor then L.actor = actor; break end
	end
	if not L.actor then return nil, "No Auto Shots found. Paste the whole log from WoWSims' Export log." end
	local prefix = "[" .. L.actor .. "] "
	local plen = #prefix

	for line in eachLine(text) do
		local sign, mm, ss, ms, rest = line:match("^(%-?)(%d+):(%d+):(%d+);(.*)$")
		if sign and rest:sub(1, plen) == prefix then
			L.lines = L.lines + 1
			local t = (num(mm) * 60 + num(ss) + num(ms) / 1000) * (sign == "-" and -1 or 1)
			if t > L.lastT then L.lastT = t end
			local r = rest:sub(plen + 1)
			local head = r:sub(1, 8)
			if head == "Casting " then
				local body, ctv, ctu, gcd = r:match("^Casting (%b{}) %(Cost = [%-%d%.]+, Cast Time = ([%d%.]+)(m?s), GCD = ([%d%.]+)s")
				if body then
					local kind, id, tag = actionId(body)
					local ct = secs(ctv, ctu)
					local apl = r:find("APL:", 1, true) ~= nil
					if num(gcd) > 0 then L.gcds[#L.gcds + 1] = { t, num(gcd) } end
					if kind == "Other" and id == 4 then
						L.shots[#L.shots + 1] = { ws = t, ct = ct, fire = t + ct }
					elseif kind == "Other" and id == 3 then
						L.swings[#L.swings + 1] = { t = t }
					elseif kind == "Spell" and RAPTOR[id] then
						if tag == 1 then L.queues[#L.queues + 1] = t
						else L.swings[#L.swings + 1] = { t = t, raptor = true, id = id } end
					elseif kind == "Spell" and TRAP_FIRE[id] then
						L.trapFire[#L.trapFire + 1] = t
					elseif (kind == "Spell" and SPELLS[id]) or (kind == "Item" and ITEMS[id]) then
						local key = kind == "Spell" and SPELLS[id] or ITEMS[id]
						L.casts[#L.casts + 1] = { t = t, key = key, ct = ct, kind = kind, id = id }
					elseif apl and kind ~= "Other" then
						-- The rotation pressed it, but the trainer has no button for it.
						local k = kind .. ":" .. id
						L.other[k] = L.other[k] or { kind = kind, id = id, n = 0, prepull = t < 0 }
						L.other[k].n = L.other[k].n + 1
					end
				end
			elseif head == "Walking " then
				local a, b, dur = r:match("^Walking from ([%d%.]+) to ([%d%.]+) yards over ([%d%.]+)s")
				if a then L.walk[#L.walk + 1] = { t = t, from = num(a), to = num(b), dur = num(dur) } end
			elseif head == "Stopped " then
				local x = r:match("^Stopped walking at ([%d%.]+) yards")
				if x then L.walk[#L.walk + 1] = { t = t, stop = num(x) } end
			elseif r:find(" mana from ", 1, true) then
				local b, tot = r:match("mana from .-%([%-%d%.]+ %-%-> ([%-%d%.]+)%) of ([%d%.]+) total")
				if b then
					L.mana[#L.mana + 1] = { t, num(b) }
					L.manaMax = L.manaMax or num(tot)
				end
			elseif head == "[Target " then
				local body, outcome = r:match("^%[Target %d+%] (%b{}) (%a+)")
				if body and outcome ~= "tick" and outcome ~= "DEBUG" then
					local kind, id, tag = actionId(body)
					if kind then
						local key = kind:sub(1, 1) .. id
						local list = L.dmg[key]
						if not list then list = {}; L.dmg[key] = list end
						list[#list + 1] = { t, num(r:match(" for ([%d%.]+) damage")), outcome == "Crit" }
					end
				end
			elseif head == "Aura gai" or head == "Aura fad" then
				local gained = head == "Aura gai"
				local _, id = actionId(r)
				if id == EXPOSE_PREY then L.lit[#L.lit + 1] = { t, gained }
				elseif id == KICK_SPEED and gained then L.speed[#L.speed + 1] = t end
			elseif r:find("delayed by", 1, true) then
				local body, at = r:match("^(%b{}) delayed by [%d%.]+m?s, was ready at (%S+)")
				if body then
					local kind, id = actionId(body)
					local readyAt = clock(at)
					if readyAt and ((kind == "Other" and id == 3) or (kind == "Spell" and RAPTOR[id])) then
						L.ready[#L.ready + 1] = { t, readyAt }
					end
				end
			end
		end
	end
	local byT = function(a, b) return (a.t or a.ws or a[1]) < (b.t or b.ws or b[1]) end
	table.sort(L.shots, byT)
	table.sort(L.swings, byT)
	return L
end

------------------------------------------------------------------------
-- building the recording

local function median(list)
	if #list == 0 then return nil end
	table.sort(list)
	return list[floor((#list + 1) / 2)]
end

local function round(x, step) return floor(x / step + 0.5) * step end

-- Where the hunter stood: walking segments { t0, d0, t1, d1 }.
local function buildPath(walk, startDist)
	local segs = {}
	for _, w in ipairs(walk) do
		local last = segs[#segs]
		if w.stop then
			if last and w.t <= last.t1 + 1e-6 then last.t1, last.d1 = w.t, w.stop end
		else
			if last and w.t < last.t1 then
				-- A new walk before the last one finished: it ends where this one starts.
				last.t1, last.d1 = w.t, w.from
			end
			segs[#segs + 1] = { t0 = w.t, d0 = w.from, t1 = w.t + w.dur, d1 = w.to }
		end
	end
	local k = 0
	-- Distance and direction (-1 in, 1 out, 0 still) at t; call with t going up.
	local function at(t)
		while segs[k + 1] and segs[k + 1].t0 <= t + 1e-9 do k = k + 1 end
		local sg = segs[k]
		if not sg then return segs[1] and segs[1].d0 or startDist, 0 end
		if t < sg.t1 and sg.t1 > sg.t0 then
			local f = (t - sg.t0) / (sg.t1 - sg.t0)
			local dir = sg.d1 < sg.d0 - 1e-6 and -1 or (sg.d1 > sg.d0 + 1e-6 and 1 or 0)
			return sg.d0 + (sg.d1 - sg.d0) * f, dir
		end
		return sg.d1, 0
	end
	return segs, at
end

-- Hand out damage lines in order: the next one for `key` at or after t.
local function damageTaker(dmg)
	local ptr = {}
	return function(key, t, window)
		local list = dmg[key]
		if not list then return 0, false end
		local i = ptr[key] or 1
		while list[i] and list[i][1] < t - 0.011 do i = i + 1 end
		local d = list[i]
		if d and d[1] <= t + (window or 2) then
			ptr[key] = i + 1
			return floor(d[2] + 0.5), d[3]
		end
		ptr[key] = i
		return 0, false
	end
end

-- text: the exported log. base: the drill settings to start from (melee range,
-- spot...; Engine.DEFAULTS fills the rest). Returns rec, info or nil, error.
function SimImport.Parse(text, base)
	if type(text) ~= "string" or #text < 20 then return nil, "Nothing to import: paste the log first." end
	local L, err = scan(text)
	if not L then return nil, err end
	if #L.shots < 2 then return nil, "Fewer than two Auto Shots in the log: is it the whole log?" end
	local Engine, Data = ns.Engine, ns.Data
	local A = Data and Data.abilities or {}

	-- Settings: the drill's, then what the log says.
	local s = {}
	for k, v in pairs(Engine and Engine.DEFAULTS or {}) do s[k] = v end
	for k, v in pairs(base or {}) do
		if s[k] ~= nil and type(v) == type(s[k]) then s[k] = v end
	end
	if Engine then s.meleeRange, s.minRange = Engine.TargetRanges(s.targetSize) end
	local endT = L.lastT
	s.mode = "rotation"
	s.encounter = "dummy"
	s.duration = floor(endT + 0.5)
	s.markAlways = false
	s.latency = 0
	if L.manaMax and L.manaMax > 0 then s.manaMax = floor(L.manaMax + 0.5) end
	local used = {}
	for _, c in ipairs(L.casts) do used[c.key] = (used[c.key] or 0) + 1 end
	s.rotationStyle = used.aimed and "normal" or "max"
	s.useKick = used.kick ~= nil
	s.useMongoose = used.mongoose ~= nil

	-- Haste from the windup: windup / haste is the Auto Shot cast time.
	local windup0 = s.windup > 0 and s.windup or 0.5
	local baseHaste = windup0 / max(0.05, L.shots[1].ct)
	for _, sh in ipairs(L.shots) do
		local h = windup0 / max(0.05, sh.ct)
		if h < baseHaste then baseHaste = h end
	end
	s.rangedHaste = floor((baseHaste - 1) * 100 + 0.5)

	-- Rapid Fire windows (the timers are hasted inside them).
	local rf = {}
	for _, c in ipairs(L.casts) do
		if c.key == "rapidfire" then rf[#rf + 1] = { c.t, c.t + (Data and Data.buffs.rapidfire.dur or 15) } end
	end
	local function inRF(t)
		for _, w in ipairs(rf) do if t >= w[1] - 0.01 and t <= w[2] + 0.01 then return true end end
		return false
	end

	-- Swing speed: from "was ready at" (the swing timer), outside Rapid Fire.
	local speeds, si = {}, 1
	local sw = L.swings
	for _, r in ipairs(L.ready) do
		while sw[si + 1] and sw[si + 1].t < r[1] - 0.001 do si = si + 1 end
		local prev = sw[si]
		if prev and prev.t < r[1] - 0.001 and not inRF(prev.t) and not inRF(r[2]) then
			speeds[#speeds + 1] = r[2] - prev.t
		end
	end
	local ms = median(speeds)
	if ms and ms >= 1.5 and ms <= 4.5 then s.meleeSpeed = round(ms, 0.01) end

	-- Bow speed: Auto Shot to Auto Shot, or swing (it restarts the bow) to Auto
	-- Shot, outside Rapid Fire. Being late only makes it longer: take the low end.
	local gaps = {}
	si = 0
	for i = 2, #L.shots do
		local prev, cur = L.shots[i - 1], L.shots[i]
		local from = prev.fire
		for _, x in ipairs(sw) do
			if x.t > prev.fire and x.t < cur.ws then from = max(from, x.t) end
		end
		if not inRF(from) and not inRF(cur.fire) then gaps[#gaps + 1] = cur.fire - from end
	end
	table.sort(gaps)
	local gap = gaps[max(1, floor(#gaps * 0.1 + 0.5))]
	if gap then
		local speed = round(gap * baseHaste, 0.01)
		if speed >= 1.5 and speed <= 4 then s.rangedSpeed = speed end
	end

	------------------------------------------------------------------
	-- events

	local events, baseEv = {}, {}
	local function ev(t, kind, a, b, c, d, e)
		local list = t < 0 and baseEv or events
		list[#list + 1] = { t, kind, a, b, c, d, e }
	end
	local take = damageTaker(L.dmg)

	-- Auto Shots, and the haste each one was wound up with.
	local haste = baseHaste
	for _, sh in ipairs(L.shots) do
		local h = windup0 / max(0.05, sh.ct)
		if abs(h - haste) > 0.005 then
			haste = h
			ev(sh.ws, "haste", h, h / baseHaste)
		end
		sh.haste = h
		if sh.fire >= 0 then
			local amt, crit = take("O4", sh.fire, 1.5)
			ev(sh.fire, "shot", 0, nil, 0, amt, crit)
		end
	end
	-- Swings (Raptor Strike rides on one).
	for _, x in ipairs(sw) do
		if x.t >= 0 then
			local amt, crit
			if x.raptor then amt, crit = take("S" .. x.id, x.t, 0.5) else amt, crit = take("O3", x.t, 0.5) end
			ev(x.t, x.raptor and "raptor" or "swing", amt, crit)
		end
	end
	for _, t in ipairs(L.queues) do ev(t, "queue") end
	-- Spells and items: cooldowns, auras, buffs as the trainer knows them.
	for _, c in ipairs(L.casts) do
		local a = A[c.key] or {}
		local doneAt = c.t + c.ct
		if c.ct > 0 then
			ev(c.t, "cast", c.key, c.ct)
			ev(doneAt, "castend", c.key, "done")
		end
		local cd = a.cd or 0
		if cd > 0 or a.cdGroup then
			ev(c.t, "cd", c.key, cd > 0 and (c.t + cd) or nil, a.cdGroup, a.cdGroup and (c.t + (a.groupCd or cd)) or nil)
		end
		if a.aura and c.key ~= "immolation" then ev(doneAt, "aura", a.aura.key, a.aura.dur) end
		if a.buff and Data.buffs[a.buff] then ev(doneAt, "buff", a.buff, Data.buffs[a.buff].dur) end
		local amt, crit
		if a.dmg or a.aura then amt, crit = take((c.kind == "Item" and "I" or "S") .. c.id, doneAt, 2) end
		if a.dmg == nil then amt, crit = nil, nil end
		ev(doneAt, a.item and "item" or "spell", c.key, amt, crit)
	end
	-- Immolation Trap burns from when it goes off (or when it was placed).
	local trapAura = A.immolation and A.immolation.aura
	if trapAura then
		if #L.trapFire > 0 then
			for _, t in ipairs(L.trapFire) do ev(t, "aura", trapAura.key, trapAura.dur) end
		else
			for _, c in ipairs(L.casts) do
				if c.key == "immolation" then ev(c.t, "aura", trapAura.key, trapAura.dur) end
			end
		end
	end
	for _, l in ipairs(L.lit) do ev(l[1], "lit", l[2] and (s.mongooseLitTime or 10) or 0) end
	for _, t in ipairs(L.speed) do ev(t, "speed", s.kickSpeedTime or 3) end

	------------------------------------------------------------------
	-- samples (every 0.05 s, like the engine's)

	local segs, distAt = buildPath(L.walk, s.startDist)
	local cols = {}
	for _, name in ipairs(Engine.SAMPLE_COLS) do cols[name] = {} end

	-- The presses the sim made, in order (what the coach's "Next:" shows).
	local presses = {}
	for _, c in ipairs(L.casts) do if c.t >= -0.001 then presses[#presses + 1] = { c.t, c.key } end end
	for _, t in ipairs(L.queues) do presses[#presses + 1] = { t, "raptor" } end
	table.sort(presses, function(a, b) return a[1] < b[1] end)

	local gcds = L.gcds
	table.sort(gcds, function(a, b) return a[1] < b[1] end)
	local mana = L.mana
	local queues = L.queues
	table.sort(queues)

	local iShot, iSwing, iGcd, iMana, iPress, iQueue = 1, 0, 0, 0, 1, 0
	local lastSwing, lastSwingHaste = nil, 1
	local curMana = s.manaMax
	local n = floor(endT / STEP + 0.5)
	for k = 0, n do
		local t = k * STEP
		local d, dir = distAt(t)
		-- The next Auto Shot to go off (and whether it's winding up now).
		while L.shots[iShot] and L.shots[iShot].fire <= t + 1e-9 do iShot = iShot + 1 end
		local nxt = L.shots[iShot]
		local prevShot = L.shots[iShot - 1]
		local rr = nxt and (nxt.fire - t) or 0
		local winding = nxt and t >= nxt.ws - 1e-9 or false
		-- Swings.
		while sw[iSwing + 1] and sw[iSwing + 1].t <= t + 1e-9 do
			iSwing = iSwing + 1
			lastSwing = sw[iSwing].t
			lastSwingHaste = inRF(lastSwing) and (Data and 1 + Data.buffs.rapidfire.melee or 1.4) or 1
		end
		local mr = lastSwing and max(0, lastSwing + s.meleeSpeed / lastSwingHaste - t) or 0
		local swung = lastSwing ~= nil and prevShot ~= nil and lastSwing > prevShot.fire - 1e-9
		-- Raptor Strike waiting for the swing.
		while queues[iQueue + 1] and queues[iQueue + 1] <= t + 1e-9 do iQueue = iQueue + 1 end
		local qt = queues[iQueue]
		local queued = qt ~= nil and not (lastSwing and lastSwing >= qt - 1e-9)
		-- GCD and mana.
		while gcds[iGcd + 1] and gcds[iGcd + 1][1] <= t + 1e-9 do iGcd = iGcd + 1 end
		local g = gcds[iGcd]
		local gcd = g and max(0, g[1] + g[2] - t) or 0
		while mana[iMana + 1] and mana[iMana + 1][1] <= t + 1e-9 do
			iMana = iMana + 1
			curMana = mana[iMana][2]
		end
		-- Melee attack on from the walk in until the swing; Auto Shot the rest of the time.
		local meleeOn = not swung and (dir < 0 or d <= s.meleeRange)
		local moving = dir ~= 0
		local cue
		if d > s.maxRange then cue = "FAR"
		elseif dir < 0 then cue = "IN"
		elseif dir > 0 then cue = "OUT"
		elseif d <= s.meleeRange then cue = swung and "FINISH" or "HIT"
		elseif d < s.minRange then cue = swung and "OUT" or "IN"
		else cue = winding and "SHOOT" or "WAIT" end
		-- What it presses next (within 1.2 s).
		while presses[iPress] and presses[iPress][1] < t - 1e-9 do iPress = iPress + 1 end
		local p = presses[iPress]
		local adv = (p and p[1] <= t + 1.2) and p[2] or ""

		local i = k + 1
		cols.t[i] = floor(t * 100 + 0.5)
		cols.d[i] = floor(d * 100 + 0.5)
		cols.rr[i] = floor(max(0, rr) * 100 + 0.5)
		cols.mr[i] = floor(mr * 100 + 0.5)
		cols.gcd[i] = floor(gcd * 100 + 0.5)
		cols.mana[i] = floor(curMana + 0.5)
		cols.fl[i] = (meleeOn and 1 or 0) + (meleeOn and 0 or 2) + (winding and 8 or 0)
			+ (queued and 16 or 0) + (moving and 32 or 0) + (swung and 64 or 0)
		cols.mv[i] = (dir + 1) + 3 -- not strafing, not sideways, facing the target
		cols.cue[i] = cue
		cols.adv[i] = adv
	end

	------------------------------------------------------------------
	-- weave cycles (Auto Shot to Auto Shot), timed like the engine's

	local function firstWalk(dirWanted, from, to)
		for _, sg in ipairs(segs) do
			local dir = sg.d1 < sg.d0 - 1e-6 and -1 or (sg.d1 > sg.d0 + 1e-6 and 1 or 0)
			if dir == dirWanted and sg.t0 > from - 1e-6 and sg.t0 < to and abs(sg.d1 - sg.d0) > 0.5 then return sg end
		end
	end
	local weaves, inDelays = 0, {}
	for i = 2, #L.shots do
		local a, b = L.shots[i - 1].fire, L.shots[i].fire
		if a >= 0 then
			local swingT
			for _, x in ipairs(sw) do if x.t > a and x.t <= b then swingT = x.t; break end end
			local parts = { kind = swingT and "weave" or "skip", reactIn = 0, reactOut = 0, meleeWait = 0, extra = 0, clip = 0, extraYd = 0 }
			local waste = 0
			if swingT then
				weaves = weaves + 1
				local walkIn = firstWalk(-1, a, swingT)
				if walkIn then
					parts.inDelay = round(walkIn.t0 - a, 0.001)
					parts.reactIn = parts.inDelay
					inDelays[#inDelays + 1] = parts.inDelay
				end
				-- Arrived in melee before the swing timer was ready: the last walk
				-- that ended in melee range before the swing.
				local arrive
				for _, sg in ipairs(segs) do
					if sg.t1 <= swingT + 1e-6 and sg.t1 > a and sg.d1 <= s.meleeRange + 0.05 and sg.d1 < sg.d0 then arrive = sg.t1 end
				end
				if arrive then parts.meleeWait = round(max(0, swingT - arrive), 0.001) end
				parts.swingAt = round(swingT, 0.001)
				local walkOut = firstWalk(1, swingT, b)
				if walkOut then
					parts.outAt = round(walkOut.t0, 0.001)
					-- Standing after the swing, apart from pressing a melee GCD.
					local last = swingT
					for _, pr in ipairs(presses) do
						if pr[1] >= swingT - 1e-6 and pr[1] <= walkOut.t0 + 1e-6 then last = max(last, pr[1]) end
					end
					parts.reactOut = round(max(0, walkOut.t0 - last), 0.001)
				end
				waste = parts.reactIn + parts.meleeWait + parts.reactOut
			end
			ev(b, "weave", round(waste, 0.001), round(a, 0.001), parts)
		end
	end

	-- Put the events in time order, keeping the order of ones at the same time.
	for i, e in ipairs(events) do e.ord = i end
	table.sort(events, function(x, y)
		if x[1] ~= y[1] then return x[1] < y[1] end
		return x.ord < y.ord
	end)
	for _, e in ipairs(events) do e.ord = nil end
	table.sort(baseEv, function(x, y) return x[1] < y[1] end)

	local others = {}
	for _, o in pairs(L.other) do others[#others + 1] = o end
	table.sort(others, function(x, y) return x.n > y.n end)
	local info = {
		duration = endT, shots = #L.shots, swings = #sw, weaves = weaves, used = used, others = others,
		rangedSpeed = s.rangedSpeed, rangedHaste = s.rangedHaste, meleeSpeed = s.meleeSpeed, manaMax = s.manaMax,
		rotationStyle = s.rotationStyle, avgInDelay = #inDelays > 0 and (function()
			local sum = 0
			for _, v in ipairs(inDelays) do sum = sum + v end
			return sum / #inDelays
		end)() or nil,
	}
	local rec = {
		version = 2, c = cols, events = events, base = baseEv, s = s, seed = nil,
		duration = endT, timeline = {}, meta = { sim = true },
	}
	return rec, info
end

------------------------------------------------------------------------
-- the baseline: the same numbers for any recording (a drill or the sim)

function SimImport.Metrics(rec)
	if not rec or not rec.c or not rec.c.t[1] then return nil end
	local c, s = rec.c, rec.s or {}
	local T = c.t
	local t0, t1 = T[1] / 100, T[#T] / 100
	local dur = max(0.001, t1 - t0)
	local m = { duration = dur, shots = 0, swings = 0, raptors = 0, used = {}, weaves = 0, skipped = 0 }
	local inSum, inN, outSum, outN = 0, 0, 0, 0
	for _, e in ipairs(rec.events or {}) do
		local k = e[2]
		if k == "shot" then m.shots = m.shots + 1
		elseif k == "swing" then m.swings = m.swings + 1
		elseif k == "raptor" then m.swings = m.swings + 1; m.raptors = m.raptors + 1
		elseif k == "spell" or k == "item" then m.used[e[3]] = (m.used[e[3]] or 0) + 1
		elseif k == "weave" then
			local p = e[5] or {}
			if p.kind == "weave" then
				m.weaves = m.weaves + 1
				if p.inDelay then inSum, inN = inSum + p.inDelay, inN + 1 end
				if p.outAt and p.swingAt then outSum, outN = outSum + max(0, p.outAt - p.swingAt), outN + 1 end
			elseif p.kind == "skip" then
				m.skipped = m.skipped + 1
			end
		end
	end
	m.inDelay = inN > 0 and inSum / inN or nil
	m.inMelee = outN > 0 and outSum / outN or nil
	-- GCD use and time in the dead zone, from the samples.
	local busy, dead = 0, 0
	local mr, minR = s.meleeRange or 5, s.minRange or 11.67
	for i = 1, #T do
		if (c.gcd[i] or 0) > 0 then busy = busy + 1 end
		local d = (c.d[i] or 0) / 100
		if d > mr and d < minR then dead = dead + 1 end
	end
	m.gcdUse = busy / #T
	m.deadZone = dead / #T
	m.rotation = s.mode == "rotation"
	m.perMin = function(n) return (n or 0) / dur * 60 end
	return m
end

-- Lines comparing a drill (you) with the sim, for the results and the import panel.
-- name(id) names an ability.
function SimImport.Compare(you, sim, name)
	if not you or not sim then return {} end
	local out = {}
	-- better: "high" / "low" colours it green or orange against the sim;
	-- "match" only flags using it much less than the sim did.
	local function row(label, a, b, fmt, better)
		local color
		if a and b then
			if better == "high" then color = a >= b * 0.97 and "|cff40ff40" or "|cffff8040"
			elseif better == "low" then color = a <= b + 0.05 and "|cff40ff40" or "|cffff8040"
			elseif better == "match" and a < b * 0.85 then color = "|cffff8040" end
		end
		out[#out + 1] = ("%s %s  |cffaaaaaa(sim %s)|r"):format(color and (color .. label .. "|r") or label,
			a and fmt:format(a) or "-", b and fmt:format(b) or "-")
	end
	row("Auto Shots/min", you.perMin(you.shots), sim.perMin(sim.shots), "%.1f", "high")
	row("Swings/min", you.perMin(you.swings), sim.perMin(sim.swings), "%.1f", "high")
	row("Walk-in after the shot", you.inDelay, sim.inDelay, "%.2f s", "low")
	row("Time in melee after the swing", you.inMelee, sim.inMelee, "%.2f s", nil)
	row("Time in the dead zone", you.deadZone * 100, sim.deadZone * 100, "%.0f%%", nil)
	if you.rotation then
		row("GCD in use", you.gcdUse * 100, sim.gcdUse * 100, "%.0f%%", "high")
		local ids, seen = {}, {}
		for id in pairs(sim.used) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
		for id in pairs(you.used) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
		table.sort(ids, function(x, y) return (sim.used[x] or 0) > (sim.used[y] or 0) end)
		for _, id in ipairs(ids) do
			local a, b = you.perMin(you.used[id]), sim.perMin(sim.used[id])
			-- Long cooldowns (potions, Rapid Fire) don't scale to a minute: show counts.
			local A = ns.Data and ns.Data.abilities[id]
			if A and (A.cd or 0) >= 60 then
				out[#out + 1] = ("%s %d  |cffaaaaaa(sim %d in %d:%02d)|r"):format(name(id), you.used[id] or 0,
					sim.used[id] or 0, floor(sim.duration / 60), floor(sim.duration % 60))
			else
				row(name(id) .. "/min", a, b, "%.1f", "match")
			end
		end
	end
	return out
end

return SimImport
