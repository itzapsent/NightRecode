-- Night / Games / 4704006941.lua
-- [5000X] Blade Throwing Simulator
--
-- Every remote here came out of the game's own LocalScripts (saveinstance dump),
-- or out of a captured RemoteSpy call, not out of guessing.
--
--   RF  ("SellPower", ringCollider)        sells standing anywhere, the server
--                                          uses the collider you hand it
--   RF  ("BuyBlade"|"BuyEnergy"|"BuyAura", true)   ok, item, name
--   RF  ("BuyRank")  ("BuyJump")  ("BuyPerk", "1"|"2"|"3")
--   RF  ("BuyEgg", eggName)                true, pet  |  number = bought too fast
--   RF  ("EvolveAll") ("Evolve", pet) ("EquipPet", name) ("EquipBest")
--   RF  ("UnequipAllPets") ("Collect", chestName) ("Codes", code)
--   RE  ("Throw", aimPoint, leftHand)      aimPoint is a world position
--   RE  ("HitBoss", bossModel)             damages a live boss from anywhere
--   RE  ("UnlockWorld", n) ("TelePets", cf) ("Setting", "AutoEvolve", bool)
--
-- Nothing in this file moves the character. No clicks, no tool activation, no
-- cooldowns: loops run at frame rate and only back off when a remote says there
-- is nothing left to do.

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

local Egg = "SharpEgg"

---------- robux prompts ----------
-- a failed buy pops a Robux prompt; the prompt lives in CoreGui, so removing it
-- there needs no metamethod hook and cannot crash the client.

do
    local Ok, CoreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if Ok and CoreGui then
        local function Clear()
            local App = CoreGui:FindFirstChild("PurchasePromptApp")
            if App then
                pcall(function()
                    App:Destroy()
                end)
            end
        end

        Clear()

        local LastClear = os.clock()
        table.insert(Night.Connections, CoreGui.ChildAdded:Connect(function(Child)
            if Child.Name ~= "PurchasePromptApp" then
                return
            end
            if os.clock() - LastClear < 0.5 then
                return
            end
            LastClear = os.clock()
            task.defer(function()
                pcall(function()
                    Child:Destroy()
                end)
            end)
        end))
    end
end

---------- egg pick ----------

do
    local Saved = Night.Config and Night.Config.Game and Night.Config.Game.Dropdowns
    local Value = Saved and Saved.RBTSEggPick
    if typeof(Value) == "table" then
        Value = Value[1]
    end
    if type(Value) == "string" and Value ~= "" then
        Egg = Value
    end
end

---------- loop bookkeeping ----------

local Tokens = {}
local LoopErrors = {}

-- a body may return a number to idle for that long. anything else means "go
-- again on the next frame", which is as fast as the client can call.
local function StartLoop(Name, Body)
    Tokens[Name] = (Tokens[Name] or 0) + 1
    local Token = Tokens[Name]
    task.spawn(function()
        while Tokens[Name] == Token do
            local Ok, Idle = pcall(Body)
            if not Ok then
                if not LoopErrors[Name] then
                    LoopErrors[Name] = true
                    Notify.Send({Description = Name .. ": " .. tostring(Idle), Duration = 10})
                end
                Idle = 1
            end
            task.wait(type(Idle) == "number" and Idle or 0)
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

local function Root()
    local Char = lp.Character
    if not Char then
        return nil
    end
    local Root = Char:FindFirstChild("HumanoidRootPart")
    local Humanoid = Char:FindFirstChildWhichIsA("Humanoid")
    if not Root or not Humanoid or Humanoid.Health <= 0 then
        return nil
    end
    return Root
end

local function Power()
    local Stats = Data and Data:FindFirstChild("Stats")
    local Value = Stats and Stats:FindFirstChild("Power")
    return Value and Value.Value or 0
end

---------- throwing ----------

-- the server broadcasts RE("Throw", aimPoint, character, ...) to nearby clients
-- after a throw it accepted, so the count here is proof a throw really happened
local Throws = 0

if RE then
    table.insert(Night.Connections, RE.OnClientEvent:Connect(function(Verb, _, Who)
        if Verb == "Throw" and (Who == lp.Character or Who == nil) then
            Throws = Throws + 1
        end
    end))
end

---------- bosses ----------

local function BossList()
    local List = {}
    local Folder = ws:FindFirstChild("Boss")
    if not Folder then
        return List
    end
    for _, Boss in Folder:GetChildren() do
        local Torso = Boss:FindFirstChild("Torso")
        local HP = Boss:FindFirstChild("HP")
        if Torso and Torso:IsA("BasePart") and HP and HP:IsA("ValueBase") and HP.Value > 0 then
            List[#List + 1] = {Model = Boss, Torso = Torso, HP = HP}
        end
    end
    return List
end

local function NearestBoss()
    local Mine = Root()
    if not Mine then
        return nil
    end
    local Best, BestDistance
    for _, Boss in BossList() do
        local Distance = (Boss.Torso.Position - Mine.Position).Magnitude
        if not BestDistance or Distance < BestDistance then
            Best, BestDistance = Boss, Distance
        end
    end
    return Best, BestDistance
end

local function ThrowAt(Target)
    if Target then
        Fire("Throw", Target, false)
    end
end

local function ThrowForward()
    local Mine = Root()
    if not Mine then
        return 0.5
    end
    local Boss, Distance = NearestBoss()
    if Boss and Distance and Distance < 500 then
        ThrowAt(Boss.Torso.Position)
        return
    end
    local Look = Mine.CFrame.LookVector
    local Flat = Vector3.new(Look.X, 0, Look.Z)
    if Flat.Magnitude < 0.01 then
        Flat = Vector3.new(0, 0, -1)
    end
    ThrowAt(Mine.Position + Flat.Unit * 120)
end

---------- selling ----------

-- highest ring the game has. the server does not need you to stand on it.
local function RingCollider()
    local Ignore = ws:FindFirstChild("Ignore")
    local Rings = Ignore and Ignore:FindFirstChild("Rings")
    if not Rings then
        return nil
    end

    local BestIndex, BestPart = 0, nil
    for _, Ring in Rings:GetChildren() do
        local Index = tonumber(string.match(Ring.Name, "^(%d+)Sell$"))
        local Collider = Ring:FindFirstChild("Collider")
        if Index and Index > BestIndex and Collider and Collider:IsA("BasePart") then
            BestIndex, BestPart = Index, Collider
        end
    end
    return BestPart
end

local function SellOnce()
    if Data and Power() <= 0 then
        return 0.25
    end
    local Collider = RingCollider()
    if not Collider then
        return 1
    end
    Invoke("SellPower", Collider)
end

---------- eggs ----------

-- exact child order of ReplicatedStorage.Eggs: the order the eggs sit across the
-- islands. workspace.Eggs only streams nearby islands, so never build the list
-- from it.
local EggOrder = {
    "BasicEgg", "MoonEgg", "DirtEgg", "TreeEgg", "AquaEgg", "LavaEgg",
    "FrozenEgg", "CyberEgg", "CandyEgg", "SharpEgg", "ElectricEgg",
    "RadioactiveEgg", "BlossomEgg", "PlasmaEgg", "DemonEgg", "MonochromeEgg",
    "AngelicEgg", "CrystalEgg", "AncientEgg", "GlitchEgg", "SteampunkEgg",
    "ToxicPotion", "SuperEgg", "SpookyEgg", "AbstractEgg", "FutureEgg",
    "SpaceEgg", "MoneyBag", "Tree", "Tree2", "IceEgg",
}

local function HatchOnce()
    -- the server answers a number when you are too fast; that is its limit, not
    -- ours, so wait exactly as long as it asks and nothing more
    local Ok = Invoke("BuyEgg", Egg)
    if type(Ok) == "number" then
        return Ok * 2 + 0.1
    end
end

---------- chests ----------

local function ChestNames()
    local List = {}
    local Folder = ws:FindFirstChild("Chest")
    if not Folder then
        return List
    end
    for _, Chest in Folder:GetChildren() do
        if Chest:FindFirstChild("Top") then
            List[#List + 1] = Chest.Name
        end
    end
    return List
end

local function CollectAll()
    local List = ChestNames()
    for _, Name in List do
        Invoke("Collect", Name)
    end
    if #List == 0 then
        return 1
    end
end

---------- stats readouts ----------

local function Stat(Name)
    local Stats = Data and Data:FindFirstChild("Stats")
    local Value = Stats and Stats:FindFirstChild(Name)
    return Value and Value.Value or 0
end

local function PetFolder()
    return Data and Data:FindFirstChild("Pets")
end

local function PetCount()
    local Folder = PetFolder()
    return Folder and #Folder:GetChildren() or 0
end

-- cheapest pet we own, used as the dupe subject
local function CheapPet()
    local Folder = PetFolder()
    if not Folder then
        return nil
    end
    local Best, BestPower
    for _, Pet in Folder:GetChildren() do
        local Power = Pet:FindFirstChild("Power")
        local Value = Power and Power.Value or 0
        if not BestPower or Value < BestPower then
            Best, BestPower = Pet, Value
        end
    end
    return Best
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
        TabInfo = "Boss farming and boss damage",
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
        TabInfo = "Chests and islands",
        Dashboard = Night.Dashboard
    })
}

---------- autofarm ----------

tabs.Autofarm.Functions.NewModule({
    Name = "Auto Throwing",
    Description = "Fires Throw at the nearest boss, or straight ahead",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSThrow",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Throw", ThrowForward)
        else
            StopLoop("Throw")
        end
    end
})

tabs.Autofarm.Functions.NewModule({
    Name = "Auto Sell",
    Description = "Sells your power at the highest sell ring, from anywhere",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSSell",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Sell", SellOnce)
        else
            StopLoop("Sell")
        end
    end
})

-- buy loops stop calling as soon as the remote says there is nothing to buy, so
-- the shop is not hammered and the blade is not re-equipped over and over
local function BuyLoop(Name, Description, Flag, Verb, Arg)
    tabs.Autofarm.Functions.NewModule({
        Name = Name,
        Description = Description,
        Icon = "rbxassetid://137816060476796",
        Flag = Flag,
        Callback = function(self, Enabled)
            if Enabled then
                StartLoop(Flag, function()
                    local Ok = Arg ~= nil and Invoke(Verb, Arg) or Invoke(Verb)
                    if Ok == nil or Ok == false then
                        -- nothing affordable left: idle instead of hammering the
                        -- shop, which was re-equipping the blade every second
                        return 0.5
                    end
                end)
            else
                StopLoop(Flag)
            end
        end
    })
end

BuyLoop("Auto Buy All Blades", "Buys every affordable blade", "RBTSBlades", "BuyBlade", true)
BuyLoop("Auto Buy All Energies", "Buys every affordable energy", "RBTSEnergies", "BuyEnergy", true)
BuyLoop("Auto Buy All Auras", "Buys every affordable aura", "RBTSAuras", "BuyAura", true)
BuyLoop("Auto Buy Ranks", "Buys the next rank when you can pay", "RBTSRanks", "BuyRank", nil)

for Slot = 1, 3 do
    BuyLoop("Auto Buy Perk " .. Slot, "Upgrades perk slot " .. Slot, "RBTSPerk" .. Slot, "BuyPerk", tostring(Slot))
end

---------- bosses ----------

tabs.Bosses.Functions.NewModule({
    Name = "Autofarm Bosses",
    Description = "Throws at every live boss and fires HitBoss",
    Icon = "rbxassetid://136782547250878",
    Flag = "RBTSBossFarm",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("BossFarm", function()
                local List = BossList()
                if #List == 0 then
                    return 0.5
                end
                for _, Boss in List do
                    ThrowAt(Boss.Torso.Position)
                    Fire("HitBoss", Boss.Model)
                end
            end)
        else
            StopLoop("BossFarm")
        end
    end
})

tabs.Bosses.Functions.NewModule({
    Name = "Boss Aura",
    Description = "HitBoss at every live boss on the map",
    Icon = "rbxassetid://136782547250878",
    Flag = "RBTSBossAura",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("BossAura", function()
                local List = BossList()
                if #List == 0 then
                    return 0.5
                end
                for _, Boss in List do
                    Fire("HitBoss", Boss.Model)
                end
            end)
        else
            StopLoop("BossAura")
        end
    end
})

---------- pets ----------

tabs.Pets.Functions.NewModule({
    Name = "Auto Evolve All",
    Description = "EvolveAll over and over",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEvolve",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Evolve", function()
                Invoke("EvolveAll")
                return 0.2
            end)
        else
            StopLoop("Evolve")
        end
    end
})

tabs.Pets.Functions.NewModule({
    Name = "Auto Equip Best Pets",
    Description = "EquipBest over and over",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEquipBest",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("EquipBest", function()
                Invoke("EquipBest")
                return 0.5
            end)
        else
            StopLoop("EquipBest")
        end
    end
})

---------- eggs ----------

local Hatch = tabs.Eggs.Functions.NewModule({
    Name = "Auto Hatch",
    Description = "Buys the selected egg as fast as the server allows",
    Icon = "rbxassetid://79994571770852",
    Flag = "RBTSEggAuto",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Egg", HatchOnce)
        else
            StopLoop("Egg")
        end
    end
})

Hatch.Functions.Settings.Dropdown({
    Name = "Egg",
    Description = "Which egg the hatcher buys",
    Options = EggOrder,
    Default = "SharpEgg",
    SelectLimit = 1,
    Flag = "RBTSEggPick",
    Callback = function(self, Value)
        if type(Value) == "table" then
            Value = Value[1]
        end
        if type(Value) == "string" and Value ~= "" then
            Egg = Value
        end
    end
})

---------- extra ----------

tabs.Extra.Functions.NewModule({
    Name = "Collect All Chests",
    Description = "Collects every chest by name, no walking",
    Icon = "rbxassetid://72575228899700",
    Flag = "RBTSChests",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Chests", CollectAll)
        else
            StopLoop("Chests")
        end
    end
})

-- MultiSell is handed an array of pet instances and the server pays per entry
-- while removing the pets it was given. Sending one instance many times is the
-- dupe: either it pays for every copy, or it refuses. The notification says
-- which, so this stays a probe instead of a blind loop.
tabs.Extra.Functions.NewModule({
    Name = "Dupe Pets (MultiSell)",
    Description = "Sends the same pet 25 times in one sell and reports the coins",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSDupePets",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("DupePets", function()
                local Pet = CheapPet()
                if not Pet then
                    return 2
                end

                local List = {}
                for Index = 1, 25 do
                    List[Index] = Pet
                end

                local Before = Stat("Coins")
                local Ok, Sold, Gain = Invoke("MultiSell", List)
                local After = Stat("Coins")

                if After > Before then
                    Notify.Send({
                        Description = "MultiSell paid " .. tostring(After - Before) .. " coins, server said " .. tostring(Sold) .. " pets for " .. tostring(Gain),
                        Duration = 8
                    })
                else
                    Notify.Send({Description = "MultiSell refused: " .. tostring(Ok) .. " / " .. tostring(Sold), Duration = 8})
                end

                return 2
            end)
        else
            StopLoop("DupePets")
        end
    end
})

-- the four quest claims are bare FireServer calls with no arguments, and the
-- reward is a permanent speed tier. If the server only looks at the stat and not
-- at a claimed flag, this climbs without ever farming.
tabs.Extra.Functions.NewModule({
    Name = "Quest Claim Spam",
    Description = "Fires all four quest claims and reports any tier that moves",
    Icon = "rbxassetid://116522046546969",
    Flag = "RBTSQuests",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Quests", function()
                local Before = {
                    QuestCoins = Stat("QuestCoins"),
                    QuestBoss = Stat("QuestBoss"),
                    QuestKills = Stat("QuestKills"),
                    QuestHours = Stat("QuestHours")
                }

                Fire("QuestCoins")
                Fire("QuestBoss")
                Fire("QuestKills")
                Fire("QuestHours")

                for Name, Old in Before do
                    local New = Stat(Name)
                    if New ~= Old then
                        Notify.Send({Description = Name .. " tier " .. tostring(Old) .. " -> " .. tostring(New), Duration = 8})
                    end
                end

                return 0.2
            end)
        else
            StopLoop("Quests")
        end
    end
})

-- Evolve takes a pet instance and turns five matching ones into the evolved pet.
-- Sending a pet we do not have five of, or the same one repeatedly, shows whether
-- the server trusts the instance it was handed.
tabs.Extra.Functions.NewModule({
    Name = "Evolve Probe",
    Description = "Evolves the cheapest pet once and reports the result",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEvolveProbe",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("EvolveProbe", function()
                local Pet = CheapPet()
                if not Pet then
                    return 2
                end
                local Before = PetCount()
                local Ok = Invoke("Evolve", Pet)
                task.wait(0.2)
                local After = PetCount()
                Notify.Send({
                    Description = "Evolve -> " .. tostring(Ok) .. " | pets " .. Before .. " -> " .. After,
                    Duration = 8
                })
                return 3
            end)
        else
            StopLoop("EvolveProbe")
        end
    end
})

tabs.Extra.Functions.NewModule({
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
                        task.wait(0.15)
                    end
                end
            end
            Notify.Send({Description = "Tried " .. Sent .. " islands", Duration = 4})
        end)
    end
})

Notify.Send({
    Description = "Blade Throwing Simulator loaded",
    Duration = 5
})