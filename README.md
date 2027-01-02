# Baton

Loot rolls and raid leading for WoW Forever, in one light addon. Roll off items with a fair +1 system, give your raiders a roll popup, roll Need / Greed / Pass from compact rows, run master loot with one-click Roll, Give and Disenchant, keep a log of who won what that pastes straight into Discord, and lead the raid from a small bar with ready check, role check, pull and break timers, and markers.

## Features

### Roll-offs
- **Start one in a click:** Alt+click an item in your bags or the loot window, or type `/ba roll` and shift-click the item. Solo, Alt+click starts a practice roll instead.
- **Raid warnings:** the roll-off, "5 seconds left", rolls closed, the winner and cancellations all go out as raid warnings when you're leader or assist (raid chat otherwise).
- **Main spec beats off spec:** `/roll` is main spec (need), `/roll 99` is off spec (greed). Only each player's first roll counts.
- **+1 system:** every main-spec item a player wins in the raid gives them +1. Among main-spec rolls the lowest +1 wins first, then the highest roll. You decide per win: the award confirmation has a **Counts as +1** switch (on for main spec, off for off spec), and you can right-click any award in the loot log later to add or remove its +1.
- **Roll window:** rolls come in live, sorted by who would win. Rolls that can't win are greyed out, the likely winner is highlighted, and ties are flagged. It opens beside the loot window when you roll from boss loot.
- **Award with a confirm:** click Award (or click a name first to pick someone else) and confirm. The confirm window shows the item, the winner and how they won, and warns you if it isn't the top roll, there's a tie, or rolls are still open.
- **Roll time:** 20 seconds by default; change it with `/ba roll 30` (5 to 120).

### Roll popup for raiders
- Everyone in the raid with Baton gets a compact popup when a roll-off starts: the item (hover for its tooltip), one status line (time left, your roll, or who won), **MS**, **OS** and **Pass**, and a timer line. It gets a gold edge when you win.
- **Works with Gargul too:** when the master looter rolls items out with Gargul, you get the same popup (no need to install Gargul). It closes the rolls on "Stop your rolls!" and shows who won when the item is awarded.
- It closes a second after you roll, and pops back up with "You won it!" if you win.
- Raiders without Baton just type `/roll` as usual. Their rolls still count.

### Need / Greed / Pass (group loot)
- **Roll bar:** one row per drop, from the moment it drops to the winner. Each row has the item icon with its **item level** in the corner, the name in its quality colour, **Need / Greed / Pass** pill buttons that show **how many picked each**, and a **timer bar** with the seconds left (red in the last 5). A choice the game won't allow is greyed out, with the reason on hover.
- **After you pick**, the row shrinks to one thin line: a small icon, the item, and the timer bar with your choice and roll ("✓ Greed · 64"), so it takes little room while the others pick. When the roll ends, every row shrinks to the thin line and shows the winner ("Won: Molly · Need 91"), then fades away after 2 to 3 seconds.
- **Hover a row** for the item and everyone's picks and rolls, class-coloured: winner first, then highest roll, passes last, with yours marked "(me)".
- **Loot rolls window:** every roll of this run in a small table: the item and the winner in their class colour (a gold "You" on rows you won). Hover the item for its tooltip, or the winner for everyone's picks and rolls (winner first); shift-click to link the item in chat. Click an item for everyone's picks and rolls. It only opens when you ask for it: type `/loot`, or use the **Rolls** button under the bar or Settings. It clears when you leave the group.
- **You won:** a short note shows for a few seconds when you win.
- Results come from the game's loot roll history, with the loot chat as a backup.
- The game's big roll popups are hidden while these are on (`/ba rolls toggle` turns them off; `/reload` to get the game's popups back). `/ba rolls test` shows sample rows so you can drag the bar where you want it.

### Master loot
- **Master loot window:** when you're master looter and open any loot, one window opens near the top middle of the screen (drag it anywhere; it remembers). The drops are on the left; click one and its **Roll**, **Give** and **DE** are on the right, all in the same window:
  - **Roll** starts a roll-off. The rolls come in live right there, sorted by who would win, with ties flagged and rolls that can't win greyed out. Roll yourself from the roll popup, like everyone else. Click a name to pick someone other than the top roll, then **Award** (with a Counts as +1 switch). If something looks off (not the top roll, a tie), Award asks for a second click. Baton hands the item to the winner; if you closed the loot first, it's handed over the next time you open it.
  - **Give** shows the raiders who can receive it, by class, with a search box and their +1 tonight. Pick one, set **Counts as +1** (on for epics, off below epic), then **Main spec** or **Off spec** for epics, or **Give** for anything below epic.
  - **DE** shows the same list with your disenchanter already picked. Pick someone else if you like, then **Disenchant**. It's logged as disenchanted and never counts for +1.
- **Disenchanter:** right-click any player (raid or party frame, their portrait, or their name in chat) and choose **Set as disenchanter**, or click **Change** at the top of the master loot window. It's remembered until you change it. Disenchanted items never count for +1, and the roll window has a DE button for items nobody wants. Items you hand to your disenchanter through the game's own master loot menu are logged as disenchanted too.

### Loot log
- **Recorded automatically** every raid night: every drop from green up, who got it, and how (roll-off with their roll and +1, given by the master looter, disenchanted, or a group loot roll with everyone's Need/Greed rolls).
- **The Baton window (`/ba`):**
  - Raid nights on the left: date, raid, kills and epics, with a green dot while recording.
  - The night's loot grouped under each boss, item first: icon, name, who got it and how (MS 94, MS +1, Off spec, Disenchant). Trash is folded away at the bottom; click to open it.
  - **Epic+ / Rare+ / All** filters, and a one-line list of who's on +1 tonight.
  - Hover an item for its tooltip and every roll. Click to fix who got it or delete it; right-click to switch main spec / off spec (+1 updates).
  - **Attendance:** everyone who raided with you, with attendance (6/7 with a small bar), items, epics, and main and off spec wins. Filter by raid, search by name, click a column to sort. Click a player for their raids per instance, every item they got (date and how they won it; point at one for its tooltip) and the rolls they lost.
  - Tabs along the top: **Loot log**, **Players** (items won across every night), **Settings** (roll time, Alt+click, the roll popup, the Need/Greed/Pass rows and where they sit, the master loot panel and the disenchanter) and **Test mode**.
  - **Look:** make every loot frame bigger or smaller (80% to 140%), and turn the soft roll and win sounds on or off.
  - Resize the window from its bottom-right corner; it remembers the size.
- **Loot for Discord:** one click gives you a tidy loot log to paste into Discord: grouped by boss and trash, a coloured marker per quality, item names that link to Wowhead's WoW Forever database, who got each item, and how they won it, with disenchanted items listed in their own section. Long logs are split into parts that fit Discord's message limit.
- **Loot card:** the same night as a clean picture: each boss with its drops, item icons, winners in their class colours and how they won, and a Disenchanted section at the end (who disenchanted each item and where it dropped). Pick Epic+, Rare+ or All, then screenshot just the card (Cmd+Ctrl+Shift+4 on a Mac, Win+Shift+S on Windows) and paste it into Discord. Big nights flow into columns and pages.
- **Export data** and **Delete this night** are in the "..." menu next to it.
- **Coming from Cohort?** The first time Baton loads, it copies Cohort's loot history, disenchanter and roll settings, so nothing is lost.

### Held loot (roll everything off after the last boss)

- Turn on **Hold loot**: in Settings, at the bottom of the Held loot window, on the raid bar's grip menu (right-click the gold dots), or with `/ba held on`. As master looter in a raid Baton is recording, boss loot at or above your threshold then goes into your bags, and Baton lists it as held. In dungeons or the open world, master loot works as usual.
- `/ba held`, or the "held" tab on top of the raid bar, opens **Held loot**: each item, its boss, how long it can still be traded, and where it's at: to roll, rolling, won by someone, for DE, for the bank, or traded. Chat warns you when an item has 20 minutes of trade time left. Escape closes the window.
- **Roll next** starts the roll-off for the next item on the list, oldest first. On each row:
  - **Roll** rolls it off.
  - **DE** marks it for your disenchanter.
  - **Bank** marks it for your guild banker (BoEs and the like). Set the banker in Settings, by right-clicking a player → **Set as guild banker**, or with `/ba bank <name>`. It's logged as guild bank, not as the banker's loot.
  - **Right-click** for more: give it to someone, put it back on the roll list, mark it traded, remove it if it's not in your bags, or keep it yourself.
- **Post list to raid** posts every item still to roll in raid chat. `/ba held next` and `/ba held post` do the same as the buttons.
- **End raid** clears Held loot when you're done, ready for the next raid. Everything stays in the loot log. `/ba held end` does the same, and `/ba held undo` brings the last one back.
- Open a trade with a winner, your disenchanter or your banker, and Baton puts their items in (6 per trade). When the trade completes, the loot log shows who really got each item.
- Traded something to your disenchanter by hand? Right-click it in the loot log → **Mark as disenchanted** (or **Mark as guild bank**). In the loot log, the **Guild bank** and **Disenchanted** chips show just those items for a night, and **Loot for Discord** then copies only that list.

### Raid bar
A small strip for raid leaders, shown only when you're in a group and can use it (in a party, or as raid leader or assist). Drag the gold dots on its left to move it; right-click them to lock it in place. The rows are labelled Target and Ground so the two kinds of markers don't get mixed up.
- **Ready** runs a ready check and shows it live: a green fill with how many have answered (12/20), then "All ready" or "3 not ready" for 10 seconds. Hover it to see who isn't ready.
- **The raid check window** opens with every ready check you can lead. It lists everyone by raid group, with their role icon and their answer (ready, not ready, waiting, no answer, offline), the count at the top, and how many tanks, healers and damage you have. It closes by itself 3 seconds after everyone is ready, and stays open if anyone isn't; drag it anywhere. Turn on **Pull when everyone's ready** in Settings and, after a ready check you started, the pull countdown starts by itself once everyone's ready. Click Pull to stop it. `/ba ready` starts a check, `/ba roles` opens the window.
- **Roles** starts a role check: everyone picks tank, healer or damage, and the icons in the raid check window update as they answer. Hover it for the count. Right-click **Ready** or **Roles** to just open the window.
- **Break 5** starts a break: a raid warning with the time you're back (server time), another a minute before the end and one when it's over, with the time left on the button. Right-click for 5, 10 or 15 minutes; click again to end it early. `/ba break 10` works too.
- **Pull 10** starts the game's countdown for everyone and counts down on the button with a draining bar (red for the last 3 seconds); click again to cancel, right-click to pick 5, 10 or 15 seconds. When everyone is ready, Pull gets a gold edge for a few seconds.
- Ready checks and pulls started by another leader or assist show on your bar too.
- **Loot method:** right-click the grip dots on the left for group loot or master loot (you) from epic, rare or green, and to lock the bar in place. Hover the dots to see the current method. `/ba ml rare` and `/ba group` work too.
- **Target markers:** click one to mark your target, click it again to take it off; the last button clears them all.
- **Ground markers:** click one, then click the ground to place it; right-click removes it, the last button clears them all. These work in combat.
- Turn the bar off in Settings, or with `/ba bar`.

### Test mode
Try everything on your own from the **Test mode** tab (or `/ba test`). Each situation has its own card with Start / Stop and how long is left. Nothing is sent to chat, and results go into a "Test mode" night in the loot log, which you can open or clear from the same tab.
- **Master looter: raid roll-off.** A pretend boss corpse opens with the master loot panel. Click Roll on an epic, the test raiders roll (join in with `/roll` or `/roll 99`), then Award hands it to the winner. Give and DE work too.
- **Raider: raid roll popup.** What your raiders see: a pretend master looter starts a roll-off, you roll main or off spec from the popup, and the winner is called.
- **Dungeon: Need / Greed / Pass.** Three drops to pick on; when the rolls finish, each row shows who won, and `/loot` lists everyone's rolls.

## Commands

`/ba` is short for `/baton`; both work. (If another addon already uses `/ba`, Baton tells you once and you use `/baton`.)

| Command | What it does |
| --- | --- |
| `/ba` | Opens or closes the loot log window |
| `/ba roll [item]` | Starts a roll-off for the item (shift-click it after typing) |
| `/ba held` | Held loot: the items you kept to hand out at the end (`on`/`off`, `next`, `post`) |
| `/ba roll 30` | Sets how long roll-offs last (5 to 120 seconds, default 20) |
| `/ba test` | Opens the Test mode tab |
| `/ba settings` | Opens the Settings tab |
| `/ba card` | Opens the loot card for the latest night |
| `/ba bar` | Turns the raid bar on or off |
| `/ba testroll` | Practice roll-off on your own: fake raiders roll, you award, nothing goes to chat |
| `/ba de <name>` | Sets the disenchanter (or target them and type `/ba de`; `/ba de clear` removes it) |
| `/loot` or `/ba rolls` | Opens Loot rolls: every group loot roll this run |
| `/ba rolls toggle` | Turns the Need / Greed / Pass rows on or off (`/reload` to get the game's popups back) |
| `/ba rolls test` | Shows sample rows so you can see and move them |
| `/ba rollpopup` | Turns the roll popup on or off |
| `/ba mlpanel` | Turns the master loot panel on or off |
| `/ba altroll` | Turns Alt+click to start a roll-off on or off |
| `/ba scale 1.2` | Makes the window bigger or smaller (0.6 to 1.5) |

## Install

1. Download and unzip the file.
2. Copy the `Baton` folder into the `Interface/AddOns` folder of your WoW Forever install.
3. Fully quit and restart the game. `/reload` isn't enough to pick up a new addon.
4. Type `/ba testroll` to try a roll-off on your own.

Using EllesmereUI? Turn off its Loot Roll Frame (Quality of Life settings, Loot) so rolls don't show twice. Baton reminds you if both are on.

Good to know: master loot only covers items at or above the raid's loot threshold. Set it to Uncommon to hand out greens too; whites and greys can never be master looted.

## License

MIT

Created by MythicAutopsy @ The Monsoon Brigade (Alliance PVE Server)

Interested in joining Singapore's Largest WoW Forever Community? Join our Discord here: https://discord.gg/WsKde39nX4
