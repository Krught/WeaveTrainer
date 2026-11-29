-- WeaveTrainer: read your real character so the drill uses your weapons,
-- haste, run speed and mana (or custom stats and buffs for mana).

local ADDON, ns = ...

local Stats = {}
ns.Stats = Stats

local function round(x, step) return math.floor(x / step + 0.5) * step end

-- Returns a table of setting overrides, or nil and a reason.
function Stats.Read()
	if InCombatLockdown() then return nil, "in combat" end
	local _, class = UnitClass("player")
	if class ~= "HUNTER" then return nil, "not a hunter" end

	local out = {}
	-- Ranged: UnitRangedDamage gives the hasted speed. Undo the haste if the
	-- client tells us how much there is, so Rapid Fire and the windup scale right.
	local rspeed = UnitRangedDamage and UnitRangedDamage("player")
	if not rspeed or rspeed <= 0 then return nil, "no ranged weapon equipped" end
	local haste = GetRangedHaste and GetRangedHaste() or 0
	out.rangedHaste = round(haste, 1)
	out.rangedSpeed = round(rspeed * (1 + haste / 100), 0.01)

	local mspeed = UnitAttackSpeed and UnitAttackSpeed("player")
	if mspeed and mspeed > 0 then
		local mhaste = GetMeleeHaste and GetMeleeHaste() or 0
		out.meleeSpeed = round(mspeed * (1 + mhaste / 100), 0.01)
	end

	-- GetUnitSpeed's second value is your run speed with run speed effects
	-- (Minor Speed...). Mounted or in a form it isn't your walking speed.
	if GetUnitSpeed and not (IsMounted and IsMounted()) and not (UnitOnTaxi and UnitOnTaxi("player")) then
		local _, run = GetUnitSpeed("player")
		if run and run >= 5 and run <= 10 then out.runSpeed = round(run, 0.01) end
	end

	return out
end

------------------------------------------------------------------------
-- mana: your real character (default) or custom stats and buffs

-- Buffs you can tick in Settings > Character (values from Forever's spell data).
Stats.BUFFS = {
	{ key = "ai",        label = "Arcane Intellect / Brilliance", int = 31 },
	{ key = "motw",      label = "Mark / Gift of the Wild",       int = 16, spirit = 16 },
	{ key = "songflower", label = "Songflower Serenade",          int = 15, spirit = 15 },
	{ key = "divine",    label = "Divine Spirit / Prayer",        spirit = 40 },
	{ key = "zanza",     label = "Spirit of Zanza",               spirit = 50 },
	{ key = "wisdom",    label = "Blessing of Wisdom",            mp5 = 40 },
	{ key = "manaspring", label = "Mana Spring Totem",            mp5 = 25 },
	{ key = "mageblood", label = "Mageblood Elixir",              mp5 = 12, choice = { [0] = 0, [1] = 12, [2] = 20 } },
	{ key = "flask",     label = "Flask of Distilled Wisdom",     mana = 2000 },
}
Stats.CUSTOM_DEFAULTS = { int = 140, spirit = 90, mp5 = 15,
	buffs = { ai = true, motw = true, wisdom = true } }

-- Level 60 hunter: 1440 + 15 mana per Intellect (1720 base mana, the first 20
-- Intellect give 1 each); spirit regen 6.25 + Spirit/8 mana per second outside
-- the five-second rule (WoWSims Forever, core/mana.go).
function Stats.FromCustom(c)
	local int, spirit, mp5, extraMana = c.int or 0, c.spirit or 0, c.mp5 or 0, 0
	local b = c.buffs or {}
	for _, buff in ipairs(Stats.BUFFS) do
		local on = b[buff.key]
		if on then
			int = int + (buff.int or 0)
			spirit = spirit + (buff.spirit or 0)
			extraMana = extraMana + (buff.mana or 0)
			if buff.choice then mp5 = mp5 + (buff.choice[on == true and 1 or on] or 0)
			else mp5 = mp5 + (buff.mp5 or 0) end
		end
	end
	return {
		manaMax = math.floor(1440 + 15 * int + extraMana + 0.5),
		mp5 = mp5,
		spiritRegen = 6.25 + spirit / 8,
		int = int, spirit = spirit,
	}
end

-- Your real character, exactly as it is now (gear, talents, buffs). Mana regen
-- is the in-combat figure: GetManaRegen's "while casting" rate is what you get
-- inside the five-second rule (MP5 only); the gap up to its normal rate is your
-- spirit regen, which only flows after 5 s without spending mana.
function Stats.FromLive()
	local _, class = UnitClass("player")
	if class ~= "HUNTER" then return nil, "not a hunter" end
	local out = {}
	local mana = UnitPowerMax and UnitPowerMax("player", 0)
	if mana and mana > 0 then out.manaMax = mana end
	local base, casting
	if GetManaRegen then base, casting = GetManaRegen() end
	if casting and base then
		out.mp5 = round(casting * 5, 0.1)
		out.spiritRegen = round(math.max(0, base - casting), 0.01)
	elseif UnitStat then
		local spirit = select(2, UnitStat("player", 5))
		if spirit then out.spiritRegen = 6.25 + spirit / 8 end
	end
	if UnitStat then
		out.int = select(2, UnitStat("player", 4))
		out.spirit = select(2, UnitStat("player", 5))
	end
	return out
end

-- The mana settings for the next drill.
function Stats.Mana()
	if ns.db.statsSource == "custom" then
		return Stats.FromCustom(ns.db.custom or Stats.CUSTOM_DEFAULTS)
	end
	local live = Stats.FromLive()
	if live then Stats.lastLive = live end
	return Stats.lastLive
end

-- Your equipped weapons, haste and run speed for the next drill (the last
-- reading if they can't be read right now, e.g. in combat).
function Stats.Gear()
	local g = Stats.Read()
	if g then Stats.lastGear = g end
	return Stats.lastGear
end

-- "My character": copy your current gear into the Rules values (for custom).
-- Returns a short description.
function Stats.Apply(quiet)
	local s, why = Stats.Read()
	if not s then
		if not quiet then ns.msg("couldn't read your character: " .. why .. ".") end
		return false
	end
	local parts = {}
	for k, v in pairs(s) do ns.db.settings[k] = v end
	parts[#parts + 1] = ("bow %.2fs"):format(s.rangedSpeed)
	if s.rangedHaste and s.rangedHaste > 0 then parts[#parts + 1] = ("%d%% ranged haste"):format(s.rangedHaste) end
	if s.meleeSpeed then parts[#parts + 1] = ("two-hander %.2fs"):format(s.meleeSpeed) end
	if s.runSpeed then parts[#parts + 1] = ("run %.2f yd/s"):format(s.runSpeed) end
	local m = Stats.Mana()
	if m and m.manaMax then
		parts[#parts + 1] = ("%d mana, %.1f MP5, %.1f spirit regen/s"):format(m.manaMax, m.mp5 or 0, m.spiritRegen or 0)
	end
	if not quiet then
		ns.msg("copied your gear into Settings > Rules: " .. table.concat(parts, ", ") .. "."
			.. (ns.db.gearSource == "custom" and "" or " (Drills already use your equipped gear; these values are for 'The values below'.)"))
	end
	if ns.UI.SettingsChanged then ns.UI:SettingsChanged() end
	return true
end
