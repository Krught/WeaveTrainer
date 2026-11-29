-- WeaveTrainer: step-by-step tutorial. A long untimed drill where each step
-- waits until you've done it. The coach stays on.

local ADDON, ns = ...

local T = {}
ns.Tutorial = T

local function key(a) return ns.UI.KeyLabel(a) end

-- text(eng) -> string; done(eng, st) -> true when the step is complete.
-- st is per-step scratch state.
T.STEPS = {
	{ text = function() return "Welcome! You stand at the |cffffd100shooting spot|r, just past the red dead zone. Watch the Auto Shot bar: stand still and it fires." end,
		done = function(e) return e.st.shots >= 1 end },
	{ text = function() return ("Auto Shot just fired. |cff40ff40Walk in now|r: hold %s. Every moment you wait here is lost bow time."):format(key("fwd")) end,
		done = function(e) return e.dist <= e.s.meleeRange end },
	{ text = function(e)
			if e.s.weaponToggle ~= "manual" then return ("You're in melee: auto-swap started your attack. Press %s for Raptor Strike on this swing (it can be queued on the way in)."):format(key("raptor")) end
			return ("You're in melee. Press your |cffffd100melee macro|r (%s): Raptor Strike + start attack. (Next time press it on the way in.)"):format(key("startattack")) end,
		done = function(e) return e.st.melee >= 1 end },
	{ text = function() return ("Swing landed! |cffff8020Walk out now|r: hold %s, through the dead zone."):format(key("back")) end,
		done = function(e) return e.dist >= e.s.minRange end },
	{ text = function(e)
			if e.s.weaponToggle ~= "manual" then return "Past the dead zone: auto-swap turned Auto Shot back on. Stop at the gold line." end
			return ("Past the dead zone. Your melee attack turned Auto Shot off: press |cff5aa5ffAuto Shot|r (%s), and stop at the gold line."):format(key("autoshot")) end,
		done = function(e) return e.autoShotOn and not e.moving end },
	{ text = function() return "Stand still while the bow winds up (the dark end of the Auto Shot bar). Moving now restarts it." end,
		done = function(e) return e.st.shots >= 2 end },
	{ text = function() return "That's one weave. Now do 3 more on your own: follow the big cue (GO IN / GO OUT) and the sound." end,
		done = function(e, st)
			st.base = st.base or e.st.weaves
			return e.st.weaves - st.base >= 3
		end },
	{ text = function() return "Done! The score counts wasted time: late starts, extra steps, waiting in melee, late Auto Shots. Try a drill, the Challenges, or the full rotation (Mode)." end,
		done = function() return false end, last = true },
}

function T.Start()
	local UI = ns.UI
	ns.Overlay.HideAll()
	T.step, T.state, T.active = 1, {}, true
	UI.challenge = nil
	UI:NewEngine({ duration = 600, encounter = "dummy", mode = "weave" })
	UI:StartDrill()
	UI:RefreshButtons()
end

function T.Stop()
	T.active = false
end

-- Called every frame by the UI while the tutorial is on. Returns the text to show.
function T.Update(eng)
	if not T.active then return nil end
	if not eng.running then T.active = false; return nil end
	local step = T.STEPS[T.step]
	if not step.last and step.done(eng, T.state) then
		T.step, T.state = T.step + 1, {}
		ns.Extras.Sound("ATTACK")
		step = T.STEPS[T.step]
	end
	if step.last then
		T.doneAt = T.doneAt or GetTime()
		if GetTime() - T.doneAt > 8 then eng:Finish(); T.active = false end
	else
		T.doneAt = nil
	end
	return ("|cffffd100Tutorial %d/%d|r  %s"):format(T.step, #T.STEPS, step.text(eng))
end
