# Prorata // In-Game Test Plan

Manual tests in the WoW: Forever client, for what can't be checked offline: the real game API and the server. For the code, see [README-Technical.md](README-Technical.md).

## Loading

- The AddOns list at the character selection screen shows Prorata with its icon, and its version (`Dev` from a clone).
- Logging in prints no Lua error (`/console scriptErrors 1`).
- `/prorata` lists the commands; `/prorata settings` opens Options › AddOns › Prorata.

## Launcher

- The minimap button: click opens the settings; right-click opens a menu with Settings; its tooltip says so.
- The add-on compartment entry opens the settings.
- Unchecking *Show minimap button* or *Show in the add-on compartment* hides it, and it stays hidden after `/reload`.
