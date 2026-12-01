-- WeaveTrainer: what the playback says.
-- Two voices:
--   "coach"  explains the perfect player (watching the bot, or the ghost in a replay)
--   "review" tells you what you did in your own replay, against the ghost
-- Narrate.Detect looks at the playback each frame (the events it passed and
-- how the state changed) and returns the moments worth a line in the feed;
-- some of them stop the step-by-step tour.

local ADDON, ns = ...

local N = {}
ns.Narrate = N

local max, min, floor, abs = math.max, math.min, math.floor, math.abs

local function name(id)
	local a = ns.Data.abilities[id]
	return a and a.name or tostring(id)
end

-- Weaving drill, or the guide's Max / Normal weave in the full rotation.
function N.Variant(s)
	if s.mode ~= "rotation" then return "weave" end
	return s.rotationStyle == "normal" and "normal" or "max"
end

-- The weave cycle's four steps.
N.STEPS = {
	weave = {
		{ "At range", "Stand at the shooting spot, still, while the bow winds up." },
		{ "Walk in", "When: your Auto Shot goes off." },
		{ "In melee", "Melee macro (Raptor Strike + attack); Strider Kick, Mongoose Bite if lit." },
		{ "Walk out", "When: your two-hander has swung, hit or miss." },
	},
	max = {
		{ "At range", "Serpent Sting, Arcane Shot, Multi-Shot: whatever is ready." },
		{ "Walk in", "When: your Auto Shot goes off." },
		{ "In melee", "Raptor Strike, Strider Kick, Mongoose Bite if lit, Immolation Trap." },
		{ "Walk out", "When: your two-hander has swung (after a melee GCD that's ready)." },
	},
	normal = {
		{ "At range", "Aimed Shot, Serpent Sting, Arcane Shot." },
		{ "Walk in", "When: Aimed Shot and Arcane Shot both have more than 1.5 s left, and your Auto Shot just went off." },
		{ "In melee", "Stay: Raptor Strike, Strider Kick, Mongoose Bite if lit, Immolation Trap." },
		{ "Walk out", "When: nothing in melee comes up within 1.5 s." },
	},
}

N.INTRO = {
	weave = "You stand at the shooting spot, just past the red dead zone, shooting. The bars under the view are your bow's Auto Shot timer and your two-hander's swing timer. Weaving fits one two-hander swing in after every Auto Shot: watch when you walk in and when you walk out.",
	max = "You stand at the shooting spot, just past the dead zone, shooting. The bars under the view are your bow's Auto Shot timer and your two-hander's swing timer. Max weave fits one two-hander swing in after every shot, and spends the GCD on shots at range and melee abilities inside.",
	normal = "You stand at the shooting spot, just past the dead zone, shooting. The bars under the view are your bow's Auto Shot timer and your two-hander's swing timer. Normal weave shoots first, and only walks in to spend the melee cooldowns while Aimed Shot and Arcane Shot are cooling.",
}

N.TITLE = {
	intro = "You start at range", fire = "Auto Shot fired", walkin = "Walk in", melee = "In melee", swing = "Swing",
	walkout = "Walk out", range = "Back at range", stop = "Stop at the spot", windup = "Auto Shot winds up",
	cast = "Cast", queue = "Raptor Strike queued", blocked = "Auto Shot held", weave = "Weave", error = "Error",
	mech = "Boss mechanic", warn = "Warning", wait = "Wait at range", lit = "Expose Prey", swap = "Auto-swap",
}

-- Why the perfect player does what it does.
local WHY = {
	weave = {
		fire = "Auto Shot fired. That's your cue: walk in now.",
		walkin = "Walk in. The swing will restart the bow's timer, so the sooner it lands after the shot, the less bow time it costs.",
		walkout = "The swing is done: walk straight back out.",
		range = "Back past the dead zone: turn Auto Shot on if it's off, and stop at the spot.",
	},
	max = {
		fire = "Auto Shot fired. That's your cue: walk in now.",
		walkin = "Walk in. The swing will restart the bow's timer, so the sooner it lands after the shot, the less bow time it costs.",
		walkout = "The swing is done: walk straight back out.",
		range = "Back past the dead zone: shoot whatever is ready while the bow's timer runs.",
	},
	normal = {
		fire = "Auto Shot fired.",
		walkin = "Aimed Shot and Arcane Shot are both cooling and the shot just went off: walk in.",
		walkout = "No melee cooldown comes up within 1.5 s: walk out.",
		range = "Back past the dead zone: your shots come first out here.",
	},
}

local CAST_WHY = {
	kick = "Strider Kick: a weapon hit, and 30% run speed for the walk back out.",
	mongoose = "Mongoose Bite: Expose Prey lit it.",
	immolation = "Immolation Trap, at your feet in melee.",
	wingclip = "Wing Clip: nothing better to press, and Strider Kick is more than 1.5 s away.",
	arcane = "Arcane Shot: instant.",
	multi = "Multi-Shot: a short cast, standing still.",
	aimed = "Aimed Shot: a 2 s cast, and Auto Shot keeps firing through it.",
	serpent = "Serpent Sting: keep it up on the target.",
	mark = "Hunter's Mark: Expose Prey only procs on a Marked target.",
	rapidfire = "Rapid Fire: 40% haste on both timers for 15 s.",
	frenzy = "Major Frenzy Potion: on cooldown.",
	manapot = "Major Mana Potion: the mana is missing, and it's off the GCD.",
	rune = "Demonic Rune: more mana, on its own cooldown.",
	sapper = "Goblin Sapper Charge: on cooldown.",
	ezthro = "Ez-Thro Dynamite II: thrown while the GCD runs.",
	dynamite = "Dense Dynamite: thrown while the GCD runs.",
}

local COLOR = { good = "|cff40ff40", bad = "|cffff6040", warn = "|cffffb030", info = "|cffffffff", dim = "|cffaaaaaa" }
N.COLOR = COLOR

-- Which of the four steps the playback is on.
function N.Phase(pb)
	local s, d = pb.s, pb.dist
	if pb.dir > 0 then return 4 end
	if d <= s.meleeRange then return 3 end
	if pb.dir < 0 then return pb.cycleMelee > 0 and 4 or 2 end
	if d < s.minRange then return pb.cycleMelee > 0 and 4 or 2 end
	return 1
end

function N.Snapshot(pb)
	return {
		dir = pb.dir, dist = pb.dist, windingUp = pb.windingUp, blocked = pb.blocked,
		swung = pb.cycleMelee > 0, t = pb.t, rr = pb.rr, cue = pb.cue,
	}
end

-- The ghost's weave cycle that started nearest to `t0` (its weave event).
local function ghostCycle(ghost, t0)
	if not ghost or not t0 then return nil end
	local best, bd
	for _, e in ipairs(ghost.rec.events) do
		if e[2] == "weave" and e[4] then
			local d = abs(e[4] - t0)
			if d < 1.5 and (not bd or d < bd) then best, bd = e, d end
		end
	end
	return best
end
N.GhostCycle = ghostCycle

-- The waste in one weave cycle, as "walk-in 0.30, extra steps 0.12 (0.8 yd)".
function N.PartsText(p)
	local out = {}
	local function add(v, label) if v and v >= 0.01 then out[#out + 1] = ("%s %.2f"):format(label, v) end end
	add(p.reactIn, "walk-in")
	add(p.reactOut, "walk-out")
	add(p.meleeWait, "melee wait")
	if p.extra and p.extra >= 0.01 then out[#out + 1] = ("extra steps %.2f (%.1f yd)"):format(p.extra, p.extraYd or 0) end
	add(p.clip, "Auto Shot late")
	return table.concat(out, ", ")
end

-- Why Auto Shot can't go off right now.
local function heldWhy(pb)
	local s = pb.s
	if not pb.autoShotOn then return "Auto Shot was switched off" end
	if pb.face > 0 then return "you were facing away" end
	if pb.moving then return "you were moving" end
	if pb.dist < s.minRange then return "you were still too close" end
	if pb.dist > s.maxRange then return "you were out of range" end
	return "it was retrying"
end

-- Moments since the last frame. P: the player state (voice, ghost, prev).
-- pb: the playback being narrated. crossed: events passed this frame.
-- Returns a list of { key, text, color, stop (for the tour), t }.
function N.Detect(P, pb, crossed)
	local out = {}
	local s = pb.s
	local v = N.Variant(s)
	local coach = P.voice == "coach"
	local why = WHY[v]
	local prev = P.prev or N.Snapshot(pb)
	local tol = s.weaveTolerance or 0.15
	local function say(key, text, color, stop)
		out[#out + 1] = { key = key, text = text, color = color or "info", stop = stop, t = pb.t }
	end

	for _, e in ipairs(crossed or {}) do
		local k = e[2]
		if k == "shot" then
			if coach then
				say("fire", why.fire, "info", true)
			elseif (e[3] or 0) > 0.05 then
				say("fire", ("Auto Shot fired, %.2f s late (the bow sat ready)."):format(e[3]), "bad", true)
			else
				say("fire", "Auto Shot fired: your cue to walk in.", "info")
			end
		elseif k == "swing" or k == "raptor" then
			local rap = k == "raptor" and " with Raptor Strike on it" or ""
			if coach then
				local nextStep = pb.cue == "FINISH" and "Use the melee GCD that's ready, then walk out."
					or "Walk straight back out."
				say("swing", ("Your two-hander swung%s. %s"):format(rap, nextStep), "info", true)
			else
				say("swing", ("Swing landed%s."):format(rap), "info")
			end
		elseif k == "cast" then
			say("cast", coach and (CAST_WHY[e[3]] or (name(e[3]) .. ".")) or ("Casting " .. name(e[3]) .. "."), "info", coach)
		elseif k == "spell" or k == "item" then
			local a = ns.Data.abilities[e[3]]
			if not (a and (a.cast or 0) > 0) then
				say("cast", coach and (CAST_WHY[e[3]] or (name(e[3]) .. ".")) or (name(e[3]) .. "."), "info", coach)
			end
		elseif k == "queue" then
			say("queue", coach and "Raptor Strike queued on the way in: it goes off on the swing."
				or "Raptor Strike queued.", "dim")
		elseif k == "lit" and (e[3] or 0) > 0 and coach then
			say("lit", "Expose Prey: Mongoose Bite is lit for 10 s.", "dim")
		elseif k == "swap" then
			say("swap", e[3] == "melee" and "Auto-swap turned your melee attack on." or "Auto-swap turned Auto Shot back on.", "dim")
		elseif k == "warn" then
			say("warn", tostring(e[3]), "warn")
		elseif k == "mech" then
			say("mech", e[3] == "breath" and "Hit by Flame Breath: you were in melee." or "Knocked back by Wing Buffet.", "bad", not coach)
		elseif k == "error" and not coach then
			say("error", "Error: " .. tostring(e[3]), "bad", true)
		elseif k == "weave" and not coach then
			local p = e[5] or {}
			local g = ghostCycle(P.ghost, e[4])
			local gtxt = g and (" |cffaaaaaa(%s %.2f s)|r"):format(P.ghostName or "ghost", g[3] or 0) or ""
			if p.kind == "skip" then
				say("weave", "Skipped a weave: no swing between these two Auto Shots.", "bad", true)
			elseif p.kind == "wander" then
				say("weave", ("Walked %.1f yd without swinging: %.2f s lost."):format(p.extraYd or 0, e[3] or 0), "bad", true)
			elseif (e[3] or 0) <= tol then
				say("weave", ("Clean weave: %.2f s wasted.%s"):format(e[3] or 0, gtxt), "good")
			else
				local parts = N.PartsText(p)
				say("weave", ("Weave: %.2f s wasted%s.%s"):format(e[3], parts ~= "" and (" (" .. parts .. ")") or "", gtxt), "bad", true)
			end
		end
	end

	-- Changes in what you're doing.
	local d = pb.dist
	local swung = pb.cycleMelee > 0
	if prev.dir >= 0 and pb.dir < 0 and not swung and d > s.meleeRange then
		if coach then
			say("walkin", why.walkin, "info", true)
		else
			local delay = pb.lastShotT and (pb.t - pb.lastShotT)
			local g = delay and ghostCycle(P.ghost, pb.lastShotT)
			local gIn = g and g[5] and g[5].inDelay
			if delay and delay < 4 then
				say("walkin", ("Walked in %.2f s after the shot.%s"):format(delay, gIn and (" |cffaaaaaa(%s %.2f s)|r"):format(P.ghostName or "ghost", gIn) or ""),
					delay <= 0.2 and "good" or "warn")
			else
				say("walkin", "Walked in.", "info")
			end
		end
	end
	if prev.dist > s.meleeRange and d <= s.meleeRange then
		if coach then
			say("melee", pb.meleeOn and "In melee: the swing goes off as soon as its timer is ready." or "In melee: press the melee macro (Raptor Strike + attack).", "info", true)
		elseif not pb.meleeOn then
			say("melee", "In melee with your attack off: press your melee macro on the way in.", "bad", true)
		end
	end
	if prev.dir <= 0 and pb.dir > 0 and swung then
		if coach then
			say("walkout", why.walkout, "info", true)
		else
			say("walkout", "Walked out.", "info")
		end
	end
	if prev.dist < s.minRange and d >= s.minRange and pb.dir > 0 then
		if coach then
			say("range", why.range, "info", true)
		elseif not pb.autoShotOn then
			say("range", "Back past the dead zone, but Auto Shot is off: turn it on.", "bad", true)
		end
	end
	if prev.dir > 0 and pb.dir == 0 and d >= s.minRange then
		local spot = s.minRange + (s.spotSlack or 1)
		if coach then
			say("stop", ("Stopped at %.1f yd, just past the dead zone: no further out than you need."):format(d), "dim", false)
		elseif d > spot + 1.5 then
			say("stop", ("Stopped at %.1f yd: %.1f yd past the spot."):format(d, d - spot), "warn")
		end
	end
	if not prev.windingUp and pb.windingUp then
		if coach then say("windup", ("Auto Shot winds up (%.2f s): stand still."):format(pb.windup), "dim", true) end
	end
	if not prev.blocked and pb.blocked and not coach then
		say("blocked", "Auto Shot held: " .. heldWhy(pb) .. ".", "bad", true)
	end
	if coach and v == "normal" and prev.cue ~= "WAIT" and pb.cue == "WAIT" and d >= s.minRange and not swung then
		local ai, ar = pb:CooldownLeft("aimed"), pb:CooldownLeft("arcane")
		if ai <= 1.5 or ar <= 1.5 then
			say("wait", ("Stay at range: %s is ready in %.1f s."):format(ai <= ar and "Aimed Shot" or "Arcane Shot", min(ai, ar)), "dim")
		end
	end

	P.prev = N.Snapshot(pb)
	return out
end

return N
