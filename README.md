# Vending Machine

<img src="curseforge/logo.png" alt="Vending Machine logo" width="128">

An addon for **WoW Forever** (client 1.60.1) to order conjured water, food and portals from mages in your zone, without chat spam.

- **Buyers of every class** pick what they want in a shop window. The addon finds the cheapest open mage in the zone who can do the whole order.
- **Mages** get a queue, payment checks and one button that always shows the next step. They set their own prices, or give everything away.

The [full description](curseforge/description.md) explains all features, and the [changelog](curseforge/changelog.md) lists what's new.

## Installing

Get it from [CurseForge](https://www.curseforge.com/wow/addons/vending-machine), or copy the `VendingMachine` folder from this repository to `World of Warcraft\_forever_\Interface\AddOns` and restart the game.

Type `/vm` to open it.

## Problems and ideas

This is a beta. Open an issue with what you were doing and any error message. Type `/console scriptErrors 1` in the game to see errors.

## The code

| File | What it does |
| --- | --- |
| `VendingMachine/Data.lua` | Items, cities and default settings |
| `VendingMachine/Chat.lua` | Reads messages and makes keywords clickable |
| `VendingMachine/Core.lua` | Queue, trades, whispers, Queue window and commands |
| `VendingMachine/Options.lua` | Settings window and Help tab |
| `VendingMachine/Shop.lua` | Shop window and the hidden messages between addons |

### Running the tests

The tests run the addon in a small fake WoW client in your browser. The page loads [Fengari](https://fengari.io) from a CDN, so you need an internet connection. On Windows:

```powershell
powershell -ExecutionPolicy Bypass -File tests/serve.ps1
```

Open <http://localhost:8731/tests/> and wait a few seconds. Every line should start with `PASS`.

### Trying it alone in the game

Download [VendingMachine-test.zip](https://github.com/pupKinu/VendingMachine/raw/main/test-version/VendingMachine-test.zip): the same addon with extra test commands. Unpack it in your AddOns folder in place of the normal one.

To make that copy yourself, in `test-version/VendingMachine`:

```powershell
powershell -ExecutionPolicy Bypass -File tests/make-test-version.ps1
```

- `/vm test` fills the shop with pretend mages. `/vm test guild` adds one from your guild.
- `/vm test me` sends your own shop orders to your own queue (mages only).
- `/vm test off` goes back to normal.

## License

[MIT](LICENSE). World of Warcraft is a trademark of Blizzard Entertainment. This project is not affiliated with or endorsed by Blizzard.
