-- Minimal Night UI example.
-- Tabs land in the right-hand rail; the first tab created is selected on load.
-- Night/Library/Init.lua must already be loaded (see UI-LIB.md).

local Night = getgenv().Night
if not Night then
    return warn("Night is not loaded")
end

local Tabs = Night.Tabs.Tabs

-- Dashboard tab (Dashboard = Night.Dashboard). NewTab returns nothing: look it up in Tabs.
if not Tabs.Combat then
    Night.Assets.Dashboard.NewTab({
        Name = "Combat",
        Icon = "rbxassetid://11422140434",
        TabInfo = "Modules that affect game combat",
        Dashboard = Night.Dashboard,
    })
end

local Combat = Tabs.Combat

local Aimbot = Combat.Functions.NewModule({
    Name = "Aimbot",
    Description = "Locks onto the nearest player",
    Icon = "rbxassetid://11422140434",
    Flag = "Aimbot",
    Default = false,
    Callback = function(self, enabled)
        if enabled then
            repeat
                task.wait()
            until not self.Data.Enabled
        end
    end,
})

-- Dropdown
Aimbot.Functions.Settings.Dropdown({
    Name = "Target Part",
    Description = "Body part to aim at",
    Flag = "AimbotPart",
    Default = "Head",
    Options = { "Head", "Torso", "Random" },
    SelectLimit = 1,
    Callback = function(self, value)
        print("target:", value)
    end,
})

-- Slider
Aimbot.Functions.Settings.Slider({
    Name = "FOV",
    Description = "Field of view in pixels",
    Flag = "AimbotFOV",
    Min = 10,
    Max = 500,
    Default = 120,
    Decimals = 0,
    Callback = function(self, value)
        print("fov:", value)
    end,
})

-- Mini toggle
Aimbot.Functions.Settings.MiniToggle({
    Name = "Visible Only",
    Description = "Skip players behind walls",
    Flag = "AimbotVisible",
    Default = true,
    Callback = function(self, enabled)
        print("visible only:", enabled)
    end,
})

-- Keybind
Aimbot.Functions.Settings.Keybind({
    Name = "Bind",
    Description = "Toggle key",
    Flag = "AimbotBind",
    Default = "E",
    Callbacks = {
        Changed = function(self, value)
            print("bind:", value)
        end,
        Began = function(self) end,
        End = function(self) end,
    },
})

-- Force-toggle from code: Toggle(enabled, override, notify, save, updateArray)
-- Aimbot.Functions.Toggle(true, false, false, true, true)
