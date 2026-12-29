# MISERY Mod Hub: troubleshooting
Most problems come down to the Hub not being installed, a download not finished, or a game update. Work through the list from the top.

## Find the game and the log
- In Steam, right-click MISERY, then Manage, then Browse local files.
- The log is **MISERY\Binaries\Win64\ue4ss\UE4SS.log**, or in the MISERY UE4SS item's ue4ss folder if you use that. It is rewritten at every launch, so look at it right after the problem happens. The UE4SS log button under MISERY Mod Hub on the Mods page opens it.
- The Hub's folder below means its Workshop folder (steps on the Hub page), or the folder you unzipped the Nexus Mods download into.

## There is no Mods button in Settings
1. Open UE4SS.log and search for *[MiseryModHub] START*.
2. No UE4SS.log at all: UE4SS is not installed or not starting. Run **Install.cmd** from the Hub's folder (steps on the Hub page).
3. The log exists but has no *MiseryModHub* line: run Install.cmd again; it only adds what is missing.
4. *hub core not found*: you are not subscribed to MISERY Mod Hub, or it is still downloading. Subscribe, wait for Steam to finish, restart the game. With the Nexus Mods download, unzip it into ue4ss\Mods again so MiseryModHub\core is there.

## Antivirus removed a file
UE4SS starts through a file called **dwmapi.dll** next to the game's exe, which some antivirus tools flag. The Hub ships the official UE4SS 4.0.0 release unchanged. Add an exception for the game folder and run Install.cmd again to put the file back.

## The game crashes at start after a game update
A game update can break UE4SS until it is updated. Run **Uninstall.cmd** from the Hub's folder to play without mods, and install again once the Hub page reports a fix. Your settings stay where they are.

## What the Mods page tells you
The Mods page lists every mod with its status. Click the status to open that mod's page: its switch, settings, the reason for any problem and its latest log lines. The Filter row narrows the list to problems, updates or mods you switched off.
| Status | Meaning |
|---|---|
| On | Loaded and running. |
| Off | You switched it off. Switch it on on its page and restart. |
| Restart pending | You changed its switch; it applies at the next launch. |
| Update | Steam downloaded a new version during play; restart the game to use it. |
| Elsewhere | Something else already runs this mod: Mods Framework, or a copy of the mod in ue4ss\Mods. Remove that to run it through the Hub. |
| Error | The mod did not start. Its page says why: a missing required mod (often with its Workshop item number), a Hub that is too old (Steam updates it on its own; restart Steam if not, or install the newest Nexus Mods download), or a script error to report to that mod's author. |

## Find the mod that crashes the game
When the game crashes with mods on and you cannot tell which one is to blame, let the Hub find it:
1. Open Settings, then Mods, scroll down to **Find the crashing mod**, click Start and click again to confirm.
2. In the first round all mods are off. Restart the game and play until the crash usually happens. If it still crashes, none of these mods is to blame and the search ends there.
3. Open the Mods page again and answer **Crashed** or **No crash**. If the game wrote a crash report in that session, the page says so. From then on the Hub switches half of the suspects on per round and asks you to restart again.
4. The last suspect gets a round on its own. Only if the game crashes then does the page name it. Expect about six rounds for ten mods and seven for twenty. After the next restart every mod is on or off as you had it. Switch the named mod off on its page, or send its author a report from there.
Play long enough each round. If the crash only happens now and then, one early **No crash** can clear the wrong mod. The search then ends with no clear answer, and you can run it again. If Hub 1.14.0 or 1.14.1 named a mod for you, run the search again too, because those versions named a mod even when none was at fault.

**Cancel and restore my mods** stops the search at any point and puts your choices back. The search covers Hub mods, Mods Framework items, plain UE4SS items and MiseryKit mods alike; mods that something else runs (Elsewhere) stay out of it. The progress survives restarts in %LOCALAPPDATA%\MISERY\Saved\MiseryMods.hub.crashfind.txt.

## A mod I just added does not show up
The Hub checks for finished downloads for two minutes after the game starts. If Steam took longer, restart the game. A mod downloaded from Nexus Mods goes into the Hub's mods folder (MiseryModHub\mods), one folder per mod, before the game starts.

## Reset settings
Close the game and delete **%LOCALAPPDATA%\MISERY\Saved\MiseryMods.settings.txt**. Every mod falls back to its defaults. Other MiseryMods.* files hold mod data such as storage roles; delete those only to wipe that mod's data.

## Remove everything
1. Run **Uninstall.cmd** from the Hub's folder. It removes the Hub, and UE4SS too if the Hub installed it.
2. Unsubscribe from the Hub and its mods, or delete the folders you unzipped.
3. Optionally delete the MiseryMods.* files in %LOCALAPPDATA%\MISERY\Saved.

## Reporting a bug
Open an issue on the mod's GitHub page (linked on each mod page) or comment on the mod's Steam or Nexus Mods page. Say what happened and attach a report from the session where it happened:
- In game, the report button under MISERY Mod Hub on the Mods page saves one with the Hub's mod list and log.
- If the game crashed, or the game or the Hub does not start, run **Report.cmd** from the Hub's folder before you play again. It gathers the game's last crashes, the install log, every UE4SS.log and the last in-game report into one file on your Desktop and opens it.
- Either way you can upload the report to dpaste.com and paste the link instead of the file. Your Windows user name and user folder are hidden first; anyone with the link can read it, and it is deleted after 90 days. Nothing is uploaded unless you say yes.
