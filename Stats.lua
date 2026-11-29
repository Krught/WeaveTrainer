-- WeaveTrainer: read your real character so the drill uses your weapons,
-- haste, run speed and mana. Only out of combat, only for hunters.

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

	local mana = UnitPowerMax and UnitPowerMax("player", 0)
	if mana and mana > 0 then out.manaMax = mana end
	return out
end

-- Copy the stats into the saved settings. Returns a short description.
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
	if s.manaMax then parts[#parts + 1] = ("%d mana"):format(s.manaMax) end
	if not quiet then ns.msg("using your character: " .. table.concat(parts, ", ") .. ".") end
	if ns.UI.SettingsChanged then ns.UI:SettingsChanged() end
	return true
end
