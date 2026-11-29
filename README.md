# Weave Trainer

A minigame addon for WoW Forever, made because Forever has no training dummies. You practise hunter melee weaving and the full Survival-weave rotation against a simulated target, inside the game, anywhere: in a city, or on a flight path (it pops up at flight masters). It scores the **time you waste**, not DPS.

## Install

Copy the `WeaveTrainer` folder into your Forever client's `Interface\AddOns\` folder, then `/reload`. Open it with `/weave` (or `/wt`), the minimap button, or a key you set in WoW's Key Bindings menu (AddOns > Weave Trainer).

If it shows as out of date, tick "Load out of date AddOns", or set `## Interface:` in `WeaveTrainer.toc` to the number `/dump select(4, GetBuildInfo())` prints.

## The window

- **The view**: behind your character (your real model) looking down a lane at the target. The ground is coloured: melee (green), dead zone (red), shooting spot (gold), range (blue).
- **The cue**: what to do now (GO IN / ATTACK / MELEE GCD FIRST / GO OUT / STOP / AUTO SHOT / STAND STILL / MOVE CLOSER / STEP BACK / STAY OUT), with the key to press. In the full rotation, "Next:" shows the next spell.
- **Bars**: Auto Shot (the dark end is the windup: stand still), melee swing, mana. A **position bar** shows you and the perfect "ghost" from above, and the timeline shows the next 6 seconds of shots and swings.
- **Swing timers**: the Auto Shot bar uses your hasted ranged speed (Rapid Fire included) with the windup as its last part, and flashes orange when a melee swing restarts it. Three styles, as in Appel Swings Forever: fill with an Auto Shot line and windup zone, two phases (a white bar drains while you may move, the fill grows while you must stand still), or two bands meeting when Auto Shot fires. The melee bar uses your hasted two-hander speed. In the full rotation a GCD bar shows the 0.4 s spell queue window.
- **Range readout and dead-zone meter** (rebuilt from Appel Swings Forever's own code, `Bands.lua`): one box showing the band you're in, its colour carrying the distance (green Melee, dark red Dead zone, then 15 / 20 / 25 / 30 / 35 yd from orange through amber and teal to blue, violet Max range, grey Out of range), or your yards. In the dead zone the box becomes Appel's meter: a row of blocks (about one per 9 px, 2 px apart) on a dark background, empty where Auto Shot stops reaching and filling as you close in, full at melee. The front block lights part-way, colours run from the dead-zone colour to the melee colour, and the three blocks behind the front are a little brighter, so you can see which way you're going. Options: blocks or a solid bar, gradient or one colour. A line above it reads e.g. "2.7 yd to Auto Shot · 4.0 yd to melee".
- **Cast bar**: Multi-Shot, Aimed Shot and thrown explosives, with the spell queue window shaded.
- **Ability grid**: hover any icon for what it does and its key, or click it.
- **Your character** plays combat animations: running, a two-hander swing (or polearm/staff swing) when your swing lands, drawing and firing your bow (or gun) through the Auto Shot windup, a ready stance in melee or at range, and a cast for throws. Settings > Display can turn them off. If this client's model frame can't draw weapons, you'll see the stances without the weapon in hand.
- **While you play** the wasted-time breakdown is hidden. It's in the report at the end (Settings > Drill turns it back on). The per-weave messages over the view still tell you clean or not.
- **Buttons**: Start/Pause, **End** (stop now and get the report for what you've played), **Restart** (throw this drill away and start it again; Backspace by default), drill length (30 s to 5 min, or **Free**), Mode (Weaving / Rotation), Encounter (Dummy / Boss / Drifting), Coach, Keybinds, Macros, Settings, Challenges, Tutorial, History, Replay.
- Drag to move it; drag the corner grip to resize it (double-click the grip to reset).

New? Click **Tutorial**: it walks you through a weave step by step.

## Modes and encounters

- **Free mode** (drill length: Free): no timer, keep weaving until you press End. Under the view it shows your **last 10 weaves** (grade, average wasted time, how many were clean, skipped), whether you're getting better or worse than the 10 before, and the whole session's grade. The ghost covers the first 10 minutes; the replay keeps the first hour.

- **Weaving**: Auto Shot, your melee swing, Raptor Strike, Strider Kick, Mongoose Bite, Wing Clip, Hunter's Mark.
- **Full rotation**: adds Serpent Sting, Arcane Shot, Multi-Shot, Aimed Shot, Rapid Fire and Immolation Trap, plus **mana**, **consumables** (Major Mana Potion, Demonic Rune, Major Frenzy Potion, Major Healing Potion) and **explosives** (Goblin Sapper Charge, Ez-Thro Dynamite II, Dense Dynamite, Thorium Grenade). Choose the guide's **Max weave** or **Normal weave** in Settings.
- **Boss**: Flame Breath (stay out of melee), Wing Buffet (knockback) and repositioning, with warnings.
- **Drifting**: the target keeps moving, so you keep finding the spot again.
- **Target size**: player-sized, boss or large (melee 7 yd, shots from 13.67 yd).

## Throwing explosives

Dynamite and grenades are ground-targeted like in the game: press the key and a circle follows your mouse on the lane. Left-click to throw, right-click or Esc to cancel. Green means it will hit the boss, yellow means it won't reach the boss, red means out of throwing range. A throw only hurts the boss if its circle reaches the boss's hitbox. The Goblin Sapper Charge goes off around you (10 yd), and it hurts you too.

## Melee / Auto Shot toggling (Settings > Drill)

| Option | What happens |
|---|---|
| **Manual** (default) | Melee attack and Auto Shot only change when you press them: your melee macro (`/startattack`, Raptor Strike) turns melee on and Auto Shot off, and your Auto Shot key turns it back on, as in the game with auto-swap off. |
| **Auto-swap** | The game's Auto Attack/Auto Shot option: walking into melee range starts your melee attack, and walking back into Auto Shot range turns Auto Shot on. "Auto-swap delay" (Rules) adds a pause before each switch if you want to test what a slow switch costs. |
| **Both always on** | Simplified: nothing turns off. |

**Research behind it:**
- **The Forever hunter guide** ([Set up your UI](https://toxickevinferm.github.io/hunter-guide/guide/#play)) says to *turn off* the combat setting that swaps between Auto Attack and Auto Shot when you change range, because "it can delay both your next swing and your next shot". It recommends macros instead.
- **The Warcraft Wiki** ([Auto Shot](https://warcraft.wiki.gg/wiki/Auto_Shot)) says a Burning Crusade (BC) patch added that option. Turned off, the game stops switching between ranged and melee attack when your range changes.
- **WoWSims Forever** (`sim/core/attack.go`, `sim/hunter/start_attack_test.go`) models it:
  - Starting a ranged auto turns the melee attack off.
  - Walking in without starting the attack starts it on arrival.
  - Starting the attack on the way in only matters for an off-hand's half swing, and a two-hander has no off hand.
- **Your report compares them:**
  - With Manual, the report shows how long you stood with melee or Auto Shot switched off when it was needed. That is the time auto-swap would have saved you.
  - With Auto-swap, it shows how many switches it made.
  - Either way, it shows your best score with the other setting. Best scores are kept separately for each setting.

Practise with Manual: that's how you'll play in the game.

## Hunter's Mark

Expose Prey, which lights Mongoose Bite, only procs on a Marked target. So Hunter's Mark is part of weaving drills too: the target starts unmarked, press Mark (0) and keep it up (2 min). Its icon glows when it needs doing. **Settings > Drill > Hunter's Mark on the boss: Always on** keeps it up for you, as when another hunter or the raid handles it.

## Controls and keybinds

Everything is rebindable in **Keybinds** (pages with < >): two keys per action, modifiers and the mouse wheel work. **Import my WoW keybinds** copies your real movement keys and the keys of the spells, consumables and explosives on your default action bars. If one of them is a macro, the macro itself is copied into the trainer.

Defaults: W/S move in/out, 1 Melee macro, 2 Shoot macro, 3 Strider Kick, 4 Mongoose Bite, F Wing Clip, Q Immolation Trap, 5 Serpent Sting, 6 Arcane Shot, 7 Multi-Shot, 8 Aimed Shot, 9 Rapid Fire, 0 Hunter's Mark, Shift-1 mana potion, Shift-2 Demonic Rune, Shift-3 Sapper, Shift-4 Ez-Thro Dynamite II, Shift-6 Frenzy Potion, Space start/pause, Backspace restart. End drill is unbound by default. Keys are only captured during a drill.

## Macros

**Macros** (or `/weave macros`): up to 8 macros, 255 characters each, two keys each. One press runs every line, with only what a Classic-client macro can do:

- `/cast` and `/use` any of the spells and items above. `!Auto Shot` turns it on without toggling it off.
- Conditions: `[mod]`, `[mod:shift/ctrl/alt]`, `[nomod]`, several `[..][..]` groups, `;` alternatives.
- Targets for throws: `[@player]` (at your feet) and `[@cursor]` (where your mouse points on the lane). Without one, the throw asks where, like clicking the item.
- `/castsequence [conditions] reset=N Spell A, Spell B` (moves on when a step succeeds).
- `/startattack`, `/stopattack`, `/stopmacro [conditions]`.
- `#showtooltip`, `/targetenemy`, `/petattack`, `/stopcasting` and similar are accepted and do nothing here.
- Like the game: one global-cooldown spell per press, a spell on cooldown fails (Raptor Strike on cooldown won't start your attack: that's what `/startattack` is for), and errors from other lines are hidden if the macro did something.

**Copy to and from your game macros** (out of combat):
- **From game** lists your game macros (account and character). Hover to see one in full, click to copy it in. If it's on one of your default action bars, its key comes too. A macro with the same name is updated. When all 8 slots are full, it replaces the selected one.
- **To game** saves the selected macro to your game macros and opens the game's macro window (`/macro`) on it. A game macro with the same name is updated; otherwise it's a new account macro (Shift-click for a character macro). It gets the question-mark icon, which you can change in `/macro`. Drag it to a bar to use it.

The editor explains each line (simulated, ignored, or not understood). Examples:

```
#showtooltip
/use [@player] Dense Dynamite
```
```
/cast [mod:shift] Strider Kick; Raptor Strike
/startattack
```

## The rules (WoWSims Forever, SV Weave preset)

| | Default |
|---|---|
| Melee / Auto Shot from | 5 / 11.67 yd (boss). The 8 yd tooltip range is between hitbox edges. |
| Run speed | 7 yd/s, +30% for 3 s after Strider Kick. Backpedal 4.5 yd/s, or turn and run (turning takes 0.25 s each way, and you must face the target to shoot or swing). |
| Weapons | 3.1 s rifle with 15% ranged haste, 3.8 s two-hander |
| Auto Shot | 0.5 s windup / haste; moving restarts it; a held shot retries every 0.5 s |
| A melee swing | restarts the Auto Shot timer; starting the windup turns melee attack off |
| Raptor Strike | next swing +70, off the GCD, 6 s; can be queued walking in |
| Mongoose Bite | lit by Expose Prey: each melee or ranged attack (swings, Auto Shots, Raptor Strike, Strider Kick, Wing Clip, Arcane / Multi / Aimed Shot, Serpent Sting) on a target with Hunter's Mark has a 10% chance; it lasts 10 s and the bite uses it up |
| Spell queue | a GCD spell pressed in the last 0.4 s of the GCD goes off right after |
| Mana | 4245, 97 MP5, spirit regen outside the five-second rule (the sim's raid-buffed character) |
| Cooldown groups | potions share 120 s; Demonic Rune has its own 120 s; explosives share 60 s (Sapper also 5 min); Multi-Shot and Aimed Shot share 6 s |
| Latency | your real ping delays your presses (Settings > Drill) |

**Settings** has four tabs: Drill (mode, rotation, encounter, target size, turning, latency, melee/Auto Shot toggling, wasted time while playing, Hunter's Mark always on), Display (world colours on the ground on/off, yards readouts on/off, range readout on/off, readout shows yards or band, dead-zone meter on/off, blocks or solid bar, gradient, Auto Shot bar style, swing timer text, ghost, character combat animations: turn the helpers off to practise judging distance yourself), Rules (weapons, haste, run speed, mana and game rules, plus **My character**, which reads your weapons, haste, run speed and mana), and Addon (coach, sound, flight popup, reading your character, live mode, guild sharing, minimap button). `/weave set <name> <value>` and `/weave rules` work too.

## Scoring: wasted time

| Waste | Counted as |
|---|---|
| Walk-in delay | Auto Shot fired and you hadn't started walking in |
| Walk-out delay | your swing landed and you stood still (unless the coach asked you to use a melee GCD first) |
| Extra steps | yards beyond spot → melee → spot, at your run speed (movement the boss forces on you doesn't count) |
| Melee wait | standing in melee before your swing, beyond what your swing timer forced |
| Auto Shot delay | the shot came later than it could have |

Grade by wasted time per Auto Shot cycle: **S** ≤ 0.125 s, **A** ≤ 0.375 s, **B** ≤ 0.75 s, **C** ≤ 1.25 s (about what the Forever hunter wiki calls a clean weave for a real player). Skipped weaves cost 4 points and mechanic hits 5. In the full rotation the score is 60% weaving and 40% rotation (how much of the time your GCD was busy when something was ready). Time out of mana is shown too.

After a drill: a breakdown, a tip for your biggest leak, your clean-weave streak, and **Replay**, which shows your distance over time against the perfect ghost, with every shot, swing, spell, item and mechanic marked.

## Practice

- **Challenges**: Ten in a row, Tidy minute, Never late, Backpedal, Big target, Boss fight, Full rotation, Boom (sapper and mana consumable).
- **History**: your last 30 runs as a chart, your best streak, and (opt-in) your guildmates' best scores.
- **Sound cues** for go in / go out / mechanics.

## Live mode (real fights)

When you're a hunter in a real fight, live mode watches your Auto Shots and swings in the combat log and grades each weave (walk-in time beyond the ideal, plus how late the next Auto Shot came). It shows a small movable panel and prints a summary after the fight. `/weave live off` turns it off.

## Slash commands

`/weave` open/close · `keys` · `macros` · `settings` · `tutorial` · `challenges` · `history` · `replay` · `char` (use your character) · `live on|off` · `set <rule> <value>` · `rules` · `defaults` · `scale <0.5-2>` · `resetpos`

## Not confirmed for Forever (so they're settings)

The dummy's real size, whether a held Auto Shot retries every 0.5 s (the wiki) or as soon as you stop (the sim), and where Dark Rune / Juju Flurry stand (they aren't in Forever's data, so they aren't included). Damage numbers are approximate: the score doesn't use them.

## Files

`Data.lua` spells and items · `Engine.lua` simulation, scoring, coach, ghost · `UI.lua` window · `Keybinds.lua` · `Macros.lua` · `Settings.lua` · `Panels.lua` history, challenges, replay · `Tutorial.lua` · `Stats.lua` your character · `Extras.lua` minimap, key bindings, sounds, history, guild · `Live.lua` live mode · `Core.lua` saved variables, flight popup, slash commands · `Bindings.xml`
