# Night — trimmed archive (gray / transparent UI lib)

Source: https://github.com/null-wtf/Night (now mirrored at https://github.com/itzapsent/NightRecode)
Commit: 94a88fa (2025-10-28) — loader V3.02, last commit before the NewNight redirect.
Library: commit 99bf661 (2025-06-28, "fixing a detection") — plain source.

## Contents

    README.md          upstream readme
    LICENSE.md         upstream licence
    docs.md            upstream module tutorial
    PROVENANCE.md      this file
    UI-LIB.md          API reference for the UI library
    example.lua        minimal script using the lib
    Night/Loader.luau         8,386 B   bootstrap, plain
    Night/Library/Init.lua  292,525 B   UI library, plain, locally modified
    Night/Games/Universal.lua    82,341 B   universal game modules, plain
    Night/Games/Shader.lua      65,699 B   Luraph v14.3, obfuscated upstream
    Night/Games/4704006941.lua  35,702 B   Blade Throwing Simulator modules, plain
    Night/Assets/Fonts/Product-Sans-Regular.ttf   41,116 B

## Local modifications to Init.lua

Only the dashboard layout was touched — game modules, config, notifications and
every widget are upstream code.

    * dashboard tabs moved from a full-window list into a left-hand rail
      (ScrollingFrame "TabRail"), tab content docked into the right panel
      ("TabContent"), one panel per tab, shown/hidden instead of rebuilt,
      so module state survives tab switches
    * responsive split: rail width tracks the window (28%, 120-220 px) and both
      columns re-measure on every AbsoluteSize change; tabs and panel headers
      switch to a compact style below 150 px / 340 px
    * selected rail entry is highlighted (fill 17,17,17 at 0.45 + 3 px bar 195,195,195)
    * tab selection is exclusive; first tab created is selected on load
    * Assets.Dashboard.EnsureLayout / Select / RefreshSelection added
    * floating-tab draggable overlay and the blurred TabBackground overlay removed
      (window drag, resize, minimise, fullscreen and the toggle keybind unchanged)
    * per-tab drag positions are no longer saved or restored
    * Home tab built in the library (account card + execution heatmap), so it
      exists in every game and is selected on load
    * compact header band: the page title sits 6 px from the top, the window
      buttons moved into that band, and both columns start right under the
      title instead of below a fixed 60 px inset
    * the vertical rule between the rail and the content panel is gone

## Removed (game-specific, not needed for UI work)

    Night/Premium/                premium overlay, 264 KB lib + 490 KB obfuscated game modules
    Night/Games/6872274481.lua    Blox Fruits modules, 226 KB
    Night/Games/126884695634066.lua
    Night/Games/*.lua             place-id stubs (13772394625, 8444591321, ...)

## Shader.lua

Only file still obfuscated — it was Luraph-protected on its single commit
(e8d5aba, 2025-06-01), so no plain source exists. Universal.lua fetches it at
runtime from raw.githubusercontent.com/itzapsent/NightRecode/.../Games/Shader.lua,
so the local copy is archival. Delete it if you want a 100% readable tree.

## Game files

The loader calls `Assets.Main.Load(game.PlaceId)`, which reads
`Night/Games/<placeId>.lua` (local file first, then GitHub). Home is built into
the library, so every place gets it. Universal.lua is only loaded when the place
has no file of its own, so a game's tabs are never mixed with the universal ones.

    Night/Games/4704006941.lua   [5000X] Blade Throwing Simulator
                                 Autofarm · Bosses · Pets · Eggs · Extra · Misc

Every remote verb in that file was read out of the game's own LocalScripts from
a saveinstance dump of place 4704006941, not guessed:

    RF  SellPower, BuyBlade, BuyEnergy, BuyAura, BuyRank, BuyPerk, BuyEgg,
        EquipBlade, EquipEnergy, EquipAura, EvolveAll, Evolve, EquipPet,
        EquipBest, UnequipAllPets, Collect, Codes
    RE  Throw, HitBoss, UnlockWorld, TelePets, Setting, Wheel, FinishSpin

Throwing is RE("Throw", aimPoint, leftHand), where aimPoint is a world position
the blade is aimed at; the server then broadcasts RE("Throw", aimPoint,
character, spin, gain, leftHand) back to nearby clients for the visual, and the
thrower's own client reports boss damage with RE("HitBoss", bossModel) when a
blade touches a Torso under workspace.Boss with HP > 0.

The Misc tab holds Anti AFK (answers Player.Idled with one controller capture so the
20 minute idle kick never lands) and No Robux Prompts (a __namecall hook that drops
MarketplaceService's Prompt*Purchase calls before they open a window, with a CoreGui
sweep as backstop). Both default on and both honour a saved off toggle.

## Palette (the look from the screenshot)

    loader :: TabColor = {value1 = 25, value2 = 25, value3 = 25}
    loader :: TabTransparency = 0.03
    Init.lua :: 65,65,65 toggle/stroke · 195,195,195 toggle-on and rail selection bar
              135,135,135 rail button stroke gradient
              15,15,15 main frame + blurred image 16255699706
              239,239,239 text
    gradient 29,59,95 -> 81,32,124  search-bar focus only (Enabled = false)
