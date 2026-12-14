# RXP SmartSkip

A companion addon for **RestedXP Guides** (WoW Forever, Classic Era, and TBC Anniversary) that detects when you're outleveling your current guide — including your **Rested XP** — and helps you trim off-route detours, missing-quest dead ends, and outleveled filler **without breaking quest chains or future guide prerequisites**.

Requires [RestedXP Guides](https://www.curseforge.com/wow/addons/restedxp-guide) v4.11.43+ and [QuestieDB](https://www.curseforge.com/wow/addons/questiedb).

## Features

- **Level Curve + Rested XP Projection**
  - Tracks your live level + XP against the current RestedXP guide's expected level curve (from `.xp` checkpoints and guide level brackets) plus your projected Rested XP bonus.
- **Smart Detour & Chain Safety**
  - Evaluates upcoming quests by actual world-yard detour distance, `#optional` / `#loop` tags, green quest level, and collect/RNG objectives.
  - Protects **3+ quest chains** (via QuestieDB + RXP handoffs), **class/essential/utility steps** (flight paths, trainers, hearth, Cozy Sleeping Bag, mount/pet/totem quests), **ready-to-turn-in quests**, **almost-done quests** (`>= 70%` or `<= 2` left), and **zero-detour overlaps**.
- **Color-Coded RestedXP Step Cards**
  - Directly tints RestedXP V2 (and V1) active/sticky cards and step-list cards with zero edits to RestedXP:
    - **Navy (Default):** Core route, chains, flight paths, ready turn-ins
    - **Teal:** "Along the way" bonus / passive `#completewith` sticky quests (great if convenient, don't go out of your way)
    - **Amber / Gold:** Skip candidates (detours, grind loops, optional/green filler)
    - **Red / Crimson:** Missing-quest / orphan steps (quest not in your log and prereq missing — never fly across a zone for nothing!)
    - **Green:** Already marked skipped
- **Outleveled Guide Detection + Next-Guide Bridge & Express Mode**
  - When `+2.0 Lv` ahead (or past the guide's max level), peeks into the next 3 guides in your category to detect every carry-over chain prerequisite and flight path.
  - **Express Mode** turns all *self-contained local quests* amber while keeping only next-guide bridge chains, flight paths, ready turn-ins, and essential steps navy — and offers a 1-click **`Next ->`** jump once 0 bridge items remain.
- **Orphan / Missing-Quest Detection**
  - Flags `.complete` / `.turnin` steps (and blocked follow-up `.accept` steps via QuestieDB) for quests you don't have in your log, with a 1-click **`Skip ->`** button on the bar.
- **Dualbox / Party Sync**
  - Syncs effective ahead-of-curve status (capped to the trailing party member) and skipped quest IDs across your party automatically, and stacks cleanly underneath `RXP_DualBox_Forever`'s sync bar.
- **Advisor Mode by Default + Optional Auto-Skip**
  - Safe 1-click Advisor Mode out of the box; right-click the bar (or `/rxpskip auto`) to enable automatic skipping of pure skipped/detour steps.

## Slash Commands

- `/rxpskip` — Toggle the Advisor Drawer
- `/rxpskip auto` — Toggle Auto-Skip mode
- `/rxpskip express` — Toggle Outleveled Express Mode
- `/rxpskip chains` — Toggle protection of 3+ quest chains (on by default)
- `/rxpskip next` — Load the next guide in your category
- `/rxpskip cards` — Toggle RXP step card color tinting
- `/rxpskip dock` — Toggle docking to the RestedXP guide window
- `/rxpskip status` — Print current level curve & candidate summary
- `/rxpskip reset` — Clear skipped/kept quest overrides for this character
