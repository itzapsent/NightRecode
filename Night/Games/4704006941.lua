-- Night / Games / 4704006941.lua
-- [5000X] Blade Throwing Simulator
--
-- Every remote here was read out of the game's own LocalScripts, so the verbs
-- and the argument shapes are exact.
--
--   RF  (ReplicatedStorage.RF, RemoteFunction)
--     ("SellPower", collider)          collider must be within ~12 studs of you
--     ("BuyBlade", true)               buy every blade you can afford -> ok, item, name
--     ("BuyEnergy", true)              same for energies
--     ("BuyAura", true)                same for auras, paid in souls
--     ("BuyRank")                      rank up one
--     ("BuyPerk", "1" / "2" / "3")     upgrade one perk slot
--     ("EquipBlade" / "EquipEnergy" / "EquipAura", index)
--     ("BuyEgg", eggName)              true, pet | number = seconds the server wants you to wait
--     ("EvolveAll")                    evolved count
--     ("Evolve", petData)  ("EquipPet", petName)  ("EquipBest")  ("UnequipAllPets")
--     ("Collect", chestName)           gated by Data.Collect[chestName]
--     ("Codes", code)
--
--   RE  (ReplicatedStorage.RE, RemoteEvent)
--     ("UnlockWorld", index)
--     ("TelePets", cframe)
--     ("Setting", "AutoEvolve", bool)
--     ("Wheel", ...)  ("FinishSpin")
--
-- Throwing is not a remote. The server throws the blade when the equipped Tool
-- is activated, so auto throwing equips the current blade and calls Activate().

local Night = getgenv().Night
local Dashboard = Night.Assets.Dashboard
local Functions = Night.Assets.Functions
local Notify = Night.Assets.Notifications

local players = Functions.cloneref(game:GetService("Players")) :: Players
local ws = Functions.cloneref(game:GetService("Workspace")) :: Workspace
local rep = game:GetService("ReplicatedStorage")
local lp = players.LocalPlayer

local RF = rep:FindFirstChild("RF")
local RE = rep:FindFirstChild("RE")
local Data = lp:FindFirstChild("Data")

local D = {
    ThrowDelay = 0.35,
    ThrowHeight = 2,
    SellDelay = 1,
    SellTeleport = true,
    SellRing = "Auto",
    AuraDelay = 1,
    BladeDelay = 1,
    EnergyDelay = 1,
    RankDelay = 1.5,
    PerkDelay = 1.5,
    BossRange = 120,
    BossDelay = 0.3,
    Egg = "SharpEgg",
    EggDelay = 0.5,
    EggTeleport = true,
    EggQuantity = 5,
    ChestDelay = 3,
    ChestTeleport = true,
}

---------- config restore ----------
-- the library applies saved settings by replacing Default before the widget is
-- built, so the callbacks never run on load. read the store once and seed D.

local function SavedSlider(Flag, Fallback)
    local Store = Night.Config and Night.Config.Game and Night.Config.Game.Sliders
    local Value = Store and Store[Flag]
    if typeof(Value) == "table" then
        Value = Value.Value2
    end
    if type(Value) == "number" then
        return Value
    end
    return Fallback
end

local function SavedDropdown(Flag, Fallback)
    local Store = Night.Config and Night.Config.Game and Night.Config.Game.Dropdowns
    local Value = Store and Store[Flag]
    if type(Value) == "table" then
        Value = Value[1]
    end
    if type(Value) == "string" and Value ~= "" then
        return Value
    end
    return Fallback
end

D.ThrowDelay = SavedSlider("RBTSThrowDelay", D.ThrowDelay)
D.SellDelay = SavedSlider("RBTSSellDelay", D.SellDelay)
D.SellRing = SavedDropdown("RBTSSellRing", D.SellRing)
D.BladeDelay = SavedSlider("RBTSBladeDelay", D.BladeDelay)
D.EnergyDelay = SavedSlider("RBTSEnergyDelay", D.EnergyDelay)
D.RankDelay = SavedSlider("RBTSRankDelay", D.RankDelay)
D.AuraDelay = SavedSlider("RBTSAuraBuyDelay", D.AuraDelay)
D.PerkDelay = SavedSlider("RBTSPerkDelay1", D.PerkDelay)
D.BossDelay = SavedSlider("RBTSBossDelay", D.BossDelay)
D.BossRange = SavedSlider("RBTSBossRange", D.BossRange)
D.Egg = SavedDropdown("RBTSEggName", D.Egg)
D.EggDelay = SavedSlider("RBTSEggDelay", D.EggDelay)
D.EggQuantity = SavedSlider("RBTSEggAmount", D.EggQuantity)
D.ChestDelay = SavedSlider("RBTSChestDelay", D.ChestDelay)

---------- loop bookkeeping ----------

local Tokens = {}

local function StartLoop(Name, Body, Delay)
    Tokens[Name] = (Tokens[Name] or 0) + 1
    local Token = Tokens[Name]
    task.spawn(function()
        while Tokens[Name] == Token do
            local Ok, Step = pcall(Body)
            local Wait = Delay
            if type(Delay) == "function" then
                Wait = Delay()
            end
            if Ok and type(Step) == "number" then
                Wait = Step
            end
            task.wait(math.max(tonumber(Wait) or 0.1, 0.05))
        end
    end)
end

local function StopLoop(Name)
    Tokens[Name] = (Tokens[Name] or 0) + 1
end

---------- remotes ----------

local function Invoke(Verb, ...)
    if not RF then
        return false
    end
    local Result = table.pack(pcall(RF.InvokeServer, RF, Verb, ...))
    if not Result[1] then
        return false
    end
    return table.unpack(Result, 2, Result.n)
end

local function Fire(Verb, ...)
    if not RE then
        return false
    end
    local Ok, Result = pcall(RE.FireServer, RE, Verb, ...)
    return Ok and Result
end

---------- character ----------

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
    return Char, Root, Humanoid
end

local function BladeTool()
    local Char = Character()
    if not Char then
        return nil
    end
    local Tool = Char:FindFirstChildWhichIsA("Tool")
    if Tool then
        return Tool
    end
    local Pack = lp:FindFirstChild("Backpack")
    Tool = Pack and Pack:FindFirstChildWhichIsA("Tool")
    if not Tool then
        return nil
    end
    local _, _, Humanoid = Character()
    if Humanoid then
        pcall(function()
            Humanoid:EquipTool(Tool)
        end)
    end
    return Tool
end

local function ThrowOnce()
    local Tool = BladeTool()
    if Tool then
        local Ok = pcall(function()
            Tool:Activate()
        end)
        if Ok then
            return true
        end
    end
    local _, Root = Character()
    if not Root then
        return false
    end
    return Fire("Throw", Root.Position + Vector3.new(0, D.ThrowHeight, -40))
end

---------- selling ----------

local function RingCollider(Ring)
    local Collider = Ring:FindFirstChild("Collider")
    if Collider and Collider:IsA("BasePart") then
        return Collider
    end
    return nil
end

local function SellRings()
    local Ignore = ws:FindFirstChild("Ignore")
    local Rings = Ignore and Ignore:FindFirstChild("Rings")
    local List = {}
    if not Rings then
        return List
    end
    for _, Ring in Rings:GetChildren() do
        local Index = tonumber(string.match(Ring.Name, "^(%d+)Sell$"))
        local Collider = RingCollider(Ring)
        if Index and Collider then
            table.insert(List, {Ring = Ring, Collider = Collider, Index = Index})
        end
    end
    table.sort(List, function(A, B)
        return A.Index > B.Index
    end)
    return List
end

local function SellRingList()
    local List = {"Auto"}
    local Found = SellRings()
    if #Found == 0 then
        -- rings not replicated yet, the game ships 27 islands
        for Index = 1, 27 do
            table.insert(List, "Island " .. Index)
        end
        return List
    end
    local Numbers = {}
    for _, Entry in Found do
        table.insert(Numbers, Entry.Index)
    end
    table.sort(Numbers)
    for _, Index in Numbers do
        table.insert(List, "Island " .. Index)
    end
    return List
end

local function SellOnce()
    local Power = Data and Data:FindFirstChild("Stats") and Data.Stats:FindFirstChild("Power")
    if Power and Power.Value <= 0 then
        return false
    end

    local Wanted = tonumber(string.match(D.SellRing, "%d+")) or 0
    local Ring, Collider
    for _, Entry in SellRings() do
        if Wanted == 0 or Entry.Index == Wanted then
            Ring, Collider = Entry.Ring, Entry.Collider
            break
        end
    end
    if not Collider then
        return false
    end

    if D.SellTeleport then
        local Char, Root = Character()
        if not Char then
            return false
        end
        if (Root.Position - Collider.Position).Magnitude > 8 then
            Root.CFrame = CFrame.new(Collider.Position + Vector3.new(0, 4, 0))
            task.wait(0.25)
        end
    end

    return Invoke("SellPower", Collider)
end

---------- bosses ----------

local function BossFolder()
    for _, Object in ws:GetChildren() do
        if Object.Name == "Boss" then
            return Object
        end
    end
    return nil
end

local function BossList()
    local List = {}
    local Folder = BossFolder()
    if Folder then
        for _, Boss in Folder:GetChildren() do
            local Torso = Boss:FindFirstChild("Torso")
            local HP = Boss:FindFirstChild("HP")
            if Torso and Torso:IsA("BasePart") and HP and HP:IsA("ValueBase") and HP.Value > 0 then
                table.insert(List, {Model = Boss, Torso = Torso})
            end
        end
    end
    return List
end

local function NearestBoss(Range)
    local _, Root = Character()
    if not Root then
        return nil
    end
    local Best, BestDistance = nil, Range
    for _, Boss in BossList() do
        local Distance = (Boss.Torso.Position - Root.Position).Magnitude
        if Distance < BestDistance then
            Best, BestDistance = Boss, Distance
        end
    end
    return Best, BestDistance
end

---------- eggs ----------

local EggFallback = {
    "BasicEgg", "MoonEgg", "DirtEgg", "TreeEgg", "AquaEgg", "LavaEgg",
    "FrozenEgg", "CyberEgg", "CandyEgg", "SharpEgg", "ElectricEgg",
    "RadioactiveEgg", "BlossomEgg", "PlasmaEgg", "DemonEgg", "MonochromeEgg",
    "AngelicEgg", "CrystalEgg", "AncientEgg", "GlitchEgg", "SteampunkEgg",
    "SuperEgg", "SpookyEgg", "AbstractEgg", "FutureEgg", "SpaceEgg", "IceEgg",
}

local function EggFolder()
    return ws:FindFirstChild("Eggs")
end

local function EggNames()
    local Folder = EggFolder()
    local Seen, List = {}, {}
    if Folder then
        for _, Egg in Folder:GetChildren() do
            if Egg:FindFirstChild("Egg") and not Seen[Egg.Name] then
                Seen[Egg.Name] = true
                table.insert(List, Egg.Name)
            end
        end
    end
    if #List == 0 then
        for _, Name in EggFallback do
            table.insert(List, Name)
        end
    end
    table.sort(List)
    return List
end

local function EggPart(Name)
    local Folder = EggFolder()
    local Egg = Folder and Folder:FindFirstChild(Name)
    return Egg and Egg:FindFirstChild("Egg") or nil
end

local function HatchOnce()
    local Part = EggPart(D.Egg)
    if D.EggTeleport and Part then
        local _, Root = Character()
        if Root and (Root.Position - Part.Position).Magnitude > 12 then
            Root.CFrame = CFrame.new(Part.Position + Vector3.new(0, 5, 0))
            task.wait(0.2)
        end
    end

    local First, Pet = Invoke("BuyEgg", D.Egg)
    if type(First) == "number" then
        -- the server refused the speed and told us how long to wait
        return First * 2 + 0.1
    end
    if First == true then
        return D.EggDelay
    end
    return D.EggDelay
end

---------- chests ----------

local function Chests()
    local List = {}
    local Folder = ws:FindFirstChild("Chest")
    if not Folder then
        return List
    end
    for _, Chest in Folder:GetChildren() do
        local Top = Chest:FindFirstChild("Top")
        if Top and Top:IsA("BasePart") then
            table.insert(List, {Name = Chest.Name, Top = Top})
        end
    end
    return List
end

local function CollectOnce()
    local Done = 0
    for _, Chest in Chests() do
        if D.ChestTeleport then
            local _, Root = Character()
            if Root then
                Root.CFrame = CFrame.new(Chest.Top.Position + Vector3.new(0, 5, 0))
                task.wait(0.2)
            end
        end
        if Invoke("Collect", Chest.Name) ~= false then
            Done = Done + 1
        end
    end
    return Done
end

---------- perk slots ----------

local function PerkSlotName(Slot)
    local Perks = rep:FindFirstChild("Perks")
    local Value = Perks and Perks:FindFirstChild(tostring(Slot))
    if Value and type(Value.Value) == "string" and Value.Value ~= "" then
        return Value.Value
    end
    return "Slot " .. Slot
end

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
        TabInfo = "Boss farming and boss aura",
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
        TabInfo = "Hatch the egg you pick",
        Dashboard = Night.Dashboard
    }),
    Extra = Dashboard.NewTab({
        Name = "Extra",
        Icon = "rbxassetid://116522046546969",
        TabInfo = "Chests, islands and gamepasses",
        Dashboard = Night.Dashboard
    })
}

---------- autofarm ----------

local AutoThrowing = tabs.Autofarm.Functions.NewModule({
    Name = "Auto Throwing",
    Description = "Activates the equipped blade on a loop",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSAutoThrow",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Throw", function()
                ThrowOnce()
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
    Max = 2,
    Default = 0.35,
    Decimals = 2,
    Flag = "RBTSThrowDelay",
    Callback = function(self, Value)
        D.ThrowDelay = tonumber(Value) or D.ThrowDelay
    end
})

local AutoSell = tabs.Autofarm.Functions.NewModule({
    Name = "Auto Sell",
    Description = "Sells your power at a sell ring",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSAutoSell",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Sell", function()
                SellOnce()
            end, function()
                return D.SellDelay
            end)
        else
            StopLoop("Sell")
        end
    end
})

AutoSell.Functions.Settings.Slider({
    Name = "Auto Sell Delay",
    Description = "Seconds between sells",
    Min = 0.5,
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
    Description = "Island whose ring is used, Auto takes the highest",
    Options = SellRingList(),
    Default = "Auto",
    SelectLimit = 1,
    Flag = "RBTSSellRing",
    Callback = function(self, Value)
        if type(Value) == "table" then
            Value = Value[1]
        end
        if type(Value) == "string" then
            D.SellRing = Value
        end
    end
})

AutoSell.Functions.Settings.MiniToggle({
    Name = "Teleport To Ring",
    Description = "Steps onto the ring before selling",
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
        SellOnce()
    end
})

local function UpgradeModule(Name, Description, Flag, Verb, Arg, DelayFn)
    return tabs.Autofarm.Functions.NewModule({
        Name = Name,
        Description = Description,
        Icon = "rbxassetid://137816060476796",
        Flag = Flag,
        Callback = function(self, Enabled)
            if Enabled then
                StartLoop(Flag, function()
                    if Arg == nil then
                        return Invoke(Verb)
                    end
                    return Invoke(Verb, Arg)
                end, DelayFn or 1)
            else
                StopLoop(Flag)
            end
        end
    })
end

local BuyBlades = UpgradeModule("Auto Buy All Blades", "BuyBlade(true) until the shop is empty",
    "RBTSBuyBlades", "BuyBlade", true, function()
    return D.BladeDelay
end)

BuyBlades.Functions.Settings.Slider({
    Name = "Buy Delay",
    Description = "Seconds between shop calls",
    Min = 0.5,
    Max = 10,
    Default = 1,
    Decimals = 1,
    Flag = "RBTSBladeDelay",
    Callback = function(self, Value)
        D.BladeDelay = tonumber(Value) or 1
    end
})

local BuyEnergies = UpgradeModule("Auto Buy All Energies", "BuyEnergy(true) until the shop is empty",
    "RBTSBuyEnergies", "BuyEnergy", true, function()
    return D.EnergyDelay
end)

BuyEnergies.Functions.Settings.Slider({
    Name = "Buy Delay",
    Description = "Seconds between shop calls",
    Min = 0.5,
    Max = 10,
    Default = 1,
    Decimals = 1,
    Flag = "RBTSEnergyDelay",
    Callback = function(self, Value)
        D.EnergyDelay = tonumber(Value) or 1
    end
})

local BuyRanks = UpgradeModule("Auto Buy Ranks", "Buys the next rank whenever you can pay",
    "RBTSBuyRanks", "BuyRank", nil, function()
    return D.RankDelay
end)

BuyRanks.Functions.Settings.Slider({
    Name = "Buy Delay",
    Description = "Seconds between rank ups",
    Min = 1,
    Max = 15,
    Default = 1.5,
    Decimals = 1,
    Flag = "RBTSRankDelay",
    Callback = function(self, Value)
        D.RankDelay = tonumber(Value) or 1.5
    end
})

local BuyAuras = UpgradeModule("Auto Buy All Auras", "BuyAura(true), paid in souls",
    "RBTSBuyAuras", "BuyAura", true, function()
    return D.AuraDelay
end)

BuyAuras.Functions.Settings.Slider({
    Name = "Buy Delay",
    Description = "Seconds between aura buys",
    Min = 0.5,
    Max = 10,
    Default = 1,
    Decimals = 1,
    Flag = "RBTSAuraBuyDelay",
    Callback = function(self, Value)
        D.AuraDelay = tonumber(Value) or 1
    end
})

local function PerkModule(Slot)
    local Module = UpgradeModule("Auto Buy Perk " .. Slot,
        "Upgrades perk slot " .. Slot .. " (" .. PerkSlotName(Slot) .. ")",
        "RBTSBuyPerk" .. Slot, "BuyPerk", tostring(Slot), function()
        return D.PerkDelay
    end)

    Module.Functions.Settings.Slider({
        Name = "Buy Delay",
        Description = "Seconds between perk buys",
        Min = 1,
        Max = 15,
        Default = 1.5,
        Decimals = 1,
        Flag = "RBTSPerkDelay" .. Slot,
        Callback = function(self, Value)
            D.PerkDelay = tonumber(Value) or 1.5
        end
    })
    return Module
end

PerkModule(1)
PerkModule(2)
PerkModule(3)

---------- bosses ----------

local BossFarm = tabs.Bosses.Functions.NewModule({
    Name = "Autofarm Bosses",
    Description = "Teleports onto the boss and stabs it to death",
    Icon = "rbxassetid://136782547250878",
    Flag = "RBTSBossFarm",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("BossFarm", function()
                local Boss, Distance = NearestBoss(math.huge)
                if not Boss then
                    return
                end
                local _, Root = Character()
                if not Root then
                    return
                end
                if Distance > 8 then
                    Root.CFrame = CFrame.new(Boss.Torso.Position + Vector3.new(0, 4, 0))
                    task.wait(0.15)
                end
                Root.CFrame = CFrame.new(Root.Position, Boss.Torso.Position)
                ThrowOnce()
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
    Max = 2,
    Default = 0.3,
    Decimals = 2,
    Flag = "RBTSBossDelay",
    Callback = function(self, Value)
        D.BossDelay = tonumber(Value) or D.BossDelay
    end
})

local BossAura = tabs.Bosses.Functions.NewModule({
    Name = "Boss Aura",
    Description = "Face and stab every boss inside the radius",
    Icon = "rbxassetid://136782547250878",
    Flag = "RBTSBossAura",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("BossAura", function()
                local Boss = NearestBoss(D.BossRange)
                local _, Root = Character()
                if not Boss or not Root then
                    return
                end
                Root.CFrame = CFrame.new(Root.Position, Boss.Torso.Position)
                ThrowOnce()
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
    Min = 20,
    Max = 500,
    Default = 120,
    Flag = "RBTSBossRange",
    Callback = function(self, Value)
        D.BossRange = tonumber(Value) or D.BossRange
    end
})

BossAura.Functions.Settings.Button({
    Name = "Teleport To Boss",
    Description = "Jump onto the nearest live boss",
    Flag = "RBTSBossTP",
    Callback = function()
        local Boss = NearestBoss(math.huge)
        local _, Root = Character()
        if Boss and Root then
            Root.CFrame = CFrame.new(Boss.Torso.Position + Vector3.new(0, 4, 0))
        end
    end
})

---------- pets ----------

local EvolvePets = tabs.Pets.Functions.NewModule({
    Name = "Auto Evolve All",
    Description = "EvolveAll on a loop",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEvolveAll",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("EvolveAll", function()
                Invoke("EvolveAll")
            end, 2)
        else
            StopLoop("EvolveAll")
        end
    end
})

EvolvePets.Functions.Settings.Button({
    Name = "Evolve Now",
    Description = "Evolve every pet once",
    Flag = "RBTSEvolveNow",
    Callback = function()
        local Evolved = Invoke("EvolveAll")
        if type(Evolved) == "number" then
            Notify.Send({Description = "Evolved " .. Evolved .. " pets", Duration = 4})
        end
    end
})

EvolvePets.Functions.Settings.MiniToggle({
    Name = "Auto Evolve Gamepass",
    Description = "Also flip the game's own AutoEvolve setting",
    Default = false,
    Flag = "RBTSAutoEvolveGP",
    Callback = function(self, Enabled)
        Fire("Setting", "AutoEvolve", Enabled and true or false)
    end
})

local EquipBest = tabs.Pets.Functions.NewModule({
    Name = "Auto Equip Best Pets",
    Description = "EquipBest every five seconds",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEquipBest",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("EquipBest", function()
                Invoke("EquipBest")
            end, 5)
        else
            StopLoop("EquipBest")
        end
    end
})

EquipBest.Functions.Settings.Button({
    Name = "Equip Best Now",
    Description = "Equip the strongest pets once",
    Flag = "RBTSEquipNow",
    Callback = function()
        Invoke("EquipBest")
    end
})

EquipBest.Functions.Settings.Button({
    Name = "Unequip All",
    Description = "Take every pet off",
    Flag = "RBTSUnequipAll",
    Callback = function()
        Invoke("UnequipAllPets")
    end
})

---------- eggs ----------

local Hatch = tabs.Eggs.Functions.NewModule({
    Name = "Auto Hatch",
    Description = "Buys the selected egg over and over",
    Icon = "rbxassetid://79994571770852",
    Flag = "RBTSEggAuto",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Egg", function()
                return HatchOnce()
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
    Options = EggNames(),
    Default = "SharpEgg",
    SelectLimit = 1,
    Flag = "RBTSEggName",
    Callback = function(self, Value)
        if type(Value) == "table" then
            Value = Value[1]
        end
        if type(Value) == "string" and Value ~= "" then
            D.Egg = Value
        end
    end
})

Hatch.Functions.Settings.Slider({
    Name = "Hatch Delay",
    Description = "Seconds between buys, the server can ask for longer",
    Min = 0.2,
    Max = 10,
    Default = 0.5,
    Decimals = 2,
    Flag = "RBTSEggDelay",
    Callback = function(self, Value)
        D.EggDelay = tonumber(Value) or D.EggDelay
    end
})

Hatch.Functions.Settings.Slider({
    Name = "Hatch Amount",
    Description = "Eggs bought by Hatch Now",
    Min = 1,
    Max = 100,
    Default = 5,
    Flag = "RBTSEggAmount",
    Callback = function(self, Value)
        D.EggQuantity = math.floor(tonumber(Value) or 5)
    end
})

Hatch.Functions.Settings.MiniToggle({
    Name = "Teleport To Egg",
    Description = "Stand on the egg before buying",
    Default = true,
    Flag = "RBTSEggTP",
    Callback = function(self, Enabled)
        D.EggTeleport = Enabled
    end
})

Hatch.Functions.Settings.Button({
    Name = "Hatch Now",
    Description = "Buy the selected egg as often as the amount says",
    Flag = "RBTSEggNow",
    Callback = function()
        local Amount = math.clamp(D.EggQuantity, 1, 100)
        task.spawn(function()
            for _ = 1, Amount do
                local Step = HatchOnce()
                task.wait(type(Step) == "number" and Step or D.EggDelay)
            end
        end)
    end
})

Hatch.Functions.Settings.Button({
    Name = "Go To Egg",
    Description = "Teleport to the selected egg",
    Flag = "RBTSEggGo",
    Callback = function()
        local Part = EggPart(D.Egg)
        local _, Root = Character()
        if Part and Root then
            Root.CFrame = CFrame.new(Part.Position + Vector3.new(0, 5, 0))
        end
    end
})

---------- extra ----------

local ChestsModule = tabs.Extra.Functions.NewModule({
    Name = "Auto Collect Chests",
    Description = "Calls Collect for every chest",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSChests",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Chests", function()
                CollectOnce()
            end, function()
                return D.ChestDelay
            end)
        else
            StopLoop("Chests")
        end
    end
})

ChestsModule.Functions.Settings.Slider({
    Name = "Collect Delay",
    Description = "Seconds between sweeps",
    Min = 1,
    Max = 15,
    Default = 3,
    Decimals = 1,
    Flag = "RBTSChestDelay",
    Callback = function(self, Value)
        D.ChestDelay = tonumber(Value) or D.ChestDelay
    end
})

ChestsModule.Functions.Settings.MiniToggle({
    Name = "Teleport To Chest",
    Description = "Walk onto each chest before collecting",
    Default = true,
    Flag = "RBTSChestTP",
    Callback = function(self, Enabled)
        D.ChestTeleport = Enabled
    end
})

local UnlockIslands = tabs.Extra.Functions.NewModule({
    Name = "Unlock All Islands",
    Description = "UnlockWorld for every island pad",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSUnlock",
    Callback = function(self, Enabled)
        if not Enabled then
            return
        end
        task.spawn(function()
            local Ignore = ws:FindFirstChild("Ignore")
            local Pads = Ignore and Ignore:FindFirstChild("UnlockWorld")
            local Sent = 0
            if Pads then
                for _, Pad in Pads:GetChildren() do
                    local Index = tonumber(Pad.Name)
                    if Index then
                        Fire("UnlockWorld", Index)
                        Sent = Sent + 1
                        task.wait(0.2)
                    end
                end
            end
            Notify.Send({Description = "Tried " .. Sent .. " islands", Duration = 4})
        end)
    end
})

local Gamepasses = tabs.Extra.Functions.NewModule({
    Name = "Free Gamepasses",
    Description = "Flips the local GP values to true",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSGamepass",
    Callback = function(self, Enabled)
        if not Enabled then
            return
        end
        local GPFolder = Data and Data:FindFirstChild("GP")
        if not GPFolder then
            return
        end
        for _, Value in GPFolder:GetChildren() do
            pcall(function()
                Value.Value = true
            end)
        end
    end
})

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

local function InstallRecorder()
    if not (hookmetamethod and newcclosure and getnamecallmethod) then
        return false
    end
    return pcall(function()
        local Original
        Original = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            if Recorder.Enabled then
                local Args, Count = {...}, select("#", ...)
                pcall(function()
                    local Method = getnamecallmethod()
                    if Method == "InvokeServer" or Method == "FireServer" then
                        if typeof(self) == "Instance" and (self.ClassName == "RemoteEvent" or self.ClassName == "RemoteFunction") then
                            local Parts = {}
                            for Index = 1, math.min(Count, 5) do
                                table.insert(Parts, Describe(Args[Index]))
                            end
                            local Line = Method .. "  " .. self.Name .. "(" .. table.concat(Parts, ", ") .. ")"
                            table.insert(Recorder.Lines, Line)
                            if #Recorder.Lines > 200 then
                                table.remove(Recorder.Lines, 1)
                            end
                            local Key = Method .. "|" .. self.Name .. "|" .. tostring(Args[1])
                            if not Recorder.Seen[Key] then
                                Recorder.Seen[Key] = true
                                Notify.Send({Description = Line, Duration = 8, Flag = "RBTSRemote"})
                            end
                        end
                    end
                end)
            end
            return Original(self, ...)
        end))
    end)
end

local RecorderReady = InstallRecorder()

local RecorderModule = tabs.Extra.Functions.NewModule({
    Name = "Remote Recorder",
    Description = "Shows every remote the game fires",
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
    Name = "Copy Log",
    Description = "Put the capture on the clipboard",
    Flag = "RBTSCopyLog",
    Callback = function()
        local Text = table.concat(Recorder.Lines, "\n")
        pcall(function()
            setclipboard(Text)
        end)
        Notify.Send({Description = "Copied " .. #Recorder.Lines .. " calls", Duration = 4})
    end
})

RecorderModule.Functions.Settings.Button({
    Name = "Clear Log",
    Description = "Empty the capture",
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