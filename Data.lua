-- WeaveTrainer: spells, consumables and explosives.
-- Numbers are WoW Forever's own, from the WoWSims Forever source
-- (sim/core/spelldata/spells_auto_gen.go, sim/hunter/*.go, assets/database/db.json)
-- for the SV Weave preset (talents -00530501114-500230230050220151):
-- Resourcefulness 2/2 cuts melee and trap mana costs by 60%, Improved
-- Arcane Shot 1/5 takes 0.3 s off Arcane Shot.
--
-- Fields: name, icon, mana, cd, cdGroup (+ groupCd) for shared cooldowns,
-- gcd (true = 1.5 s GCD), cast (s; hasted = sped up by ranged haste),
-- range ("melee", "ranged", "thrown" with maxRange, or nil = anywhere),
-- weave (true = also in the weaving-only mode), needs ("lit"),
-- dmg ({min, max} | {weapon = x, bonus = n} | {ranged = x, bonus = n}),
-- aura (target debuff), buff (on you), restore (mana {min, max}),
-- selfDmg (shown, not simulated), item (true = consumable / explosive), tip.

local _, ns = ...
ns = ns or {}

local I = "Interface\\Icons\\"

ns.Data = {
	abilities = {
		-- Raptor Strike's on-next-swing logic lives in the engine; this row is its cost and icon.
		raptor = { name = "Raptor Strike", icon = I .. "Ability_MeleeDamage", mana = 40, cd = 6, weave = true,
			tip = "Next swing +70 damage. Off the GCD, 6 s. Can be queued walking in." },
		kick = { name = "Strider Kick", icon = I .. "Ability_Hunter_Pet_TallStrider", mana = 40, cd = 8, gcd = true, range = "melee",
			weave = true, dmg = { weapon = 1.0 }, tip = "100% weapon damage and +30% run speed for 3 s." },
		mongoose = { name = "Mongoose Bite", icon = I .. "Ability_Hunter_SwiftStrike", mana = 26, cd = 5, gcd = true,
			range = "melee", weave = true, needs = "lit", dmg = { weapon = 1.0, bonus = 57 },
			tip = "Only while Expose Prey is up: your melee and ranged attacks (Auto Shot too) on a target with Hunter's Mark have a 10% chance to allow it for 10 s." },
		wingclip = { name = "Wing Clip", icon = I .. "Ability_Rogue_Trip", mana = 32, gcd = true, range = "melee",
			weave = true, dmg = { 50, 50 }, tip = "Filler: only if Strider Kick is more than 1.5 s away." },
		immolation = { name = "Immolation Trap", icon = I .. "Spell_Fire_FlameShock", mana = 98, cd = 30, gcd = true,
			range = "melee", aura = { key = "immolation", dur = 15, tick = 3, tickDmg = 190 },
			tip = "Place it in melee: 5 fire ticks over 15 s." },
		serpent = { name = "Serpent Sting", icon = I .. "Ability_Hunter_Quickshot", mana = 230, gcd = true,
			range = "ranged", aura = { key = "serpent", dur = 15, tick = 3, tickDmg = 160 },
			tip = "Keep it up: 15 s, 5 ticks." },
		arcane = { name = "Arcane Shot", icon = I .. "Ability_ImpalingBolt", mana = 189, cd = 5.7, gcd = true,
			range = "ranged", dmg = { 280, 280 }, tip = "280 + 15% RAP arcane. 5.7 s with Improved Arcane Shot 1." },
		multi = { name = "Multi-Shot", icon = I .. "Ability_UpgradeMoonGlaive", mana = 239, cd = 6, cdGroup = "aimedmulti",
			gcd = true, cast = 0.5, hasted = true, range = "ranged", dmg = { ranged = 1.0, bonus = 9 },
			tip = "0.5 s cast. Shares its 6 s cooldown with Aimed Shot. Auto Shot keeps going." },
		aimed = { name = "Aimed Shot", icon = I .. "INV_Spear_07", mana = 310, cd = 6, cdGroup = "aimedmulti",
			gcd = true, cast = 2.0, hasted = true, range = "ranged", dmg = { ranged = 1.0, bonus = 359 },
			tip = "2 s cast; Auto Shot keeps firing through it. Normal weave only." },
		rapidfire = { name = "Rapid Fire", icon = I .. "Ability_Hunter_RunningShot", mana = 100, cd = 300,
			buff = "rapidfire", tip = "+40% ranged and melee haste for 15 s. Off the GCD, 5 min." },
		mark = { name = "Hunter's Mark", icon = I .. "Ability_Hunter_SniperShot", mana = 60, gcd = true,
			range = "thrown", maxRange = 100, aura = { key = "mark", dur = 120 },
			tip = "+143 RAP against the target for 2 min; lets Expose Prey proc." },

		-- Consumables (off the GCD). Potions share 120 s; Demonic Rune has its own 120 s.
		manapot = { name = "Major Mana Potion", icon = I .. "INV_Potion_76", cd = 120, cdGroup = "potion", item = true,
			restore = { 1350, 2250 }, tip = "1350-2250 mana. Shares the potion cooldown." },
		rune = { name = "Demonic Rune", icon = I .. "INV_Misc_Rune_04", cd = 120, item = true,
			restore = { 900, 1500 }, selfDmg = { 600, 1000 }, tip = "900-1500 mana, costs 600-1000 health. Own cooldown." },
		frenzy = { name = "Major Frenzy Potion", icon = I .. "INV_Potion_41", cd = 120, cdGroup = "potion", item = true,
			buff = "frenzy", tip = "+80 AP and RAP for 30 s. Shares the potion cooldown with mana potions." },
		healpot = { name = "Major Healing Potion", icon = I .. "INV_Potion_54", cd = 120, cdGroup = "potion", item = true,
			tip = "Heals 1050-1750. Shares the potion cooldown (so it costs you a mana potion)." },

		-- Explosives: all share a 60 s cooldown, off the GCD, don't touch the swing timers.
		sapper = { name = "Goblin Sapper Charge", icon = I .. "Spell_Fire_SelfDestruct", cd = 300, cdGroup = "explosive",
			groupCd = 60, item = true, range = "thrown", maxRange = 10, dmg = { 450, 750 }, selfDmg = { 375, 625 },
			tip = "450-750 to enemies within 10 yd of you, 375-625 to you. 5 min, and 60 s for all explosives." },
		ezthro = { ground = true, radius = 5, name = "Ez-Thro Dynamite II", icon = I .. "INV_Misc_Bomb_06", cd = 60, cdGroup = "explosive", item = true,
			cast = 1.0, range = "thrown", maxRange = 30, dmg = { 213, 287 }, tip = "213-287, 1 s cast. What the sim's preset uses." },
		dynamite = { ground = true, radius = 5, name = "Dense Dynamite", icon = I .. "INV_Misc_Bomb_06", cd = 60, cdGroup = "explosive", item = true,
			cast = 1.0, range = "thrown", maxRange = 30, dmg = { 340, 460 }, tip = "340-460, 1 s cast (Engineering 250)." },
		grenade = { ground = true, radius = 3, name = "Thorium Grenade", icon = I .. "INV_Misc_Bomb_08", cd = 60, cdGroup = "explosive", item = true,
			cast = 1.0, range = "thrown", maxRange = 45, dmg = { 0, 0 },
			tip = "300-500 and a 3 s stun, but bosses are stun-immune, so it does nothing to them." },
	},
	buffs = {
		rapidfire = { dur = 15, haste = 0.40, melee = 0.40 },
		frenzy = { dur = 30 },
	},
}

return ns.Data
