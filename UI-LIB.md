# Night UI library — quick reference

Library: `Night/Library/Init.lua` (252,398 B, plain Lua, layout modified — see Layout).
Bootstrap: `Night/Loader.luau`.

## What the library expects

The loader builds `getgenv().Night` before the library runs. The library reads:

    Night.Config.UI.Position   {X, Y}
    Night.Config.UI.Size       {X, Y}
    Night.Config.UI.Scale
    Night.Config.UI.ToggleKeyCode
    Night.Config.UI.TabColor   {value1, value2, value3}
    Night.Config.UI.TabTransparency
    Night.Config.UI.Notifications / Anim / ArrayList
    Night.Config.Game.Modules / Keybinds / Sliders / TextBoxes / MiniToggles / Dropdowns / ModuleKeybinds / Other
    Night.Notifications, Night.ArrayList, Night.Tabs.Tabs, Night.Pages

Then it exposes:

    Night.Assets        Assets   (Functions, Config, Font, Notifications, Dashboard, Pages, ...)
    Night.Dashboard     page     "Dashboard"
    Night.Tabs.Tabs     table    tab name -> tab object
    Night.Background    objects  MainFrame, WindowControls, MainScreenGui
    Night.Main          functions Load / Unload / ToggleVisibility / Uninject

## Home tab

Every inject builds a `Home` tab inside the library itself (not a game file), so
it is present in every game, first in the rail, and selected on load.

```lua
Night.HomeTab          -- the tab object
Night.HomeTab.Functions.RefreshHome()   -- re-read stats and redraw the grid
```

It holds two cards instead of a module list:

- **Account card** — "Welcome back", your display name, avatar headshot with an
  online dot, `@username`, plan line and the running execution count.
- **Executions card** — a GitHub-style contribution grid for the last 12 months:
  53 week columns, Mon/Wed/Fri row labels, month labels, five green levels and a
  Less → More legend. The grid starts on the Sunday 52 weeks back and ends on
  Saturday of the current week, so today is always the last column at its real
  weekday row. Cell size is computed from the panel width (3–14 px, gap 3 → 2 → 1)
  and the grid is clipped to the card, so it can never spill sideways.

  Intensity is bucketed on the raw count, not scaled to the busiest day:

  | executions | level |
  |---|---|
  | 0 | empty |
  | 1–2 | 1 |
  | 3–5 | 2 |
  | 6–9 | 3 |
  | 10+ | 4 |

### Stats

Executions are counted locally, per device:

    Night/Config/Stats.json
    {
        Executions = 1284,                      -- lifetime total
        Since      = 1730000000,                -- first inject
        Days       = { ["2026-12-13"] = 12 }    -- per day bucket
    }

One is recorded per inject and one per module turned on (restores from a saved
config do not count). Writes are throttled to at most one every 5 seconds.

```lua
Night.Assets.Stats.Record(1)      -- add an execution to today
Night.Assets.Stats.Year(364)      -- total, active days over the last year
Night.Assets.Stats.Format(1284)   -- "1,284"
```

## Layout

The dashboard is one screen: a tab column on the LEFT, the selected tab's options
on the RIGHT, split by a 1 px separator line.

    Page ("Dashboard")
    ├── Header "Dashboard"
    ├── TabRail        (left, 28% of width, 120-220 px)  page search + tab buttons
    ├── TabSeparator   (1 px, between the columns)
    └── TabContent     (right, fills the rest)           one docked panel per tab

- Only the selected tab's panel is visible. Panels are created once and toggled,
  never rebuilt, so toggles, settings panels and typed text survive tab switches.
- The selected rail entry gets a filled background (17,17,17 at 0.45) and a 3 px
  light bar (195,195,195); unselected entries sit at 0.7 transparency.
- Both columns stop `BottomInset` px above the page bottom, so the panels never
  touch the window frame.
- Tab buttons and the rail scroll (AutomaticCanvasSize = Y) when they don't fit.
- The first tab created is selected automatically on load.
- The window is freely resizable from the bottom-right grip: the drag is applied
  1:1 to the corner (no smoothing tween, no snapping, no minimum size), clamped
  only between 0.12 and 1 scale, and saved to `Night.Config.UI.Size` on release.

### Responsiveness

The split re-measures whenever the page changes size — window resize, fullscreen,
UIScale, mobile — via `ActualPage:GetPropertyChangedSignal("AbsoluteSize")`:

    rail width  = clamp((pageWidth - 20) * RailRatio, MinRailWidth, MaxRailWidth)
    panel width = pageWidth - 20 - rail - Gap
    top inset   = max(MinTopInset, bottom of the window controls + TopGap)
    height      = innerHeight - BottomInset - top inset

Tabs narrower than 150 px switch to a compact style (46 px row, 18 px icon,
tighter padding, subtitle and chevron hidden, 14 px label); panel headers drop
from 22 to 18 px under 340 px of panel width. Module rows are scale-width, so
they stretch with the panel without any extra code.

Knobs, read on each pass:

    Night.Assets.Dashboard.RailRatio             0.28
    Night.Assets.Dashboard.MinRailWidth          120
    Night.Assets.Dashboard.MaxRailWidth          220
    Night.Assets.Dashboard.Gap                   8
    Night.Assets.Dashboard.BottomInset           18   -- gap under rail + panel
    Night.Assets.Dashboard.MinTopInset           60   -- clears the page header
    Night.Assets.Dashboard.TopGap                12   -- gap under the window controls
    Night.Assets.Dashboard.SeparatorTransparency 0.86

    Night.Assets.Dashboard.Select(tab)            -- show a tab (exclusive, re-lays out)
    Night.Assets.Dashboard.RefreshSelection()     -- re-apply rail highlight
    Night.Assets.Dashboard.EnsureLayout(page)     -- idempotent, builds the split
    Night.Assets.Dashboard.GetRailWidth(page)     -- current pixel width for the page
    Night.Assets.Dashboard.GetTopInset(page, h)   -- current top gutter for the page
    page.Functions.ApplyLayout()                  -- force a re-measure

## Module settings

A module row opens on click (65 -> 150 px) revealing its toggle, a
"<name> Settings" button and its description. Pressing that button does **not**
switch tabs or slide a second view over the tab any more: the row grows into an
accordion and the settings render inline underneath it, still in the same scroll
list. Pressing it again (or clicking the row header) collapses everything back
to 65 px.

```lua
module.Functions.SetSettingsOpen(true)   -- open the inline settings
module.Functions.SetSettingsOpen(false)  -- close
module.Functions.SetSettingsOpen()       -- toggle
module.Data.SettingsOpen                 -- current state
```

The setting rows (`module.Functions.Settings.*`) are built once inside the
accordion panel, so their state, typed values and sliders survive opening and
closing.

### Row anatomy

Each module lives in its own holder frame inside the scroll list:

    RowHolder (card: rounded, faint border, AutomaticSize.Y, UIListLayout)
    ├── Module        65 px collapsed, 150 px open    header + toggle + settings button
    └── ModuleSettings                                accordion body, AutomaticSize.Y

The holder is the visible card — background, 1 px border and 15 px corner all live
there — and the module button itself is fully transparent. So when the panel opens
the border grows around it and the header plus every setting read as one card
instead of a stack of separate boxes.

The panel is a **sibling** of the module button, not a child. Two consequences:

- clicking a slider, typing in a textbox or opening a dropdown can never reach
  the row's click handler, so nothing inside the panel can collapse it;
- the holder measures itself (`UIListLayout` + `AutomaticSize.Y`), so the panel
  pushes the next module down by exactly its height at any content size — no
  overlap, no guessed pixel heights.

Collapsing the row (or searching it away) hides the whole holder, so no empty
gap is left behind.

The panel is also laid out by the same list: setting rows stack, a dropdown that
extends its own row re-measures the panel, and the bind button sits last. Open
and close is instant on the panel and tweened on the header, so the row never
draws outside its own bounds.

## Tab

    Night.Assets.Dashboard.NewTab({
        Name = "Combat",
        Icon = "rbxassetid://...",
        TabInfo = "Subtitle under the name",
        Dashboard = Night.Dashboard,
    })
    local tab = Night.Tabs.Tabs.Combat      -- NewTab returns nothing

    tab.Functions.NewModule(data)
    tab.Functions.ToggleTab(visible, anim, reopen)  -- selects / deselects the docked panel
    tab.Functions.Search(result)
    tab.Functions.Destroy()

## Module

    local m = tab.Functions.NewModule({
        Name = "Aimbot",
        Description = "Locks onto the nearest player",
        Icon = "rbxassetid://...",
        Flag = "Aimbot",        -- config key
        Default = false,
        Callback = function(self, enabled) ... end,
    })

    m.Functions.Toggle(enabled, override, notify, save, updateArray)
    m.Functions.BindKeybind("E", true)
    m.Functions.UnbindKeybind(true)
    m.Functions.Destroy()
    m.Data.Enabled          -- current state

## Module settings

All widgets take `Name, Description, Flag, Default, Hide, Callback` and return
their own object with `SetVisiblity(bool)`.

    m.Functions.Settings.TextBox({ Name, Description, Flag, Default, Placeholder, Callback })
    m.Functions.Settings.MiniToggle({ Name, Description, Flag, Default, Callback(self, enabled) })
    m.Functions.Settings.Slider({ Name, Description, Min, Max, Default, Decimals, DoubleValue, Callback(self, value) })
    m.Functions.Settings.Dropdown({ Name, Description, Default, Options, SelectLimit, Callback(self, value) })
    m.Functions.Settings.Button({ Name, Description, Flag, Callback })
    m.Functions.Settings.Keybind({ Name, Description, Flag, Default, Callbacks = { Began, End, Changed(self, value) } })
    m.Functions.Settings.NewSection({ Name, Flag })

Notes: `Slider` accepts a plain number `Default` (it wraps it to `{Value2 = n}`);
`DoubleValue = true` gives a two-handle range slider; `Dropdown` with
`SelectLimit > 1` returns a table.

## Pages (top-left navigation)

    local Settings = Night.Assets.Pages.NewPage({ Name = "Settings", Icon = "rbxassetid://...", Default = false })
    local page = Night.Assets.SettingsPage.Init(Settings)
    local section = page.Functions.NewSection({ Name = "main" })
    section.Functions.NewButton({ Name = "Uninject", Callback = function() Night.Assets.Main.Uninject() end })

## Notifications

    Night.Assets.Notifications.Send({
        Description = "Loaded",
        Duration = 4,
        Flag = "optional-id",
    })

Notification palette lives at the top of Init.lua: background `79,79,79` at 0.05
transparency, stroke white, timeline bar white.

## Config

    Night.Assets.Config.Save("UI", Night.Config.UI)
    Night.Assets.Config.Load("UI", "UI")     -- writes to Night/Config/<file>.json

Flags in modules and settings are the keys used for persistence. Game config is
saved per place id.

## Palette & assets

Restyle points, all in Init.lua:

    TabColor / TabTransparency          loader (ActualTab.ImageColor3)
    65,65,65 / 195,195,195              toggle box + strokes
    135,135,135                         dashboard stroke gradient
    143,143,143                         tab prism (16255699706 tinted)
    15,15,15                            main frame background
    29,59,95 -> 81,32,124               search-bar focus gradient (UIGradient, Enabled = false)
    MainFrame background image          rbxassetid://16255699706 (blurred gradient)
    tab fill image                      rbxassetid://16286719854 (sliced)

Font: `Assets.Font.Download("Product-Sans-Regular", <url>)` + `Assets.Font.create_family`.
The URL is hardcoded to raw.githubusercontent.com/itzapsent/NightRecode — if you fork and
rename, point it at your own repo or the font download 404s and the library aborts.

## Window behaviour (unchanged)

Dragging, resizing, minimise, fullscreen and the toggle keybind still live in
`Assets.MainBackground` / `Assets.Main.ToggleVisibility`, not in the tab code.
Per-tab dragging is gone: a tab is a docked panel, not a floating window.

## Shader

`Night/Games/Shader.lua` is Luraph-obfuscated upstream and is not run from disk:
Universal.lua fetches it from raw.githubusercontent.com/itzapsent/NightRecode at
runtime. Keep it only as a reference; the UI does not need it.
