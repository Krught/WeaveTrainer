# Weave Trainer

A minigame addon for WoW Forever, made because Forever has no training dummies. You practise hunter melee weaving and the full Survival-weave rotation against a simulated target, inside the game, anywhere: in a city, or on a flight path (it pops up at flight masters). It scores the **time you waste**, not DPS.

## Install

Copy the `WeaveTrainer` folder into your Forever client's `Interface\AddOns\` folder, then `/reload`. Open it with `/weave` (or `/wt`), the minimap button, or a key you set in WoW's Key Bindings menu (AddOns > Weave Trainer).

If it shows as out of date, tick "Load out of date AddOns", or set `## Interface:` in `WeaveTrainer.toc` to the number `/dump select(4, GetBuildInfo())` prints.

## The window

- **The view**: your character (your real model) and the target on a lane. **Four camera views plus Custom** (the button in the view's corner, **V**, or `/weave view 0|90|180|270|custom`): behind you, from your left side, from the boss's side, and from your right side. The side views show the whole lane from the boss to past the shooting spot, so you can see exactly where you stand. **Custom** orbits around you: right-drag the view in any camera view to switch to it, left-drag orbits too once you're in it, and the mouse wheel zooms (unless you've bound the wheel to something). It remembers where you left it. The ground is coloured: melee (green), dead zone (red), shooting spot (gold), range (blue).
- **On the target** (bottom left of the view): Hunter's Mark, Serpent Sting and Immolation Trap with the time left on each. Hunter's Mark turns red in its last 10 s (time to refresh it) and shows greyed out as "none" when the target isn't Marked (no Expose Prey procs). Hover an icon for details. It works in replays and while watching the bot too.
- **Last pressed** (just above it): the buttons you pressed last as icons, newest on the left, sliding right and fading after about 5 s. A cast shows when it starts (crossed out if interrupted), Raptor Strike when you queue it. Walking in or out shows once per walk (**IN** green, **OUT** blue), not once per step. It works in replays, the bot and the WoWSims run too; Settings > Display hides it.
- **The cue**: what to do now (GO IN / ATTACK / MELEE GCD FIRST / GO OUT / STOP / AUTO SHOT / STAND STILL / MOVE CLOSER / STEP BACK / STAY OUT), with the key to press. In the full rotation, "Next:" shows the next spell.
- **Bars**: Auto Shot (the dark end is the windup: stand still), melee swing, mana. A **position bar** shows you and the perfect "ghost" from above, and the timeline shows the next 6 seconds of shots and swings.
- **Swing timers**: the Auto Shot bar uses your hasted ranged speed (Rapid Fire included) with the windup as its last part, and flashes orange when a melee swing restarts it. Three styles, as in Appel Swings Forever: fill with an Auto Shot line and windup zone, two phases (a white bar drains while you may move, the fill grows while you must stand still), or two bands meeting when Auto Shot fires. **Pre-move** (also from Appel): your movement reaches the server one latency later, so the last *latency* of the windup is shaded green on the bar and its text reads "move now (pre-move)": you can start walking in then and the shot still goes off. It follows your latency setting (or your real ping) and can be turned off in Settings > Drill. The melee bar uses your hasted two-hander speed. In the full rotation a GCD bar shows the 0.4 s spell queue window.
- **Range readout and dead-zone meter** (rebuilt from Appel Swings Forever's own code, `Bands.lua`): one box showing the band you're in, its colour carrying the distance (green Melee, dark red Dead zone, then 15 / 20 / 25 / 30 / 35 yd from orange through amber and teal to blue, violet Max range, grey Out of range), or your yards. In the dead zone the box becomes Appel's meter: a row of blocks (about one per 9 px, 2 px apart) on a dark background, empty where Auto Shot stops reaching and filling as you close in, full at melee. The front block lights part-way, colours run from the dead-zone colour to the melee colour, and the three blocks behind the front are a little brighter, so you can see which way you're going. Options: blocks or a solid bar, gradient or one colour. A line above it reads e.g. "2.7 yd to Auto Shot · 4.0 yd to melee".
- **Cast bar**: Multi-Shot, Aimed Shot and thrown explosives, with the spell queue window shaded.
- **Action bars**: the drill shows on **your real action bars**, and on extra bars in the window (see below). Hover any button for what it does and its key, or click it.
- **Your character** plays combat animations: running, a two-hander swing (or polearm/staff swing) when your swing lands, drawing and firing your bow (or gun) through the Auto Shot windup, a ready stance in melee or at range, and a cast for throws. Settings > Display can turn them off. If this client's model frame can't draw weapons, you'll see the stances without the weapon in hand.
- **Nothing under the view** before or during a drill: the wasted-time breakdown is only in the report at the end, and the view is taller instead. Settings > Drill can show it (small, in the view's corner) while you play; free mode shows its rolling average there. The per-weave messages over the view still tell you clean or not.
- **Buttons**: Start/Pause, **End** (stop now and get the report for what you've played), **Restart** (throw this drill away and start it again; Backspace by default), **Watch** (the bot plays the drill, see below), drill length (30 s to 5 min, or **Free**), Mode (Weaving / Rotation), Encounter (Dummy / Boss / Drifting), Coach, Keybinds, Macros, Bars, Settings, Challenges, WoWSims (import a sim log), Replay (with History inside).
- Drag to move it; drag the corner grip to resize it (double-click the grip to reset).

New? Type `/weave tutorial`: it walks you through a weave step by step.

## Modes and encounters

- **Free mode** (drill length: Free): no timer, keep weaving until you press End. Under the view it shows your **last 10 weaves** (grade, average wasted time, how many were clean, skipped), whether you're getting better or worse than the 10 before, and the whole session's grade. The ghost plays alongside you the whole time; the replay keeps the last 10 minutes.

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

## Action bars

**On your real action bars** (on by default; **Bars** panel): while the trainer is open, every one of your real action buttons that holds a trainer spell, consumable or macro shows the drill instead of the game:
- **Cooldowns:** Raptor Strike's, the global cooldown, potions, explosives.
- **Tints:** blue when you haven't enough mana, red when you're out of range or too close.
- **Highlights:** the coach's glow, a highlight on what's queued, and a light on what's switched on (attack, Auto Shot, Hunter's Mark).
- **Clicking** a button does the drill action, not the real spell.

Your keys go to the trainer while a drill runs, so pressing Strider Kick puts *your* Strider Kick button on cooldown. It works with the default bars, Bartender4, Dominos and ElvUI. A game macro counts if the trainer has a macro with the same name (copy it with **From game**), or if it casts a trainer spell. The overlays go away when you close the window or enter combat.

**Extra bars** in the window: four bars of six buttons (three shown at first, where the ability grid used to be). In the **Bars** panel:
- **Filling them:** drag any action or macro from the palette onto a bar. Drag between buttons to swap them, or off a bar to clear one.
- **Moving them:** drag a bar by its handle (the strip on its left).
- **Show or hide** each bar, **lock** them (then hold Shift to drag), or **reset** them.

Macros are kept on a bar by name, so renaming one keeps it there. **Attack** (auto melee on/off, like the game's Attack spell) is in the palette and in Keybinds.

## Controls and keybinds

Everything is rebindable in **Keybinds** (pages with < >): two keys per action, modifiers and the mouse wheel work.

**Finding your WoW keybinds** (automatic each time the window opens; Settings > Addon turns that off; **Find my keybinds** in Keybinds, or `/weave findkeys`, searches again). For every ability it looks for:
1. a key bound straight to the spell;
2. the key of the action button it's on: the default bars, Bartender4, Dominos or ElvUI, consumables included;
3. a macro of yours on a bar that casts it. That macro is copied into the trainer with its key.

It also finds your movement keys. A key it finds is taken off whatever trainer action had it.

**Keys you set yourself** in Keybinds are kept and marked *(yours)*; Shift-click Find (or `/weave findkeys all`) replaces those too.

**What it couldn't find** is listed under the buttons, and those rows are marked *(not found)* so you can set them by hand. Grey means it still has a trainer key, orange means it has none. It searches again when you change your bindings or bars while the window is open.

**Standing sideways**: your **turn left/right** (A/D) and **strafe left/right** keys move you along the lane too. The **Left = in / Left = out** button in the view's corner (or Settings > Drill, or a key you bind to "Swap sideways") says which way is toward the target. **Turn keys** turn you a quarter (half your turn time), you run at full speed, and you turn back to face the target before you can shoot or swing: between backpedalling (slow) and turning right around (a half turn each way). **Strafe keys** don't turn you at all: you sidestep in or out at full speed with the target still in front of you, and can shoot and swing while you move. Finding your keybinds picks up your turn and strafe keys as well as forward and back.

Defaults: W/S move in/out, A/D turn (sideways), 1 Melee macro, 2 Shoot macro, 3 Strider Kick, 4 Mongoose Bite, F Wing Clip, Q Immolation Trap, 5 Serpent Sting, 6 Arcane Shot, 7 Multi-Shot, 8 Aimed Shot, 9 Rapid Fire, 0 Hunter's Mark, Shift-1 mana potion, Shift-2 Demonic Rune, Shift-3 Sapper, Shift-4 Ez-Thro Dynamite II, Shift-6 Frenzy Potion, Space start/pause, Backspace restart, V camera view. End drill is unbound by default. Keys are only captured during a drill.

## Macros

**Macros** (or `/weave macros`): up to 8 macros, 255 characters each, two keys each. One press runs every line, with only what a Classic-client macro can do:

- `/cast` and `/use` any of the spells and items above, and `Attack`. `!Auto Shot` turns it on without toggling it off.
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
| Run speed | yours (7 yd/s normally), +30% for 3 s after Strider Kick. Backpedal 4.5 yd/s, or turn and run (turning takes 0.25 s each way, and you must face the target to shoot or swing). |
| Weapons and run speed | your equipped bow/gun speed and ranged haste, two-hander speed and run speed, read when each drill starts. Settings > Rules > "The values below" uses your own numbers instead (defaults: 3.1 s rifle, 15% haste, 3.8 s two-hander, 7 yd/s) |
| Auto Shot | 0.5 s windup / haste; moving restarts it; a held shot retries every 0.5 s |
| A melee swing | restarts the Auto Shot timer; starting the windup turns melee attack off |
| Raptor Strike | next swing +70, off the GCD, 6 s; can be queued walking in |
| Mongoose Bite | lit by Expose Prey: each melee or ranged attack (swings, Auto Shots, Raptor Strike, Strider Kick, Wing Clip, Arcane / Multi / Aimed Shot, Serpent Sting) on a target with Hunter's Mark has a 10% chance; it lasts 10 s and the bite uses it up |
| Spell queue | a GCD spell pressed in the last 0.4 s of the GCD goes off right after |
| Mana | your real character's mana and in-combat regen by default, or custom stats and buffs (Settings > Character). MP5 always; spirit regen only after 5 s without spending mana |
| Cooldown groups | potions share 120 s; Demonic Rune has its own 120 s; explosives share 60 s (Sapper also 5 min); Multi-Shot and Aimed Shot share 6 s |
| Latency | your real ping delays your presses (Settings > Drill); with Pre-move on, you can start moving that long before Auto Shot fires |

**Settings** has five tabs: Drill (mode, rotation, encounter, target size, turning, latency, melee/Auto Shot toggling, wasted time while playing, Hunter's Mark always on), Display (world colours on the ground on/off, yards readouts on/off, range readout on/off, readout shows yards or band, dead-zone meter on/off, blocks or solid bar, gradient, Auto Shot bar style, swing timer text, ghost, character combat animations: turn the helpers off to practise judging distance yourself), Rules (weapons, haste and run speed, by default from your equipped gear, and game rules; **My character** copies your gear into the values), Character (mana, below), and Addon (coach, sound, flight popup, reading your character, live mode, guild sharing, minimap button). `/weave set <name> <value>` and `/weave rules` work too.

## Mana: your character or custom (Settings > Character)

- **My real character** (default): your current max mana and **in-combat** regen, read when a drill starts (out of combat): gear, talents and whatever buffs you have on. The game's "while casting" regen is your MP5, which is all you get inside the five-second rule; the rest of your normal regen is spirit regen, which only comes back after 5 s without spending mana.
- **Custom**: your Intellect, Spirit and MP5 from gear, plus buffs: Arcane Intellect (+31 Int), Mark of the Wild (+16 all), Songflower (+15 all), Divine Spirit (+40 Spi), Spirit of Zanza (+50 Spi), Blessing of Wisdom (+40 MP5), Mana Spring Totem (+25 MP5), Mageblood (+12) or Greater Mageblood (+20 MP5), Flask of Distilled Wisdom (+2000 mana). Buff values come from Forever's spell data. Mana = 1440 + 15 per Intellect; spirit regen = 6.25 + Spirit/8 per second (the WoWSims Forever formulas).

The tab shows what the next drill will use.

## Scoring: wasted time

| Waste | Counted as |
|---|---|
| Walk-in delay | Auto Shot fired and you hadn't started walking in |
| Walk-out delay | your swing landed and you stood still (unless the coach asked you to use a melee GCD first) |
| Extra steps | yards beyond spot → melee → spot, at your run speed (movement the boss forces on you doesn't count) |
| Melee wait | standing in melee before your swing, beyond what your swing timer forced |
| Auto Shot delay | the shot came later than it could have |

Grade by wasted time per Auto Shot cycle: **S** ≤ 0.125 s, **A** ≤ 0.375 s, **B** ≤ 0.75 s, **C** ≤ 1.25 s (about what the Forever hunter wiki calls a clean weave for a real player). Skipped weaves cost 4 points and mechanic hits 5. In the full rotation the score is 60% weaving and 40% rotation (how much of the time your GCD was busy when something was ready). Time out of mana is shown too.

After a drill: a breakdown, a tip for your biggest leak, your clean-weave streak, your **three worst weaves** (click one to watch it in the replay), and **Replay**.

## Watch the bot and replays

Both play back in the trainer window itself: your model, the lane, the Auto Shot / swing / GCD bars, the cue and the action bars all show what happened, moment by moment. The buttons under the view become playback controls:

- **Play / Pause** (your Start key), **speed** 0.25x / 0.5x / 1x / 2x, **Exit** (Esc).
- **The strip**: distance over 20 s with the melee and dead zones shaded, blue ticks for Auto Shots, orange for swings (yellow: Raptor Strike), the ghost's line in grey and red bands for weaves that wasted time. Under it, the whole run with your mistakes marked. Click or drag either one to jump.
- **The feed** (in the view, **Feed** hides it): the weave's four steps with the one you're on lit, and "What just happened".

**Watch** (next to Restart, or `/weave watch`): the perfect player plays your current drill (mode, encounter, target size, length), looping with a new run each time until you stop it. The feed says what it does and why. The first time, it stops at every action with an explanation (**Step** turns that back on); **New run** starts over.

**Replay**: your drill against the **ghost**, the perfect player on the same drill (same boss timeline and procs):
- The ghost's mark on the position bar and its line on the strip, and **Ghost: On** shows it as a see-through second character on the lane.
- **View: You / Ghost** switches the whole view to the ghost's run at the same moment (the feed then explains it like the bot).
- **Prev / Next** jump to the weaves that wasted time (and skipped weaves, boss hits). **Stops: On** pauses at each one.
- The feed says what you did against the ghost: "Walked in 0.42 s after the shot (ghost 0.05 s)", "Weave: 0.62 s wasted (walk-in 0.30, extra steps 0.32 (2.2 yd))", "Auto Shot held: you were moving".

Your **last run** and your **best run in each mode** are kept between sessions (the Replay button lists them); their ghost is worked out again when you open them.

## WoWSims import: train against a sim

**WoWSims** (or `/weave import`): in WoWSims Forever, run the sim and use **Export log** on the result, open the file, select all, copy, click the box and paste. It imports by itself once the paste is in; a long log takes a second or two. The import is kept between sessions; **Clear** drops it.

The log becomes a recording like your own drills: where the sim stood (its walks in and out), its Auto Shots (with the haste from Rapid Fire), swings and Raptor Strikes, every spell and item it pressed with the trainer's cooldowns, its mana, Serpent Sting / Immolation Trap / Hunter's Mark, Expose Prey and Strider Kick's run speed. Bow speed, haste, swing speed and max mana are read from the log too. Spells the trainer has no button for (racials, trinkets) are listed but not shown.

- **Watch the sim** (or its row in the Replay list): the sim's run in the window, with the coach explaining it and **Next:** showing what it presses next (lit on the action bars). **Loop** (on by default) starts it again from the top when it ends.
- **Train against: Sim / Bot**: with Sim, the imported run is the ghost. While you play, its mark is on the position bar and **Sim: <ability>** under the coach is what it pressed at that point of the fight. Replays of your drills show it as the ghost (**View: Sim**, its line on the strip, "Walked in 0.42 s after the shot (sim 0.14 s)"). The sim's fight runs on its own clock and procs, so it drifts from yours: use it for the cadence and the priorities, not as a press-for-press script.
- **Compare**: the results screen gets a "vs WoWSims" line, and the import panel compares your last drill with the sim: Auto Shots and swings per minute, the walk-in delay after the shot, time in melee after the swing, time in the dead zone, GCD use, and each ability per minute (long cooldowns as counts).

## Practice

- **Challenges**: Ten in a row, Tidy minute, Never late, Backpedal, Big target, Boss fight, Full rotation, Boom (sapper and mana consumable).
- **History** (in the Replay panel, top right): your last 30 runs as a chart, your best streak, and (opt-in) your guildmates' best scores.
- **Sound cues** for go in / go out / mechanics.

## Live mode (real fights)

When you're a hunter in a real fight, live mode watches your Auto Shots and swings in the combat log and grades each weave (walk-in time beyond the ideal, plus how late the next Auto Shot came). It shows a small movable panel and prints a summary after the fight. `/weave live off` turns it off.

## Slash commands

`/weave` open/close · `watch` (the bot) · `keys` · `macros` · `settings` · `tutorial` · `challenges` · `history` · `replay` · `import` (WoWSims log) · `char` (copy your gear into the custom values) · `live on|off` · `set <rule> <value>` · `rules` · `defaults` · `scale <0.5-2>` · `resetpos` · `view [0|90|180|270|custom]` · `model` (check what your character model can show)
