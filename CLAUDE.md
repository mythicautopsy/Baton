# Baton

Renamed to Baton on 2026-12-25 (was Paymaster, then Ingot, then Drumroll) when the raid bar (ready check, pull, markers, loot method) was added: a name for loot plus raid leading ("the conductor runs the show"). Also taken: Gavel, Steward, WarHorn, Marshal (Loot Marshal), Muster, Cadence, Quartermaster. Taken there, so avoid: Rolls (/rolls), RollCall, Roll Out, RollFlow, RollFrames, RollCraft, ForeverRoll, Rollkeeper, RollBoard, RollMaster, RollForMe, Dice, Dibs (Ultimate Dibs), Kismet, Lootline, Loot Ledger, LootRollLedger, Loot Warden, Loot Marshal, Loot Logger, Looty, LootRaffle, Lootery, LootChoice, CleanLoot, NeverLucky; earlier: Windfall, Boon, Purser, Trove, Spoils, Haul, Stash, Vault, Yield, Bounty, Coffer, Lodestone, Keepsake, Gilded. Slash: /baton (was /drumroll, /droll; /ingot, /ing; /pm clashes with Profession Master). Saved data BatonDB (SavedVariables file copied from Drumroll.lua/DrumrollDB, earlier IngotDB, PaymasterDB). Award entries use `source = "baton"`; "drumroll", "ingot", "paymaster" and "cohort" still read as roll-offs.

Shared WoW Forever rules: ../CLAUDE.md (if present locally).

Loot addon, split out of Cohort in Dec 2026 (the user wanted loot as its own
addon; Cohort keeps raid leading and attendance). The user had first asked for
Gargul integration, didn't like it, and asked for Gargul's core features built
in "light and lean": MS/OS roll-offs with +1, need before greed, a roll popup,
master loot assign, a disenchanter, a loot log they can export to Discord.
Soft reserves (SR) and hard reserves (HR): later, user's call.

## Files (load order)
- `Core.lua`: `ns.CHAT`, `ns.IsSecret`, `ns.SafeCall` (passes all returns),
  names (`Trim`, `NameKey`, `FirstName`), classes, `ColorName`, `ns.ReadGroup()`.
- `Skin.lua`: same visual style as Cohort (fonts named Baton*).
- `Session.lua`: raid nights (`db.raids[id]`, id = date-instanceID), started on
  entering a raid instance in a raid group (`db.trackLoot`); ENCOUNTER_END
  success → boss (for grouping); `raid.players` = name/class seen;
  CHAT_MSG_LOOT "receives loot" (not "receives item") green+ (`lootMinQuality`
  2), within 5 min of a kill = that boss else trash; `ns.ItemQualityFromLink`
  (C_Item, then `|cnIQ#:` newer link style, then hex colour); `ns.RaidList`,
  `ns.PlayerSummary` (epics/MS/OS/DE/nights, tests excluded),
  `ns.ExportRaid` (PAYMASTER/BOSS/L/END semicolon lines; L =
  player;itemID;itemName;boss;time;tags;quality;count;winRoll),
  `ns.DiscordLootLog(raid, minQuality)` (≤1,900-char parts, Wowhead Forever
  links `[Name](<https://www.wowhead.com/forever/item=ID>)`, <> stops preview
  cards; DE lines "→ *disenchanted* by **X**").
- `Rolls.lua`: group loot rolls from CHAT_MSG_LOOT (LOOT_ROLL_* globals,
  deformatted incl. positional %1$s; English fallbacks). Choices/rolls kept per
  item link until "won"/"Everyone passed", then attached to the loot entry
  (`entry.rolls` best first, `entry.winRoll = {choice, roll}`), whichever of the
  "won" and "receives loot" lines comes first. All-passed items get a loot entry
  with `allPassed = true`.
  Discord log shows only the winning roll (user's choice); History tooltip
  shows all rolls.
- `Loot.lua`: built-in loot master (replaced the Gargul integration; user
  didn't like depending on Gargul, asked for "light and lean"). Roll-off:
  `ns.StartRoll(link)` from Alt+click (hooksecurefunc HandleModifiedItemClick,
  `db.altRoll`) or `/baton roll <link>` (slash keeps raw text for links); raid
  warning announce; CHAT_MSG_SYSTEM `RANDOM_ROLL_RESULT` → `ns.OnSystemMessage`;
  1-100 = MS (need), 1-99 = OS (greed), first roll counts; `db.rollSeconds`
  (default 20), 5s warning. +1: `ns.PlusOne(name)` = MS awards to that player
  in the current raid (derived from the loot log, so edits/deletes in History
  change it). Sort: MS before OS, then lowest +1 (MS only), then highest roll.
  Window `BatonRollFrame` (pos `db.rollPos`). `ns.AwardRoll()` announces and
  `ns.RecordAward` takes over the latest unawarded entry of that item (30 min)
  or adds one with `awaitingLoot` so `ns.TakeAwardedDrop` stops the later "You
  receive loot" line logging it twice. Entries get `awarded`, `source =
  "paymaster" (migrated entries keep "cohort")`, `rollType` MS/OS, `rolls`, `winRoll` (choice like "MS +1").
  `ns.LootTags(l, skipRollType)` (old Gargul tags still render).
  History: `ns.PlusOneIn(raid, name)` shown per player in raid detail (+ items
  won in tooltip); AttendanceSummary adds `ms`/`os` award counts; loot rows
  right-click toggles `rollType` MS/OS on awarded entries (detail rows register
  Left+Right clicks, `opts.onRightClick`).
  `/baton testroll` → `ns.TestRoll()`: test roll-off on a bag item (fallback
  Thunderfury link, never sent to chat; `current.test` makes Say print
  locally), fake rollers via `ns.OnSystemMessage`, awards go to raid record
  `test-<date>` (`raid.test = true`, excluded from AttendanceSummary).
  Roll window: rows outside the top tier (SameTier: same kind, and same +1 for
  MS) at alpha 0.4; preview highlight on selected or top; ties flagged
  (TieWith). Award button → `ns.ConfirmAward()` → skinned
  `BatonAwardConfirm` (item, winner, tier/roll, warnings: not top roll, tie,
  rolls still open) → `ns.AwardRoll(target)`. Like Gargul's award dialog.
  Since 1.0.2 the master loot UI is ONE window `BatonMLFrame` (640x372,
  `db.mlPos`, default TOP 0,-140; not chained beside LootFrame): drops list on
  the left (ROWS 8, click = sel), right pane for `sel` with Roll/Give/DE chips
  and one of: roll pane (live rolls via ns.SortedRollOff/RollTieWith/
  RollSameTier, Award with Counts as +1 and a
  second-click "Award anyway" when not top/tied, DE, Stop rolls → ns.CloseRoll),
  give pane (search + 2x6 class-sorted grid, then Main spec/Off spec or Give
  below epic → Hand), DE pane (confirm → Hand). No BatonGiveConfirm any more;
  BatonPlayerPicker only for choosing the disenchanter (placed over the ML
  window). ns.ShowRollWindow defers to ns.MLPanelTakesRoll() while the window is
  shown; on LOOT_CLOSED a running roll moves to the small BatonRollFrame . Since 1.0.10 the
  master looter rolls from the raider popup: Loot.lua Say() feeds
  ns.OnRollAnnounce locally, and RollPopup Show() ignores the chat echo). row.buttons.{Roll,Give,DE}._scripts.OnClick kept as
  shims for tests. Older notes below describe the pre-1.0.2 panel.
  `MasterLoot.lua`: panel `BatonMLFrame` beside LootFrame on LOOT_OPENED when
  `ns.IsMasterLooter()` (GetLootMethod or C_PartyInfo.GetLootMethod, 2 =
  master; raidID is me). Items: GetLootSlotLink/Info ≥ GetLootThreshold.
  Candidates: GetMasterLootCandidate(slot, 1..40); GiveNow → GiveMasterLoot
  (Gargul's PackMule does the same on Forever). Give below epic (quality < 4) → picker → Hand(item, name, nil) at once: rollType nil, winRoll "assigned", raid chat not RW, no +1, no right-click toggle. Epic Give → `BatonPlayerPicker`
  → `BatonGiveConfirm` (MS / OS / Cancel) → announce "<link> was awarded to X. Congrats! (MS,
  assigned)" → `ns.RecordGive` (entry.assigned, winRoll.choice "MS
  (assigned)"). DE → `ns.Disenchanter()` (raid.enchanter or db.enchanter;
  `/baton de`) → rollType "DE", winRoll "disenchanted"; Discord line "→
  *disenchanted* by **X**"; not +1, no MS/OS right-click. Roll-off award calls
  `ns.GiveLoot(itemID, name)`: now, or queued in pendingGive until the next
  LOOT_OPENED (30 min). `ns.TakeAwardedDrop(raid, itemID, who)` now matches the
  winner's "receives loot" too, so hand-outs aren't logged twice. Roll window
  has a DE button (`ns.DisenchantRoll`). `/baton mlpanel` toggles (`db.mlPanel`).
  `RollPopup.lua`: raider popup (`BatonRollPopup`, pos `db.popupPos`, off via
  `db.rollPopup = false`). Driven by parsing Baton's own announcements in
  CHAT_MSG_RAID_WARNING/RAID/RAID_LEADER/PARTY/PARTY_LEADER (`ns.OnRollAnnounce`:
  since 1.0.10 Gargul's wording: "You have N seconds to roll on <link> - /roll = MS,
  /roll 99 = OS · MS > OS, MS +1 > OS" (the "MS +1 > OS" note marks it as Baton's),
  "Stop your rolls!", "<link> was awarded to X. Congrats! (MS +1, rolled 87 · now +2)",
  "<link> will be disenchanted by X.", "Roll for <link> cancelled."; still reads
  older Baton's "Roll <link> · …", "<link> goes to X (…)", "Rolls closed for <link>.") — no
  addon comms, which are blocked in encounters. If you change announce text in
  Loot.lua, change these patterns too. Buttons call RandomRoll(1,100/99); own
  result via `ns.ParseRoll` in `ns.OnPopupRoll`. Test roll-offs feed Say text
  to OnRollAnnounce so the popup shows locally.
  Later (user's call): soft reserves (SR) and hard reserves (HR), not built yet.
- `GroupRolls.lua`: Need/Greed/Pass rows (`BatonGroupRolls` anchor, pos
  `db.groupRollPos`, off with `db.groupRolls = false`). START_LOOT_ROLL →
  GetLootRollItemInfo (texture, name, count, quality, bop, canNeed, canGreed,
  canDE, reasonNeed, reasonGreed) → row; RollOnLoot(id, 1/2/0); BoP Need/Greed
  waits for the ConfirmLootRoll hook; CANCEL_LOOT_ROLL / CANCEL_ALL remove rows.
  The game's popups are closed with GameEvent.UnregisterInternalEvent
  ("START_LOOT_ROLL") (same as EllesmereUI's Loot Roll Frame; turning ours off
  needs /reload). Forever has no DE or Transmog roll. Warns if EllesmereUI's
  Loot Roll Frame is also on (the user turned that off to use Baton's).
- ML Give pane: `givePlus` switch (G.plus, default = epic) → Hand(item, name, kind, plus) → ns.RecordGive(..., plus) sets entry.plusOne explicitly. DE mode reuses the Give pane (panel.deBox = panel.give, deBox.go = give.ms), preselects ns.Disenchanter(), Hand(item, who, "DE"); sets the disenchanter if none. Roll pane DE: ns.CancelRoll(true) then SetMode("de").
- `Held.lua` (1.0.7): held loot. db.keepLoot → MasterLoot's OnLootOpened gives every LootItems() slot to yourself (KeepNext, tried[slot] by itemID) and ns.RecordHeld makes the entry (held="held", player=you, awaitingLoot). entry.held: held → won (AwardRoll with current.held; StartRoll's 4th arg {entry, raid}) / de (ns.MarkHeldDE) → traded (TRADE_SHOW fills via PickupContainerItem + ClickTradeButton; TRADE_ACCEPT_UPDATE snapshots GetTradePlayerItemLink; UI_INFO_MESSAGE ERR_TRADE_COMPLETE marks traded). Trade time read from tooltip (BIND_TRADE_TIME_REMAINING). Attendance skips held="held". Window BatonHeld, pos db.heldPos.
- `RaidCheck.lua`: window `BatonRaidCheck` (not on UISpecialFrames, pos db.raidCheckPos). Own event frame (READY_CHECK*, ROLE_POLL_BEGIN, ROLE_CHANGED_INFORM, PLAYER_ROLES_ASSIGNED, GROUP_ROSTER_UPDATE). Snapshots GetReadyCheckStatus into check.status[name] while active (the game forgets after FINISHED). ns.StartReadyCheck / ns.StartRoleCheck (InitiateRolePoll, guarded). Raid bar Ready: left = StartReadyCheck, right = StartRoleCheck.
- Raid bar target markers are SecureActionButtons (type "raidtarget", unit "target", action "toggle"; Clear all = action "clear-all"). Never call SetRaidTarget from Baton's Lua: it gets blocked in combat.
- `RaidBar.lua`: `BatonRaidBar` (LootLayer "raidBarPos", strata HIGH),
  built on first need. Shown via RegisterStateDriver "[group] show; hide" when
  `db.raidBar ~= false` and CanLead (party, or raid lead/assist); visibility
  changes wait for PLAYER_REGEN_ENABLED (`pending`). Ready (DoReadyCheck), Pull
  (C_PartyInfo.DoCountdown(db.pullSeconds), 0 cancels), Loot (SetLootMethod
  master/group, then SetLootThreshold(db.mlThreshold) after 1s), 8 target
  buttons (SetRaidTarget toggle) + clear, 8 SecureActionButton world markers
  (type worldmarker, set/clear on L/R) + clear (/cwm all). Skin.ApplyLootScale
  skips protected frames in combat. Left column (50px) = drag handle with gold
  dots (right-click toggles db.raidBarLocked, separate from rollsLocked) and
  the row labels Target / Ground. Row 1: Ready 58, Pull 62, Loot = rest,
  text "Group loot" / "Master · Epic|Rare|Green". Live state (UpdateLive, bar
  OnUpdate 0.1s while active): READY_CHECK / _CONFIRM / _FINISHED +
  GetReadyCheckStatus over raidN/partyN -> "12/20" with a green fill, then
  "All ready" / "N not ready" for 10s (rc.showUntil), Pull gold edge 8s
  (rc.pullHint). START_PLAYER_COUNTDOWN / CANCEL_PLAYER_COUNTDOWN /
  START_TIMER type 3 -> OnPullStart; button shows "Pull 7" with a draining
  fill, red at <=3s. Row 1 widths: Ready 68, Pull 58, Loot = rest.
  Double-click marking was removed in 1.0.1 (it caused UI errors); don't add it back.
- GroupRolls slim rows: SetSlim(r, rec.picked ~= nil and not rec.sample) from
  UpdateRow; SLIM_H 26, icon 20, pills hidden, name 170 wide, bar to the right;
  Layout sums per-row heights; LINGER_SLIM 5s.
- Skin.LootLayer takes the frame off UISpecialFrames: loot frames must never
  close on Escape (it closed them together with other addons' windows, e.g.
  Teamsy's whisper window). Only the main BatonFrame/export close on Escape.
- `LootCard.lua`: `BatonLootCard` (DIALOG, Esc closes): title, date, quality
  summary, boss headings (gold, kill time), rows = ItemIcon 26 + item name in
  quality colour + class-coloured winner · how · +1. Columns 270 wide, flow at
  430px, up to 3 per page, then pages. Controls strip above the card (Epic+ /
  Rare+ / All chips -> `db.cardQuality`, < >, Close, screenshot hint) so the
  card captures cleanly. "Loot card" button beside Loot for Discord;
  `/baton card` (selected night, else newest). FULLSCREEN_DIALOG + toplevel.
  DE items (rollType "DE") go to a last "Disenchanted" group (sub line: by
  Name · boss) on the card and in DiscordLootLog; summary counts them.
  ns.MarkDisenchantGive (MasterLoot.lua), called from OnLootMessage: a
  received item goes to DE when the receiver is the disenchanter, method is
  master, quality >= threshold and no roll is attached. ns.SelectedRaidId from LogPanel.
- `LogPanel.lua`: main window `BatonFrame` (pos `db.point`, size `db.size`,
  resizable 780x480 to 1600x1100, `db.scale`). Left: raid nights (+ green dot
  recording) and All players. Right: title/subtitle, filter chips
  (`db.lootFilter` 4/3/2), "+1 tonight" one line, loot grouped by boss (item
  icon + name, winner, how, time), Trash collapsed (`hp.trashOpen`). Settings
  header tabs (Skin.Tab, `hp.tabs`): view "raids" | "players" | "settings" | "test".
  Only "raids" shows the nights list and the footer; the others use the full
  width. Settings = four SectionCards in two columns (`CreateSettingsPage` /
  `RefreshSettings`, roll-time chips, Reload button after turning the rows
  off). Test mode = banner (results count, View results, Clear) + 2x2
  scenario cards (`SCENARIOS`, `CreateTestPage` / `RefreshTests`, refreshed
  every 0.5s while shown). Each scenario uses ns.TestRollState /
  TestPopupState / TestGroupState / TestMLState and a stop function.
  `ns.ShowSettings(tab)`, `ns.ShowTests()`; `/baton settings`, `/baton test`. Footer: Loot for Discord + "..." (Export data, Delete). Detail
  width comes from the window width (scroll frames report 0 before layout).
  Skin additions: Chip, ItemIcon (quality border), Menu, ResizeGrip.
- `Baton.lua`: events, defaults, `/baton` slash, addon compartment click,
  one-time copy from `CohortDB` (raids with loot, enchanter, rollSeconds,
  altRoll, rollPopup, mlPanel, rollPos, popupPos; flag `db.copiedFromCohort`).

## Test mode (Settings → Test mode)
- Everything prints locally with "[test]" and records into the `raid.test`
  night (`ns.TestRaid()`, instance "Test mode"; `ns.ClearTestData()`).
- Raid roll-off: `ns.TestRoll()` (fake rollers via OnSystemMessage).
- Roll popup: `ns.TestPopup()` feeds a fake announce to OnRollAnnounce; the
  popup's buttons make a pretend roll when `state.test`.
- Group loot: `ns.TestGroupLoot()` adds `data.test` rows (own timer, 20s);
  `ns.ResolveTestRoll` simulates the test raiders (Need beats Greed, highest
  roll) and logs an entry with `rolls` and `winRoll` like real group loot.
- Master loot: `ns.TestMasterLoot()` sets `testML` (items from
  `ns.TEST_ITEMS`, candidates = you + `ns.TEST_ROLLERS`); IsMasterLooter,
  LootItems, Candidates, GiveNow, GroupPeople and Announce use it; Roll calls
  `ns.TestRoll(link)`; closing the panel ends it (`ns.EndTestMasterLoot`).

## SavedVariables `BatonDB`
- `raids[id]` = { id, date, started, ended, instance, instanceID, difficulty,
  enchanter, test, players[nameKey] = { name, class },
  bosses[] = { name, encounterID, time }, loot[] = { player, itemID, itemName,
  quality, count, boss, time, awarded, source, rollType (MS/OS/DE), assigned,
  rolls[], winRoll{choice, roll}, allPassed, awaitingLoot } }
- `enchanter`, `rollSeconds` (20), `lootMinQuality` (2), `trackLoot`,
  `altRoll`, `rollPopup`, `mlPanel`, `rollPos`, `popupPos`, `point`, `scale`

## Forever facts this relies on
- Master loot exists on Forever (Gargul's PackMule hands out with
  GiveMasterLoot there). Not yet confirmed in game with Baton.
- Item links can use `|cnIQ4:` instead of `|cffa335ee`; match `|c[^|]+|Hitem:`.
- Addon messages are blocked during encounters, so the popup reads chat instead.
- WoW runs Lua 5.1: no `goto`, no `//`.

## Slash: `/baton`, `/baton` — roll [item|n], testroll, de [name|clear],
rolls [test], rollpopup, mlpanel, altroll, scale.

## Group loot (GroupRolls.lua)
- `records` (ns._rollRecords): one per roll this run (picks by name key,
  picked, winner/winChoice/winRoll, ended/settled/finished). Cleared on
  GROUP_ROSTER_UPDATE when no longer in a group (`ns.OnRollsGroupChanged`).
- Roll bar rows (ns._groupRows) only for records you haven't picked; a pick
  (`Picked`) drops the row. `End` = roll over, waiting for a result;
  `Settle` after 5s uses the best known roll or shows "Roll ended".
- Sources: LOOT_HISTORY_UPDATE_DROP (GetSortedInfoForDrop), the older
  LOOT_HISTORY_ROLL_* per-item API, then CHAT_MSG_LOOT patterns.
- Rows keep their own clock (`rec.ends`); the game's time left can be secret.
- Window BatonRollsWindow (`ns.ToggleRollsWindow`), "Rolls" button under the
  bar, "You won" note BatonWonNote. `/loot` (SLASH_BATONLOOT1, skipped if
  another addon owns /loot), `/baton rolls`, `/baton rolls toggle`. The user
  wants it to open ONLY when asked: MaybeAutoOpen is a no-op and the
  auto-open / auto-close settings were removed (2026-12-25).
