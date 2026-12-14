-- Night / Games / 4704006941.lua
-- [5000X] Blade Throwing Simulator
--
-- Remotes confirmed in the live game:
--   RF:InvokeServer("BuyBlade", true)       RF:InvokeServer("BuyEnergy", true)
--   RF:InvokeServer("BuyRank")              RF:InvokeServer("BuyEgg", "SharpEgg")
--   RF:InvokeServer("SellPower", collider)  RE:FireServer("Throw", Vector3)
--   RE:FireServer("UnlockWorld", index)
--
-- Auras, perks, pets and bosses were added after those scripts were written, so
-- their verbs are probed until one answers. Enable "Remote Recorder" in Extra,
-- do the action once by hand, and Night prints the real verb and arguments in a
-- notification and in Night/Config/RemoteLog.txt.

local Night = getgenv().Night
local Dashboard = Night.Assets.Dashboard
local Functions = Night.Assets.Functions
local Notify = Night.Assets.Notifications

local plrs = Functions.cloneref(game:GetService("Players")) :: Players
local ws = Functions.cloneref(game:GetService("Workspace")) :: Workspace
local rep = game:GetService("ReplicatedStorage")
local lp = plrs.LocalPlayer

local RF = rep:FindFirstChild("RF") or rep:FindFirstChild("RF", true) or rep:WaitForChild("RF", 15)
local RE = rep:FindFirstChild("RE") or rep:FindFirstChild("RE", true) or rep:WaitForChild("RE", 15)

local D = {
    Throw = false,
    ThrowDistance = 60,
    ThrowDelay = 0.4,
    Sell = false,
    SellDelay = 1,
    SellTeleport = true,
    BuyBlades = false,
    BuyEnergies = false,
    BuyRanks = false,
    BuyAuras = false,
    BuyPerk1 = false,
    BuyPerk2 = false,
    BuyPerk3 = false,
    AuraDelay = 1,
    BossFarm = false,
    BossAura = false,
    BossRange = 70,
    BossDelay = 0.35,
    EvolvePets = false,
    EquipBest = false,
    Egg = "SharpEgg",
    EggAuto = false,
    EggDelay = 4,
    EggQuantity = 1,
    Gems = false,
    GemDelay = 2,
}

---------- state machine for the loops ----------

local Tokens = {}

local function StartLoop(Name, Body, DelayFn)
    Tokens[Name] = (Tokens[Name] or 0) + 1
    local Token = Tokens[Name]
    task.spawn(function()
        while Tokens[Name] == Token do
            pcall(Body)
            local Delay = 0.1
            if DelayFn then
                local Ok, Value = pcall(DelayFn)
                if Ok and tonumber(Value) then
                    Delay = math.max(tonumber(Value), 0.05)
                end
            end
            task.wait(Delay)
        end
    end)
end

local function StopLoop(Name)
    Tokens[Name] = (Tokens[Name] or 0) + 1
end

---------- remote helpers ----------

local function Invoke(Verb, ...)
    if not RF then
        return false
    end
    local Ok, Result = pcall(RF.InvokeServer, RF, Verb, ...)
    if Ok then
        return Result
    end
    return false
end

local function Fire(Verb, ...)
    if not RE then
        return false
    end
    local Ok, Result = pcall(RE.FireServer, RE, Verb, ...)
    return Ok and Result
end

-- tries a few candidate verbs and keeps the first one the server answers
local function InvokeAny(Verbs, ...)
    for _, Verb in Verbs do
        local Result = Invoke(Verb, ...)
        if Result ~= nil and Result ~= false then
            return true, Result, Verb
        end
    end
    return false
end

---------- character helpers ----------

local function Character()
    local Char = lp.Character
    if not Char then
        return nil
    end
    local Root = Char:FindFirstChild("HumanoidRootPart")
    local Humanoid = Char:FindFirstChildWhichIsA("Humanoid")
    if not Root or not Humanoid or Humanoid.Health <= 0 then
        return nil
    end
    return Char, Root
end

local function ThrowPoint(Target)
    local Char, Root = Character()
    if not Char then
        return nil
    end
    if Target then
        return Target
    end
    local Camera = ws.CurrentCamera
    if Camera then
        return Root.Position + Camera.CFrame.LookVector * D.ThrowDistance
    end
    return Root.Position + Vector3.new(0, 0, -D.ThrowDistance)
end

local function ThrowAt(Target)
    local Point = ThrowPoint(Target)
    if not Point then
        return false
    end
    return Fire("Throw", Point)
end

---------- sell rings ----------

local function BestSellRing(Wanted)
    local Ignore = ws:FindFirstChild("Ignore")
    local Rings = Ignore and Ignore:FindFirstChild("Rings")
    if not Rings then
        return nil, nil
    end

    local Best, BestIndex = nil, -math.huge
    for _, Ring in Rings:GetChildren() do
        local Index = tonumber(Ring.Name:match("^(%d+)Sell$"))
        if Index then
            if Wanted and Wanted > 0 then
                if Index == Wanted then
                    return Ring, Index
                end
            elseif Index > BestIndex then
                Best, BestIndex = Ring, Index
            end
        end
    end
    return Best, BestIndex
end

local function RingPart(Ring)
    if not Ring then
        return nil
    end
    local Collider = Ring:FindFirstChild("Collider", true)
    if Collider then
        return Collider
    end
    if Ring:IsA("BasePart") then
        return Ring
    end
    return Ring:FindFirstChildWhichIsA("BasePart", true)
end

local SellIslandList = {"Auto"}
for Index = 1, 27 do
    table.insert(SellIslandList, "Island " .. Index)
end

local SellIsland = 0

local function DoSell()
    local Ring = BestSellRing(SellIsland)
    local Part = RingPart(Ring)
    if not Ring or not Part then
        return false
    end

    if D.SellTeleport then
        local Char, Root = Character()
        if not Char then
            return false
        end
        if (Root.Position - Part.Position).Magnitude > 6 then
            Root.CFrame = CFrame.new(Part.Position + Vector3.new(0, 4, 0))
            task.wait(0.35)
        end
    end

    Invoke("SellPower", Part)
    return true
end

---------- bosses ----------

local function BossTargets()
    local Found = {}
    for _, Model in ws:GetChildren() do
        if Model:IsA("Model") and Model ~= lp.Character and Model.Name:lower():find("boss") then
            local Part = Model:FindFirstChild("HumanoidRootPart") or Model.PrimaryPart or Model:FindFirstChildWhichIsA("BasePart")
            local Humanoid = Model:FindFirstChildWhichIsA("Humanoid")
            if Part and (not Humanoid or Humanoid.Health > 0) then
                table.insert(Found, Part)
            end
        end
    end
    return Found
end

local function NearestBoss(MaxDistance)
    local _, Root = Character()
    if not Root then
        return nil
    end
    local Best, BestDistance = nil, MaxDistance or math.huge
    for _, Part in BossTargets() do
        local Distance = (Part.Position - Root.Position).Magnitude
        if Distance < BestDistance then
            Best, BestDistance = Part, Distance
        end
    end
    return Best, BestDistance
end

---------- eggs ----------

local function CollectEggs()
    local Seen, List = {}, {}

    local function Add(Name)
        if type(Name) ~= "string" then
            return
        end
        local Clean = Name:gsub("%s+", "")
        if not Clean:match("Egg$") or Seen[Clean] then
            return
        end
        Seen[Clean] = true
        table.insert(List, Clean)
    end

    local Base = {
        "BasicEgg", "SharpEgg", "RocketEgg", "MoonEgg", "DirtEgg", "TreeEgg",
        "AquaEgg", "BlossomEgg", "LavaEgg", "FrozenEgg", "CyberEgg", "CandyEgg",
        "ElectricEgg", "RadioactiveEgg", "PlasmaEgg", "DemonEgg",
        "MonochromeEgg", "AngelicEgg", "CrystalEgg", "AncientEgg",
        "GlitchedEgg", "IceEgg"
    }

    for _, Name in Base do
        Add(Name)
    end

    pcall(function()
        for _, Object in rep:GetDescendants() do
            Add(Object.Name)
        end
    end)
    pcall(function()
        for _, Object in lp:GetDescendants() do
            Add(Object.Name)
        end
    end)

    table.sort(List)
    return List
end

local EggOptions = CollectEggs()

---------- remote recorder ----------

local Recorder = {Enabled = false, Lines = {}, Seen = {}}

local function Describe(Value)
    local Kind = typeof(Value)
    if Kind == "Instance" then
        return Value:GetFullName()
    elseif Kind == "Vector3" then
        return string.format("Vector3(%.0f, %.0f, %.0f)", Value.X, Value.Y, Value.Z)
    elseif Kind == "CFrame" then
        local Position = Value.Position
        return string.format("CFrame(%.0f, %.0f, %.0f)", Position.X, Position.Y, Position.Z)
    elseif Kind == "table" then
        return "table"
    end
    return tostring(Value)
end

local function Record(Name, Method, Args, Count)
    local Parts = {}
    for Index = 1, math.min(Count, 5) do
        table.insert(Parts, Describe(Args[Index]))
    end
    local Line = string.format("%s  %s(%s)", Method, Name, table.concat(Parts, ", "))
    table.insert(Recorder.Lines, Line)
    if #Recorder.Lines > 200 then
        table.remove(Recorder.Lines, 1)
    end

    local Key = Method .. "|" .. Name .. "|" .. tostring(Args[1])
    if not Recorder.Seen[Key] then
        Recorder.Seen[Key] = true
        Notify.Send({Description = Line, Duration = 8, Flag = "RBTSRemote"})
    end
end

local function InstallRecorder()
    if not (hookmetamethod and newcclosure and getnamecallmethod) then
        return false
    end
    local Ok = pcall(function()
        local Original
        Original = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            if Recorder.Enabled then
                local Args, ArgCount = {...}, select("#", ...)
                pcall(function()
                    local Method = getnamecallmethod()
                    if Method == "InvokeServer" or Method == "FireServer" then
                        if typeof(self) == "Instance" and (self.ClassName == "RemoteEvent" or self.ClassName == "RemoteFunction") then
                            Record(self.Name, Method, Args, ArgCount)
                        end
                    end
                end)
            end
            return Original(self, ...)
        end))
    end)
    return Ok
end

local RecorderReady = InstallRecorder()

---------- tabs ----------

local tabs = {
    Autofarm = Dashboard.NewTab({
        Name = "Autofarm",
        Icon = "rbxassetid://91498840989140",
        TabInfo = "Throwing, selling and upgrades",
        Dashboard = Night.Dashboard
    }),
    Bosses = Dashboard.NewTab({
        Name = "Bosses",
        Icon = "rbxassetid://136782547250878",
        TabInfo = "Boss farming and kill aura",
        Dashboard = Night.Dashboard
    }),
    Pets = Dashboard.NewTab({
        Name = "Pets",
        Icon = "rbxassetid://123989691251374",
        TabInfo = "Evolve and equip pets",
        Dashboard = Night.Dashboard
    }),
    Eggs = Dashboard.NewTab({
        Name = "Eggs",
        Icon = "rbxassetid://79994571770852",
        TabInfo = "Hatch eggs with a name picker",
        Dashboard = Night.Dashboard
    }),
    Extra = Dashboard.NewTab({
        Name = "Extra",
        Icon = "rbxassetid://116522046546969",
        TabInfo = "Gems, islands, gamepasses and tools",
        Dashboard = Night.Dashboard
    })
}

---------- autofarm ----------

local AutoThrowing = tabs.Autofarm.Functions.NewModule({
    Name = "Auto Throwing",
    Description = "Throws blades where the camera looks",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSAutoThrow",
    Callback = function(self, Enabled)
        D.Throw = Enabled
        if Enabled then
            StartLoop("Throw", function()
                ThrowAt(nil)
            end, function()
                return D.ThrowDelay
            end)
        else
            StopLoop("Throw")
        end
    end
})

AutoThrowing.Functions.Settings.Slider({
    Name = "Throw Delay",
    Description = "Seconds between throws",
    Min = 0.1,
    Max = 3,
    Default = 0.4,
    Decimals = 1,
    Flag = "RBTSThrowDelay",
    Callback = function(self, Value)
        D.ThrowDelay = tonumber(Value) or D.ThrowDelay
    end
})

AutoThrowing.Functions.Settings.Slider({
    Name = "Throw Distance",
    Description = "How far ahead of you the blade lands",
    Min = 10,
    Max = 200,
    Default = 60,
    Flag = "RBTSThrowDistance",
    Callback = function(self, Value)
        D.ThrowDistance = tonumber(Value) or D.ThrowDistance
    end
})

local AutoSell = tabs.Autofarm.Functions.NewModule({
    Name = "Auto Sell",
    Description = "Sells power at the best sell ring",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSAutoSell",
    Callback = function(self, Enabled)
        D.Sell = Enabled
        if Enabled then
            StartLoop("Sell", function()
                DoSell()
            end, function()
                return D.SellDelay
            end)
        else
            StopLoop("Sell")
        end
    end
})

AutoSell.Functions.Settings.Slider({
    Name = "Sell Delay",
    Description = "Seconds between sells",
    Min = 0.2,
    Max = 10,
    Default = 1,
    Decimals = 1,
    Flag = "RBTSSellDelay",
    Callback = function(self, Value)
        D.SellDelay = tonumber(Value) or D.SellDelay
    end
})

AutoSell.Functions.Settings.Dropdown({
    Name = "Sell Ring",
    Description = "Island whose sell zone is used",
    Options = SellIslandList,
    Default = "Auto",
    Flag = "RBTSSellIsland",
    Callback = function(self, Selected)
        local Pick = Selected and Selected[1]
        if Pick and Pick ~= "Auto" then
            SellIsland = tonumber(Pick:match("%d+")) or 0
        else
            SellIsland = 0
        end
    end
})

AutoSell.Functions.Settings.MiniToggle({
    Name = "Teleport To Ring",
    Description = "Step onto the ring before selling",
    Default = true,
    Flag = "RBTSSellTP",
    Callback = function(self, Enabled)
        D.SellTeleport = Enabled
    end
})

AutoSell.Functions.Settings.Button({
    Name = "Sell Now",
    Description = "Sell once",
    Flag = "RBTSSellNow",
    Callback = function()
        DoSell()
    end
})

local function UpgradeModule(Name, Description, Flag, Verbs, Arg, State, DelayFn)
    return tabs.Autofarm.Functions.NewModule({
        Name = Name,
        Description = Description,
        Icon = "rbxassetid://137816060476796",
        Flag = Flag,
        Callback = function(self, Enabled)
            D[State] = Enabled
            if Enabled then
                StartLoop(Flag, function()
                    InvokeAny(Verbs, Arg)
                end, DelayFn or function()
                    return 0.75
                end)
            else
                StopLoop(Flag)
            end
        end
    })
end

UpgradeModule("Auto Buy All Blades", "Buys every blade you can afford", "RBTSBuyBlades",
    {"BuyBlade"}, true, "BuyBlades")

UpgradeModule("Auto Buy All Energies", "Buys every energy you can afford", "RBTSBuyEnergies",
    {"BuyEnergy"}, true, "BuyEnergies")

UpgradeModule("Auto Buy Ranks", "Buys the next rank over and over", "RBTSBuyRanks",
    {"BuyRank"}, nil, "BuyRanks")

local AutoAuras = UpgradeModule("Auto Buy All Auras", "Spends souls on auras", "RBTSBuyAuras",
    {"BuyAura", "BuyAuras", "BuyAllAuras"}, nil, "BuyAuras", function()
        return D.AuraDelay
    end)

AutoAuras.Functions.Settings.Slider({
    Name = "Buy Delay",
    Description = "Seconds between attempts",
    Min = 0.5,
    Max = 10,
    Default = 1,
    Decimals = 1,
    Flag = "RBTSAuraDelay",
    Callback = function(self, Value)
        D.AuraDelay = tonumber(Value) or 1
    end
})

UpgradeModule("Auto Buy Perk 1", "Upgrades perk slot 1", "RBTSBuyPerk1",
    {"BuyPerk", "BuyPerks"}, "1", "BuyPerk1")

UpgradeModule("Auto Buy Perk 2", "Upgrades perk slot 2", "RBTSBuyPerk2",
    {"BuyPerk", "BuyPerks"}, "2", "BuyPerk2")

UpgradeModule("Auto Buy Perk 3", "Upgrades perk slot 3", "RBTSBuyPerk3",
    {"BuyPerk", "BuyPerks"}, "3", "BuyPerk3")

---------- bosses ----------

local BossFarm = tabs.Bosses.Functions.NewModule({
    Name = "Autofarm Bosses",
    Description = "Teleports to the boss and throws blades at it",
    Icon = "rbxassetid://136782547250878",
    Flag = "RBTSBossFarm",
    Callback = function(self, Enabled)
        D.BossFarm = Enabled
        if Enabled then
            StartLoop("BossFarm", function()
                local Boss, Distance = NearestBoss(math.huge)
                local Char, Root = Character()
                if not Boss or not Char then
                    return
                end
                if Distance > 18 then
                    Root.CFrame = CFrame.new(Boss.Position + Vector3.new(0, 6, 0))
                    task.wait(0.2)
                end
                ThrowAt(Boss.Position)
            end, function()
                return D.BossDelay
            end)
        else
            StopLoop("BossFarm")
        end
    end
})

BossFarm.Functions.Settings.Slider({
    Name = "Attack Delay",
    Description = "Seconds between throws at the boss",
    Min = 0.1,
    Max = 3,
    Default = 0.35,
    Decimals = 2,
    Flag = "RBTSBossDelay",
    Callback = function(self, Value)
        D.BossDelay = tonumber(Value) or D.BossDelay
    end
})

local BossAura = tabs.Bosses.Functions.NewModule({
    Name = "Boss Aura",
    Description = "Throws at anything hostile inside the radius",
    Icon = "rbxassetid://136782547250878",
    Flag = "RBTSBossAura",
    Callback = function(self, Enabled)
        D.BossAura = Enabled
        if Enabled then
            StartLoop("BossAura", function()
                local Boss = NearestBoss(D.BossRange)
                if Boss then
                    ThrowAt(Boss.Position)
                end
            end, function()
                return D.BossDelay
            end)
        else
            StopLoop("BossAura")
        end
    end
})

BossAura.Functions.Settings.Slider({
    Name = "Aura Range",
    Description = "Studs around you that get attacked",
    Min = 10,
    Max = 400,
    Default = 70,
    Flag = "RBTSBossRange",
    Callback = function(self, Value)
        D.BossRange = tonumber(Value) or D.BossRange
    end
})

BossAura.Functions.Settings.Button({
    Name = "Teleport To Boss",
    Description = "Jump to the nearest boss",
    Flag = "RBTSBossTP",
    Callback = function()
        local Boss = NearestBoss(math.huge)
        local Char, Root = Character()
        if Boss and Char then
            Root.CFrame = CFrame.new(Boss.Position + Vector3.new(0, 6, 0))
        end
    end
})

---------- pets ----------

local EvolvePets = tabs.Pets.Functions.NewModule({
    Name = "Auto Evolve All",
    Description = "Evolves every pet that can evolve",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEvolvePets",
    Callback = function(self, Enabled)
        D.EvolvePets = Enabled
        if Enabled then
            StartLoop("Evolve", function()
                InvokeAny({"EvolveAll", "EvolveAllPets", "Evolve"})
            end, function()
                return 2
            end)
        else
            StopLoop("Evolve")
        end
    end
})

EvolvePets.Functions.Settings.Button({
    Name = "Evolve Now",
    Description = "Evolve every pet once",
    Flag = "RBTSEvolveNow",
    Callback = function()
        InvokeAny({"EvolveAll", "EvolveAllPets", "Evolve"})
    end
})

local EquipBest = tabs.Pets.Functions.NewModule({
    Name = "Auto Equip Best Pets",
    Description = "Keeps the strongest pets equipped",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEquipBest",
    Callback = function(self, Enabled)
        D.EquipBest = Enabled
        if Enabled then
            StartLoop("Equip", function()
                InvokeAny({"EquipBest", "EquipBestPets", "AutoEquip"})
            end, function()
                return 3
            end)
        else
            StopLoop("Equip")
        end
    end
})

---------- eggs ----------

local Hatch = tabs.Eggs.Functions.NewModule({
    Name = "Auto Hatch",
    Description = "Buys the selected egg on a loop",
    Icon = "rbxassetid://79994571770852",
    Flag = "RBTSEggAuto",
    Callback = function(self, Enabled)
        D.EggAuto = Enabled
        if Enabled then
            StartLoop("Egg", function()
                Invoke("BuyEgg", D.Egg)
            end, function()
                return D.EggDelay
            end)
        else
            StopLoop("Egg")
        end
    end
})

Hatch.Functions.Settings.Dropdown({
    Name = "Egg",
    Description = "Which egg the hatcher buys",
    Options = EggOptions,
    Default = "SharpEgg",
    Flag = "RBTSEggName",
    Callback = function(self, Selected)
        local Pick = Selected and Selected[1]
        if Pick then
            D.Egg = Pick
        end
    end
})

Hatch.Functions.Settings.Slider({
    Name = "Hatch Delay",
    Description = "Seconds between egg buys, keep it high to avoid kicks",
    Min = 1,
    Max = 15,
    Default = 4,
    Decimals = 1,
    Flag = "RBTSEggDelay",
    Callback = function(self, Value)
        D.EggDelay = tonumber(Value) or D.EggDelay
    end
})

Hatch.Functions.Settings.Slider({
    Name = "Quantity",
    Description = "Eggs bought by the Hatch Now button",
    Min = 1,
    Max = 50,
    Default = 1,
    Flag = "RBTSEggQuantity",
    Callback = function(self, Value)
        D.EggQuantity = math.floor(tonumber(Value) or 1)
    end
})

Hatch.Functions.Settings.Button({
    Name = "Hatch Now",
    Description = "Buy the selected egg once per quantity",
    Flag = "RBTSEggNow",
    Callback = function()
        local Amount = math.clamp(D.EggQuantity, 1, 50)
        task.spawn(function()
            for _ = 1, Amount do
                Invoke("BuyEgg", D.Egg)
                task.wait(D.EggDelay)
            end
        end)
    end
})

---------- extra ----------

local CollectGems = tabs.Extra.Functions.NewModule({
    Name = "Auto Collect Gems",
    Description = "Pulls loose gems to you",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSGems",
    Callback = function(self, Enabled)
        D.Gems = Enabled
        if Enabled then
            StartLoop("Gems", function()
                local Char, Root = Character()
                if not Char then
                    return
                end
                local Collect = ws:FindFirstChild("Collect")
                if not Collect then
                    return
                end
                for _, Object in Collect:GetDescendants() do
                    if Object:IsA("BasePart") and Object.Name:lower():find("gem") then
                        Object.CFrame = Root.CFrame
                        task.wait(0.15)
                    end
                end
            end, function()
                return D.GemDelay
            end)
        else
            StopLoop("Gems")
        end
    end
})

CollectGems.Functions.Settings.Slider({
    Name = "Collect Delay",
    Description = "Seconds between sweeps",
    Min = 0.5,
    Max = 10,
    Default = 2,
    Decimals = 1,
    Flag = "RBTSGemDelay",
    Callback = function(self, Value)
        D.GemDelay = tonumber(Value) or D.GemDelay
    end
})

local UnlockIslands = tabs.Extra.Functions.NewModule({
    Name = "Unlock All Islands",
    Description = "Fires UnlockWorld for every island index",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSUnlock",
    Callback = function(self, Enabled)
        if not Enabled then
            return
        end
        task.spawn(function()
            for Index = 1, 30 do
                Fire("UnlockWorld", Index)
                task.wait(0.15)
            end
            Notify.Send({Description = "Unlock islands sent", Duration = 4})
        end)
    end
})

local Gamepasses = tabs.Extra.Functions.NewModule({
    Name = "Free Gamepasses",
    Description = "Flips the local gamepass values to true",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSGamepass",
    Callback = function(self, Enabled)
        if not Enabled then
            return
        end
        local Data = lp:FindFirstChild("Data")
        local GP = Data and Data:FindFirstChild("GP")
        if not GP then
            return
        end
        for _, Value in GP:GetChildren() do
            pcall(function()
                Value.Value = true
            end)
        end
    end
})

local RecorderModule = tabs.Extra.Functions.NewModule({
    Name = "Remote Recorder",
    Description = "Logs every remote the game and you fire",
    Icon = "rbxassetid://116522046546969",
    Flag = "RBTSRecorder",
    Callback = function(self, Enabled)
        Recorder.Enabled = Enabled and RecorderReady
        if Enabled and not RecorderReady then
            Notify.Send({Description = "Recorder needs hookmetamethod", Duration = 5})
        end
    end
})

RecorderModule.Functions.Settings.Button({
    Name = "Save Log",
    Description = "Write the capture to Night/Config/RemoteLog.txt",
    Flag = "RBTSSaveLog",
    Callback = function()
        local Text = table.concat(Recorder.Lines, "\n")
        local Ok = pcall(function()
            writefile("Night/Config/RemoteLog.txt", Text)
        end)
        Notify.Send({
            Description = Ok and ("Saved " .. #Recorder.Lines .. " remote calls") or "Could not write the log",
            Duration = 5
        })
    end
})

RecorderModule.Functions.Settings.Button({
    Name = "Clear Log",
    Description = "Empty the capture buffer",
    Flag = "RBTSClearLog",
    Callback = function()
        table.clear(Recorder.Lines)
        table.clear(Recorder.Seen)
    end
})

Notify.Send({
    Description = "Blade Throwing Simulator loaded",
    Duration = 5
})