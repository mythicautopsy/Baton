# Changelog

## 1.0.11

- **Ready check window closes by itself** 3 seconds after everyone's ready, instead of waiting for the check to run out. If anyone isn't ready or doesn't answer, it stays open so you can see who.
- **Pull when everyone's ready** (Settings → Raid bar, off to start with): after a ready check you started, if everyone who's online is ready, the pull countdown starts by itself, using your pull time. Click **Pull** on the raid bar to stop it. It never starts for someone else's ready check, or in combat.

## 1.0.10

- **Your own roll popup.** As master looter you now get the same roll popup as everyone else, so you can roll MS or OS on what you're rolling off. The Roll MS / Roll OS buttons in the Roll-off window and the master loot window are gone (they covered the item name).
- **End raid** in Held loot (or `/ba held end`): when you're done handing out, it clears Held loot for the next raid. Nothing is deleted: every item and its winner stays in the loot log. `/ba held undo` brings it back.
- Fixed: trades with winners weren't always marked **traded**, so items stayed "to trade" after they'd gone. Baton now matches names the trade window gives with a realm ("Chauch-Forever"), and if the game's "Trade complete" message doesn't come through (it can be hidden in instances), it checks your bags: whatever left them in that trade is marked traded.
- **Raid messages now follow Gargul's**, so they look familiar to raiders and Gargul users read them too:
  - "You have 20 seconds to roll on [item] - /roll = MS, /roll 99 = OS · MS > OS, MS +1 > OS"
  - "Stop your rolls!" when time's up
  - "[item] was awarded to Bun. Congrats! (MS +1, rolled 87 · now +2)"
  - "[item] will be disenchanted by Airr."
  - For held loot: "Bun, open a trade with Mythic to get [item]."
  The roll popup reads both the new and the old messages, so raiders on an older Baton still get it.
- **Clearer words.** *Keep loot for the end* is now **Hold loot**, with the same wording everywhere: Settings, the Held loot window, the raid bar and `/ba held`. In Held loot, items now read **To roll**, **Won by Bun · to trade**, **For DE**, **For the bank** and **Traded to Bun**, and the right-click menu reads **Mark for disenchant**, **Back on the roll list**, **Keep it myself** and so on. Chat messages are shorter and say what to do next.
- **Escape** now closes the Held loot window.
- Fixed: a raid that runs **past midnight** split into two nights after a reload or zoning, and Held loot then showed the new, empty night, so your kept items seemed to disappear. Baton now carries on with the same night if that raid started in the last 8 hours, and Held loot always shows the latest night that still has held items.
- Hold loot: if a kept item never reaches your bags (the loot window closed before the game handed it over), it comes off the Held loot list after a few seconds and Baton tells you to loot it again, so it's never listed twice.
- Fixed: filling the trade window could, if the game was slow to show an item, put the next item in the same slot and push the first one out.

## 1.0.9

- Fixed: the **Pull** and **Break** buttons were missing from the raid bar (only Ready and Roles showed). Pull was placed next to the Roles button before that button existed, so both ended up off the bar.

## 1.0.8

- Fixed: **Keep loot for the end** took items even where Baton isn't recording a raid (a dungeon, the open world), so they never showed up in Held loot. It now only keeps loot in a raid Baton is recording; anywhere else the master loot window works as usual and Baton says so once.
- Fixed: looting two bosses quickly that dropped the same item could drop the first one from Held loot.
- Held loot: right-click a waiting item that isn't in your bags for **Remove (not in my bags)**.
- Fixed: Held loot showed winners' names in lower case ("Won · bun").
- **Guild bank:** each held item now has **Roll**, **DE** and **Bank**. Bank sends it to your guild banker (for BoEs and the like): right-click a player and choose **Set as guild banker**, or `/ba bank <name>`. Like DE, it goes in when you open a trade with them, and it's logged as guild bank (a Guild bank section in the loot card and Discord export), never as the banker's own loot and never +1. The Held loot window shows who DE and the bank go to.
- **Mark it afterwards:** right-click any line in the loot log for **Mark as disenchanted** or **Mark as guild bank** (say you traded it to your disenchanter by hand). It moves to your disenchanter or banker, stops counting as anyone's loot or +1, and shows under the Disenchanted / Guild bank chips. **Not disenchanted after all** puts it back the way it was. The same menu still has the +1 switch.
- **Loot log filters:** next to Epic+, Rare+ and All, a night can now show just **Guild bank** or just **Disenchanted** items, with a count at the top (and how many are still to trade). **Loot for Discord** then copies only that list, e.g. "Guild bank deposits · Hyjal Summit".
- **Tidier Settings.** Two columns now: on the left what the raid leader sets (**Raid loot**: roll time, master loot window, **Keep loot for the end**, the **Disenchanter** and the **Guild banker**, Alt+click; then the **Raid bar**), on the right what everyone sees (roll popup, group loot rows, size and sounds). The guild banker and Keep loot can now be set here too. Moving and locking the group loot rows is one row instead of two, and the Shortcuts card is gone (`/ba help`).
- `/ba help` is shorter and grouped into Loot and Raid leading. Switches that live in Settings aren't listed any more, but they still work.

## 1.0.7

- `/ba` is short for `/baton`, and every Baton command and message now uses it: `/ba held`, `/ba card`, `/ba break 10`. If another addon already uses `/ba`, Baton says so once and `/baton` still works.
- **Held loot: hand out the raid's loot at the end.** Turn on **Keep loot for the end** (raid bar grip menu, the Held loot window, or `/ba held on`). As master looter, everything at or above your threshold then comes to you when you loot a boss, and Baton logs it as held.
- The **Held loot** window (`/ba held`, or the "9 held" tab on the raid bar) lists every held item with its boss, how long it can still be traded (read from the item's tooltip; a warning in chat at 20 minutes, and "expired" in red once it can't be traded), and its status: waiting, rolling, won, marked for DE, or traded.
- **Roll next** runs the roll-off for the next waiting item, oldest first; award it as usual and the winner is told to trade you. **Roll** and **DE** on each row do one item; right-click a row to give it to someone, put it back, mark it traded (if you handed it over some other way), or keep it yourself. **Post list in raid** posts every waiting item in raid chat.
- **Trading:** open a trade with a winner (or your disenchanter) and Baton puts their items in the trade window. When the trade completes they're marked traded, and the loot log, attendance, loot card and Discord export show who really got each item.

## 1.0.6

- The Players tab is rebuilt and renamed Attendance: attendance for every player (raids attended out of the raids recorded, with a small bar), items, epics, and main and off spec wins. Chips filter by raid (Hyjal, Onyxia, ...), a search box finds a player, and the column headings sort. Click a player for a side panel with their raids per instance, every item they got (date and how they won it; point at an item for its tooltip, shift-click to link it) and the rolls they lost.
- Raid bar: its own **Roles** button for a role check (hover it for how many tanks, healers and damage you have), and a **Break** timer. Break posts a raid warning with the time you're back, another one a minute before the end and one when it's over, and counts down on the button. Right-click it for 5, 10 or 15 minutes, click again to end it early. Other leaders with Baton see the countdown too. `/baton break 10` works as well.
- The raid bar's top row is now Ready, Roles, Pull, Break. Right-click Ready or Roles opens the raid check window.
- The Loot button is gone from the raid bar: right-click the grip dots for group loot or master loot (epic, rare or green and up), and to lock the bar. Hover the dots to see the loot method. `/baton ml rare` and `/baton group` work too.
- The raid bar shows which markers are in use: the icon on your target has a gold edge, and ground markers already placed have a gold edge and a bright base line. The grip dots are gold under master loot and grey under group loot.
- Fixed: the raid bar's ready check, pull and break countdowns only moved when something else happened; they now count down smoothly.

## 1.0.5

- New raid check window: opens with each ready check you can lead and lists everyone by raid group with their role and their answer, plus how many tanks, healers and damage you have. Closes itself a few seconds after everyone is ready. `/baton ready`, `/baton roles`.
- Role check: right-click Ready on the raid bar, or use the Role check button in the window.
- Fixed: the first /baton after logging in or a /reload sometimes did nothing, and you had to type it again.

## 1.0.4

- Fixed: group loot rolls could show everyone as Greed even when they rolled Need. Baton now reads the roll types by name from the game, and when the chat says "Need Roll" it trusts that over the loot history.
- Master loot Give has a Counts as +1 switch. It starts on for epics and off for anything below epic; flip it before you click Main spec, Off spec or Give.
- Master loot DE lets you pick who gets the item, using the same player list as Give, with your disenchanter already picked. It's logged as disenchanted and never counts for +1. If no disenchanter is set yet, the player you pick becomes it for the night. DE in the middle of a roll-off ends the roll-off and opens the same list.
- Fixed: clicking a target marker on the raid bar sometimes failed with "Baton has been blocked from an action only available to the Blizzard UI", mostly in combat. Target markers and Clear all now use the game's own secure marker buttons, like the ground markers, so they work in and out of combat.

## 1.0.3

- New master loot window: one window near the top middle of the screen (it remembers where you drag it) with the drops on the left and the picked drop's Roll, Give and DE on the right. Live rolls, Award (with Counts as +1) and the player picker are all inside it, so nothing piles up at the edge of the screen or on top of the buttons.
- As master looter you can roll on your own roll-offs: Roll MS / Roll OS buttons in the master loot window and in the roll-off window.

## 1.0.2

- Fixed: pressing Escape (for example to close a whisper window or the map) also closed Baton's roll-off window, master loot panel, award and give boxes and the player picker, with no way to get them back. Loot frames now only close with their own close button. If you close the roll-off window by mistake, `/baton roll` brings it back while the roll-off is running.

## 1.0.1

- Raid bar: Ready shows the check live (who answered, then "All ready" or "3 not ready"; hover for names) and Pull counts down on the button with a draining bar, red for the last 3 seconds. Both also follow checks and pulls started by other leaders, and Pull gets a gold edge once everyone is ready.
- Removed double-click marking: it caused UI errors. Mark targets with the Target row on the raid bar instead.
- Group loot rows clear away faster: once a roll ends the row shrinks to a thin line, shows the winner and fades after 2 seconds (3 if you didn't pick). A roll with no result closes after 2 seconds instead of 5.
- Loot rolls table: just the item and the winner in their class colour (a gold "You" and a soft gold row when you won). Hover the item for its tooltip, or the winner for just the rolls; shift-click links the item.

## 1.0.0

First release. Loot rolls and raid leading for WoW Forever, split out of Cohort (developed as Paymaster, Ingot and Drumroll).

- **Roll-offs:** Alt+click an item or `/baton roll`. Raid warnings for every step, `/roll` = main spec and `/roll 99` = off spec, a +1 system (MS > OS, MS +1 > OS), a live roll window that greys out rolls that can't win and flags ties, and an award confirm with a Counts as +1 switch.
- **Roll popup for raiders:** item, countdown, MS / OS / Pass, and a gold edge when you win. Also works when the master looter uses Gargul.
- **Need / Greed / Pass rows** in place of the game's popups: item level, pick counts, a timer bar, and a thin line once you've picked that shows the winner, then fades. Hover for everyone's picks and rolls. `/loot` opens the Loot rolls table.
- **Master loot panel:** Roll / Give / DE per item, a class-sorted player picker with search and +1 tags, and retries until the item is handed over. Set the disenchanter by right-clicking any player. Items given to the disenchanter through the game's own menu are logged as disenchanted.
- **Loot log** for every raid night, grouped by boss, with how each item was won. Edit, delete and switch MS/OS or +1, plus a players view across all nights.
- **Loot for Discord:** a text export with Wowhead links. **Loot card:** the night as a clean picture to screenshot and paste.
- **Raid bar** for leaders: ready check, pull countdown, loot method switch, target and ground markers, and double-click marking that works in combat.
- **Test mode** for the master looter, raider and dungeon sides, size setting 80–140%, and optional sounds.
- Coming from Cohort? Its loot history, disenchanter and roll settings are copied over the first time Baton loads.
