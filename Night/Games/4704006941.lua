-- Night / Games / 4704006941.lua
-- [5000X] Blade Throwing Simulator
--
-- Remotes came out of the game's own LocalScripts (saveinstance dump) and a
-- captured RemoteSpy call, not out of guessing.
--
--   RF  ("SellPower", ringCollider)        sells from anywhere, the server uses
--                                          the collider you hand it
--   RF  ("BuyBlade"|"BuyEnergy"|"BuyAura", true)    ok, item, name
--   RF  ("BuyBlade"|"BuyEnergy"|"BuyAura", false)   one at a time
--   RF  ("EquipBlade"|"EquipEnergy"|"EquipAura", index)
--   RF  ("BuyRank")  ("BuyJump")  ("BuyPerk", "1"|"2"|"3")
--   RF  ("BuyEgg", eggName)                true, pet  |  number = bought too fast
--   RF  ("EvolveAll") ("Evolve", petInstance) ("EquipPet", name) ("EquipBest")
--   RF  ("UnequipAllPets") ("Collect", chestName) ("Codes", code)
--   RE  ("Throw", aimPoint, leftHand)      aimPoint is a world position
--   RE  ("HitBoss", bossModel)             damages a live boss from anywhere
--   RE  ("UnlockWorld", n) ("TelePets", cf) ("Setting", "AutoEvolve", bool)
--
-- Buying never equips: the game buys, then Equip is a separate RF call. The buy
-- modules carry an Equip Best button for that one manual equip per click (no
-- auto-equip loop, which fought the hotbar every second).
--
-- No mouse clicks on gameplay, no teleports. Loops run at frame rate and only
-- back off when a remote says there is nothing to do. Anti AFK is the one place a
-- VirtualUser input is used, and only after the player has been idle for 20 minutes.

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

---------- settings ----------

-- every delay starts at 0. the sliders exist so you can slow a loop down when
-- the server starts dropping calls, not because anything needs waiting.
local D = {
    Aim = "Forward",
    ThrowDelay = 0,
    SellDelay = 0,
    SellRing = "Auto",
    BladeDelay = 0,
    EnergyDelay = 0,
    AuraDelay = 0,
    RankDelay = 0,
    PerkDelay1 = 0,
    PerkDelay2 = 0,
    PerkDelay3 = 0,
    BossDelay = 0,
    BossRange = 120,
    EvolveDelay = 0,
    EquipDelay = 0,
    Egg = "SharpEgg",
    HatchDelay = 0,
}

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
    if typeof(Value) == "table" then
        Value = Value[1]
    end
    if type(Value) == "string" and Value ~= "" then
        return Value
    end
    return Fallback
end

D.Aim = SavedDropdown("RBTSAim2", D.Aim)
D.ThrowDelay = SavedSlider("RBTSTDelay2", D.ThrowDelay)
D.SellDelay = SavedSlider("RBTSSDelay", D.SellDelay)
D.SellRing = SavedDropdown("RBTSSRing", D.SellRing)
D.BladeDelay = SavedSlider("RBTSBladesDelay", D.BladeDelay)
D.EnergyDelay = SavedSlider("RBTSEnergiesDelay", D.EnergyDelay)
D.AuraDelay = SavedSlider("RBTSAurasDelay", D.AuraDelay)
D.RankDelay = SavedSlider("RBTSRanksDelay", D.RankDelay)
D.PerkDelay1 = SavedSlider("RBTSPerk1Delay", D.PerkDelay1)
D.PerkDelay2 = SavedSlider("RBTSPerk2Delay", D.PerkDelay2)
D.PerkDelay3 = SavedSlider("RBTSPerk3Delay", D.PerkDelay3)
D.BossDelay = SavedSlider("RBTSBossD", D.BossDelay)
D.BossRange = SavedSlider("RBTSBossR", D.BossRange)
D.EvolveDelay = SavedSlider("RBTSEvoD", D.EvolveDelay)
D.EquipDelay = SavedSlider("RBTSEquipD", D.EquipDelay)
D.Egg = SavedDropdown("RBTSEggPick", D.Egg)
D.HatchDelay = SavedSlider("RBTSHatchD", D.HatchDelay)

---------- robux prompts ----------

-- The game's own client scripts call MarketplaceService:PromptProductPurchase and
-- :PromptGamePassPurchase (shop buttons and the AutoEvolve gamepass check), which
-- is where the Robux window keeps coming from. A __namecall hook swallows those
-- calls before they reach Roblox, and the CoreGui sweep catches one already open.
local PromptMethods = {
    PromptProductPurchase = true,
    PromptGamePassPurchase = true,
    PromptPurchase = true,
    PromptBundlePurchase = true,
    PromptPremiumPurchase = true,
    PromptSubscriptionPurchase = true,
    PromptThirdPartyPurchase = true
}

local PromptNames = {
    PurchasePromptApp = true,
    RobloxPromptGui = true,
    PurchasePrompt = true
}

local Market
pcall(function()
    Market = game:GetService("MarketplaceService")
end)

local OldNamecall
local PromptWatcher

local function SweepPrompts()
    local Ok, CoreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if not (Ok and CoreGui) then
        return
    end
    for Name in PromptNames do
        local Gui = CoreGui:FindFirstChild(Name)
        if Gui then
            pcall(function()
                Gui:Destroy()
            end)
        end
    end
end

local function BlockPrompts()
    if not Market then
        return
    end

    if not OldNamecall then
        local Wrap = newcclosure or function(Fn)
            return Fn
        end
        local Ok = pcall(function()
            OldNamecall = hookmetamethod(game, "__namecall", Wrap(function(Self, ...)
                if Self == Market then
                    local Method = getnamecallmethod and getnamecallmethod()
                    if Method and PromptMethods[Method] then
                        return
                    end
                end
                return OldNamecall(Self, ...)
            end))
        end)
        if not Ok then
            OldNamecall = nil
        end
    end

    SweepPrompts()

    if PromptWatcher then
        return
    end

    local Ok, CoreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if not (Ok and CoreGui) then
        return
    end

    local LastSweep = os.clock()
    PromptWatcher = CoreGui.ChildAdded:Connect(function(Child)
        if not PromptNames[Child.Name] then
            return
        end
        if os.clock() - LastSweep < 1 then
            return
        end
        LastSweep = os.clock()
        task.defer(function()
            pcall(function()
                Child:Destroy()
            end)
        end)
    end)
    table.insert(Night.Connections, PromptWatcher)
end

local function UnblockPrompts()
    if PromptWatcher then
        pcall(function()
            PromptWatcher:Disconnect()
        end)
        PromptWatcher = nil
    end
    if OldNamecall then
        local Old = OldNamecall
        OldNamecall = nil
        pcall(function()
            hookmetamethod(game, "__namecall", Old)
        end)
    end
end

local function SetPromptBlock(On)
    if On then
        BlockPrompts()
    else
        UnblockPrompts()
    end
end

---------- anti afk ----------

-- Roblox raises Idled after roughly 20 minutes without input and disconnects on
-- the next one. One controller capture plus a right click resets that timer, and
-- it only fires once the player is already idle, so it never touches live play
-- (no left clicks, no tool activation).
local VirtualUser = Functions.cloneref(game:GetService("VirtualUser")) :: VirtualUser
local AntiAfkConnection

local function SetAntiAfk(On)
    if On then
        if AntiAfkConnection then
            return
        end
        AntiAfkConnection = lp.Idled:Connect(function()
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new(0.5, 0.5))
            end)
        end)
        table.insert(Night.Connections, AntiAfkConnection)
    else
        if AntiAfkConnection then
            pcall(function()
                AntiAfkConnection:Disconnect()
            end)
            AntiAfkConnection = nil
        end
    end
end

-- saved module state wins over the shipped default, and this runs before the
-- game config is applied, so a module the user turned off stays off
local SavedModules = (Night.Config and Night.Config.Game and Night.Config.Game.Modules) or {}
SetPromptBlock(SavedModules.RBTSPrompts ~= false)
SetAntiAfk(SavedModules.RBTSAntiAfk ~= false)

---------- loop bookkeeping ----------

local Tokens = {}
local LoopErrors = {}

-- body may return a number to idle that long. the delay argument is either a
-- number or a function returning one.
local function StartLoop(Name, Body, Delay)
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

            local Wait = Delay
            if type(Wait) == "function" then
                local Good, Value = pcall(Wait)
                Wait = Good and Value or 0
            end
            if type(Idle) == "number" then
                Wait = Idle
            end

            task.wait(math.max(tonumber(Wait) or 0, 0))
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

---------- character and stats ----------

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

local function Stat(Name)
    local Stats = Data and Data:FindFirstChild("Stats")
    local Value = Stats and Stats:FindFirstChild(Name)
    return Value and Value.Value or 0
end

local function Power()
    return Stat("Power")
end

---------- throwing ----------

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

local function NearestBoss(Range)
    local Mine = Root()
    if not Mine then
        return nil
    end
    local Best, BestDistance = nil, Range
    for _, Boss in BossList() do
        local Distance = (Boss.Torso.Position - Mine.Position).Magnitude
        if Distance < BestDistance then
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

-- The game hides the blade you are holding on every throw:
--
--     Tool.Handle.Transparency = 1        -- the copy is in the air
--     wait(0.5)
--     Tool.Handle.Transparency = 0        -- shown again
--
-- so a throw loop blanks the blade half a second at a time, which looks exactly
-- like equipping and unequipping. Nothing in this script hides a blade, so the
-- held handle is simply never allowed to become invisible: the moment the game
-- sets it, it is put back. The thrown copy is a clone in workspace.Ignore and is
-- not touched.
local Guarded = {}

local function GuardPart(Part)
    if not Part or Guarded[Part] then
        return
    end
    Guarded[Part] = true
    Part.Transparency = 0
    table.insert(Night.Connections, Part:GetPropertyChangedSignal("Transparency"):Connect(function()
        if Part.Transparency > 0 then
            Part.Transparency = 0
        end
    end))
end

local function GuardTool(Tool)
    for _, Name in ipairs({"Handle", "LeftHandle"}) do
        GuardPart(Tool:FindFirstChild(Name))
    end
    table.insert(Night.Connections, Tool.ChildAdded:Connect(function(Child)
        if Child:IsA("BasePart") then
            GuardPart(Child)
        end
    end))
end

local function GuardCharacter()
    local Char = lp.Character
    if not Char then
        return
    end
    for _, Child in ipairs(Char:GetChildren()) do
        if Child:IsA("Tool") then
            GuardTool(Child)
        end
    end
    table.insert(Night.Connections, Char.ChildAdded:Connect(function(Child)
        if Child:IsA("Tool") then
            GuardTool(Child)
        end
    end))
end

GuardCharacter()
lp.CharacterAdded:Connect(function()
    task.wait(0.5)
    GuardCharacter()
end)

local function AimPoint()
    local Mine = Root()
    if not Mine then
        return nil
    end

    if D.Aim == "Boss" then
        local Boss = NearestBoss(D.BossRange)
        if Boss then
            return Boss.Torso.Position
        end
    elseif D.Aim == "Mouse" then
        local Ok, Hit = pcall(function()
            return lp:GetMouse().Hit
        end)
        if Ok and Hit and (Hit.Position - Mine.Position).Magnitude < 1000 then
            return Hit.Position
        end
    end

    local Look = Mine.CFrame.LookVector
    local Flat = Vector3.new(Look.X, 0, Look.Z)
    if Flat.Magnitude < 0.01 then
        Flat = Vector3.new(0, 0, -1)
    end
    return Mine.Position + Flat.Unit * 120
end

-- Throw as fast as possible: one Throw remote per frame, no waiting on the
-- server's broadcast and no cooldown. The only skipped frame is one where the
-- held blade's Handle has not replicated yet (firing then is what made the
-- game's handler die on Tool.Handle); the loop tries again next frame.
local function ThrowOnce()
    local Char = lp.Character
    local Tool = Char and Char:FindFirstChildOfClass("Tool")
    if not Tool then
        return 0.25
    end
    if not Tool:FindFirstChild("Handle") then
        return 0
    end

    local Point = AimPoint()
    if not Point then
        return 0.25
    end

    ThrowAt(Point)
end


---------- selling ----------

local function Rings()
    local Ignore = ws:FindFirstChild("Ignore")
    return Ignore and Ignore:FindFirstChild("Rings")
end

local function RingList()
    local Folder = Rings()
    local Found, List = {}, {}
    if Folder then
        for _, Ring in Folder:GetChildren() do
            local Index = tonumber(string.match(Ring.Name, "^(%d+)Sell$"))
            local Collider = Ring:FindFirstChild("Collider")
            if Index and Collider and Collider:IsA("BasePart") then
                Found[#Found + 1] = Index
            end
        end
    end
    table.sort(Found)
    for _, Index in Found do
        List[#List + 1] = "Island " .. Index
    end
    List[#List + 1] = "Auto"
    return List
end

-- highest ring the game has, or the one picked in the dropdown
local function RingCollider()
    local Folder = Rings()
    if not Folder then
        return nil
    end

    local Wanted = tonumber(string.match(D.SellRing, "%d+")) or 0
    local BestIndex, BestPart = 0, nil
    for _, Ring in Folder:GetChildren() do
        local Index = tonumber(string.match(Ring.Name, "^(%d+)Sell$"))
        local Collider = Ring:FindFirstChild("Collider")
        if Index and Collider and Collider:IsA("BasePart") then
            if Wanted > 0 and Index == Wanted then
                return Collider
            end
            if Index > BestIndex then
                BestIndex, BestPart = Index, Collider
            end
        end
    end
    return BestPart
end

local function SellOnce()
    if Power() <= 0 then
        return 0.2
    end
    local Collider = RingCollider()
    if not Collider then
        return 1
    end
    Invoke("SellPower", Collider)
end

---------- blades ----------
-- buying does not equip. the game equips with EquipBlade(index), so after a buy
-- the highest owned blade is put on, which is what keeps the new weapon in hand.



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
    -- the server answers a number when you are too fast; that is its limit, so
    -- wait exactly as long as it asks and not a millisecond longer
    -- the game's own code waits the number it gets back times two plus a tenth
    -- of a second, which is why hatching felt dead. the server is the one that
    -- decides when the next egg is allowed, so we just ask again right away and
    -- take whichever answer is not "too fast"
    local Answer = Invoke("BuyEgg", D.Egg)
    if type(Answer) == "number" then
        return 0.05
    end
    return D.HatchDelay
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
        TabInfo = "Quests, gamepasses and islands",
        Dashboard = Night.Dashboard
    }),
    Misc = Dashboard.NewTab({
        Name = "Misc",
        Icon = "rbxassetid://72575228899700",
        TabInfo = "Anti AFK and Robux prompt blocking",
        Dashboard = Night.Dashboard
    })
}

---------- autofarm ----------

local AutoThrowing = tabs.Autofarm.Functions.NewModule({
    Name = "Auto Throwing",
    Description = "Fires Throw at your aim over and over",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSThrow",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Throw", ThrowOnce, function()
                return D.ThrowDelay
            end)
        else
            StopLoop("Throw")
        end
    end
})

AutoThrowing.Functions.Settings.Dropdown({
    Name = "Aim",
    Description = "Where the blade is thrown",
    Options = {"Forward", "Mouse", "Boss"},
    Default = "Forward",
    SelectLimit = 1,
    Flag = "RBTSAim2",
    Callback = function(self, Value)
        if type(Value) == "table" then
            Value = Value[1]
        end
        if type(Value) == "string" then
            D.Aim = Value
        end
    end
})

AutoThrowing.Functions.Settings.Slider({
    Name = "Throw Delay",
    Description = "Seconds between throws, 0 is as fast as the client goes",
    Min = 0,
    Max = 2,
    Default = 0,
    Decimals = 2,
    Flag = "RBTSTDelay2",
    Callback = function(self, Value)
        D.ThrowDelay = tonumber(Value) or 0
    end
})

local AutoSell = tabs.Autofarm.Functions.NewModule({
    Name = "Auto Sell",
    Description = "Sells your power at a sell ring, from anywhere",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSSell",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Sell", SellOnce, function()
                return D.SellDelay
            end)
        else
            StopLoop("Sell")
        end
    end
})

AutoSell.Functions.Settings.Dropdown({
    Name = "Sell Ring",
    Description = "Which island ring is used, Auto takes the highest",
    Options = RingList(),
    Default = "Auto",
    SelectLimit = 1,
    Flag = "RBTSSRing",
    Callback = function(self, Value)
        if type(Value) == "table" then
            Value = Value[1]
        end
        if type(Value) == "string" then
            D.SellRing = Value
        end
    end
})

AutoSell.Functions.Settings.Slider({
    Name = "Sell Delay",
    Description = "Seconds between sells",
    Min = 0,
    Max = 10,
    Default = 0,
    Decimals = 1,
    Flag = "RBTSSDelay",
    Callback = function(self, Value)
        D.SellDelay = tonumber(Value) or 0
    end
})

-- buy loops stop calling when the remote says nothing was bought, so the shop is
-- not hammered and the blade is not re-equipped over and over
local function BuyModule(Name, Description, Flag, Verb, Arg, DelayKey, DelayFlag)
    local Module = tabs.Autofarm.Functions.NewModule({
        Name = Name,
        Description = Description,
        Icon = "rbxassetid://137816060476796",
        Flag = Flag,
        Callback = function(self, Enabled)
            if Enabled then
                StartLoop(Flag, function()
                    -- nothing bought means the shop had nothing affordable. calling
                    -- again and again made the server rebuild the blade tool every
                    -- second, which is the requip he kept seeing
                    local Blades = Verb == "BuyBlade" and Stat("Blades") or nil
                    local Ok = Arg ~= nil and Invoke(Verb, Arg) or Invoke(Verb)
                    if Ok == nil or Ok == false then
                        return 2
                    end
                    if Blades and Stat("Blades") == Blades then
                        return 2
                    end
                end, function()
                    return D[DelayKey]
                end)
            else
                StopLoop(Flag)
            end
        end
    })

    Module.Functions.Settings.Slider({
        Name = "Buy Delay",
        Description = "Seconds between shop calls, 0 is continuous",
        Min = 0,
        Max = 10,
        Default = 0,
        Decimals = 1,
        Flag = DelayFlag,
        Callback = function(self, Value)
            D[DelayKey] = tonumber(Value) or 0
        end
    })

    return Module
end

local function EquipButton(Module, Text, Verb, OwnedStat, CurrentStat)
    Module.Functions.Settings.Button({
        Name = Text,
        Description = "Equips the best one you own, once",
        Flag = "RBTS" .. Verb .. "Now",
        Callback = function()
            local Owned = Stat(OwnedStat)
            if Owned > 0 and Stat(CurrentStat) ~= Owned then
                Invoke(Verb, Owned)
            end
        end
    })
end

local BladesModule = BuyModule("Auto Buy All Blades", "Buys every affordable blade",
    "RBTSBlades", "BuyBlade", true, "BladeDelay", "RBTSBladesDelay")
EquipButton(BladesModule, "Equip Best Blade", "EquipBlade", "Blades", "Blade")

local EnergiesModule = BuyModule("Auto Buy All Energies", "Buys every affordable energy",
    "RBTSEnergies", "BuyEnergy", true, "EnergyDelay", "RBTSEnergiesDelay")
EquipButton(EnergiesModule, "Equip Best Energy", "EquipEnergy", "Energys", "Energy")

local AurasModule = BuyModule("Auto Buy All Auras", "Buys every affordable aura",
    "RBTSAuras", "BuyAura", true, "AuraDelay", "RBTSAurasDelay")
EquipButton(AurasModule, "Equip Best Aura", "EquipAura", "Auras", "Aura")
BuyModule("Auto Buy Ranks", "Buys the next rank when you can pay",
    "RBTSRanks", "BuyRank", nil, "RankDelay", "RBTSRanksDelay")

for Slot = 1, 3 do
    local PerkModule = BuyModule("Auto Buy Perk " .. Slot, "Upgrades perk slot " .. Slot,
        "RBTSPerk" .. Slot, "BuyPerk", tostring(Slot), "PerkDelay" .. Slot, "RBTSPerk" .. Slot .. "Delay")

    PerkModule.Functions.Settings.Button({
        Name = "Buy Once",
        Description = "One perk call on slot " .. Slot,
        Flag = "RBTSPerkOnce" .. Slot,
        Callback = function()
            Invoke("BuyPerk", tostring(Slot))
        end
    })
end

---------- bosses ----------

local BossFarm = tabs.Bosses.Functions.NewModule({
    Name = "Autofarm Bosses",
    Description = "HitBoss at every live boss on the map",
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
                    Fire("HitBoss", Boss.Model)
                end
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
    Description = "Seconds between boss attacks",
    Min = 0,
    Max = 2,
    Default = 0,
    Decimals = 2,
    Flag = "RBTSBossD",
    Callback = function(self, Value)
        D.BossDelay = tonumber(Value) or 0
    end
})

local BossAura = tabs.Bosses.Functions.NewModule({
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
            end, function()
                return D.BossDelay
            end)
        else
            StopLoop("BossAura")
        end
    end
})

BossAura.Functions.Settings.Slider({
    Name = "Boss Aim Range",
    Description = "Studs for Auto Throwing's Boss aim (Boss Aura itself hits every boss)",
    Min = 20,
    Max = 500,
    Default = 120,
    Flag = "RBTSBossR",
    Callback = function(self, Value)
        D.BossRange = tonumber(Value) or 120
    end
})

---------- pets ----------

local Evolve = tabs.Pets.Functions.NewModule({
    Name = "Auto Evolve All",
    Description = "EvolveAll over and over",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEvolve",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("Evolve", function()
                Invoke("EvolveAll")
            end, function()
                return D.EvolveDelay
            end)
        else
            StopLoop("Evolve")
        end
    end
})

Evolve.Functions.Settings.Slider({
    Name = "Evolve Delay",
    Description = "Seconds between EvolveAll calls",
    Min = 0,
    Max = 10,
    Default = 0,
    Decimals = 1,
    Flag = "RBTSEvoD",
    Callback = function(self, Value)
        D.EvolveDelay = tonumber(Value) or 0
    end
})

Evolve.Functions.Settings.Button({
    Name = "Evolve Once",
    Description = "One EvolveAll call",
    Flag = "RBTSEvoOnce",
    Callback = function()
        local Count = Invoke("EvolveAll")
        if type(Count) == "number" then
            Notify.Send({Description = "Evolved " .. Count .. " pets", Duration = 4})
        end
    end
})

local EquipBest = tabs.Pets.Functions.NewModule({
    Name = "Auto Equip Best Pets",
    Description = "EquipBest over and over",
    Icon = "rbxassetid://123989691251374",
    Flag = "RBTSEquipBest",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("EquipBest", function()
                Invoke("EquipBest")
            end, function()
                return D.EquipDelay
            end)
        else
            StopLoop("EquipBest")
        end
    end
})

EquipBest.Functions.Settings.Slider({
    Name = "Equip Delay",
    Description = "Seconds between EquipBest calls",
    Min = 0,
    Max = 30,
    Default = 0,
    Decimals = 1,
    Flag = "RBTSEquipD",
    Callback = function(self, Value)
        D.EquipDelay = tonumber(Value) or 0
    end
})

EquipBest.Functions.Settings.Button({
    Name = "Unequip All",
    Description = "Takes every pet off",
    Flag = "RBTSUnequip",
    Callback = function()
        Invoke("UnequipAllPets")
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
            StartLoop("Egg", HatchOnce, function()
                return D.HatchDelay
            end)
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
            D.Egg = Value
        end
    end
})

Hatch.Functions.Settings.Slider({
    Name = "Hatch Delay",
    Description = "Extra seconds between buys, the server can ask for more",
    Min = 0,
    Max = 10,
    Default = 0,
    Decimals = 2,
    Flag = "RBTSHatchD",
    Callback = function(self, Value)
        D.HatchDelay = tonumber(Value) or 0
    end
})

---------- extra ----------

-- the four quest claims are bare FireServer calls with no arguments and the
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

-- Free gamepasses: the GP booleans are read by the client scripts (DoubleSpeed
-- walk speed, InfiniteJump, and effects like them), so setting them locally
-- applies. Reapplied on a loop in case anything resets them.
tabs.Extra.Functions.NewModule({
    Name = "Free Gamepasses",
    Description = "Sets every gamepass boolean to true locally",
    Icon = "rbxassetid://116522046546969",
    Flag = "RBTSFreeGP",
    Callback = function(self, Enabled)
        if Enabled then
            StartLoop("FreeGP", function()
                local GP = Data and Data:FindFirstChild("GP")
                if GP then
                    for _, Pass in GP:GetChildren() do
                        if Pass:IsA("BoolValue") then
                            Pass.Value = true
                        end
                    end
                end
                return 0.5
            end)
        else
            StopLoop("FreeGP")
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

---------- misc ----------

tabs.Misc.Functions.NewModule({
    Name = "Anti AFK",
    Description = "Stops Roblox kicking you after 20 minutes idle",
    Icon = "rbxassetid://112131645518908",
    Flag = "RBTSAntiAfk",
    Default = true,
    Callback = function(self, Enabled)
        SetAntiAfk(Enabled)
    end
})

tabs.Misc.Functions.NewModule({
    Name = "No Robux Prompts",
    Description = "Blocks the game's Robux purchase popups",
    Icon = "rbxassetid://137816060476796",
    Flag = "RBTSPrompts",
    Default = true,
    Callback = function(self, Enabled)
        SetPromptBlock(Enabled)
    end
})

Notify.Send({
    Description = "Blade Throwing Simulator loaded",
    Duration = 5
})