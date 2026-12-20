--drift.lol
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local lp = Players.LocalPlayer

local function safeGet(url)
    local fn = (game and (game.HttpGet or game.HttpGetAsync)) or HttpGet or httpget
    if not fn then return nil, "no HttpGet" end
    local ok, res = pcall(fn, url)
    if not ok then return nil, res end
    return res
end

local function safeLoad(src)
    local compiler = loadstring or load or (getgenv and getgenv().loadstring) or (getgenv and getgenv().load)
    if not compiler then return nil, "no loadstring/load" end
    local ok, fn = pcall(compiler, src)
    if not ok then return nil, fn end
    return fn
end

local function wrap(fn)
    if newcclosure then
        local ok, res = pcall(newcclosure, fn)
        if ok then return res end
    end
    return fn
end

local function getEnvFn()
    if getrenv then
        local ok, f = pcall(getrenv)
        if ok and f then return f end
    end
    if getfenv then return getfenv end
    return _G
end

local function getRequireEnv()
    if not getfenv then return nil end
    local ok, env = pcall(getfenv, require)
    if ok then return env end
    return nil
end

local Bypass = {
    kickImmune = false,
    mtShield = false,
    telemetryNull = false,
    controllerLock = false,
    earlyInjection = false,
    hooks = {},
    refs = {},
    captured = {},
    voidCount = 0,
    voidVoids = 0,
    scanThreads = {},
    initHooks = {},
    pressure = 0.7,
}

local VOID_CONTROLLER_NAMES = {
    "MiscellaneousController",
    "CameraSecurity",
    "AnalyticsPipelineController",
    "SecurityController",
    "TelemetryController",
    "DetectionController",
    "AntiCheatController",
    "MovementValidator",
}

local Voidspam = {
    enabled = false,
    rate = 120,
    pressure = 0.7,
    burstMax = 60,
    burstWindow = 1,
    burstCount = 0,
    burstResetAt = 0,
    mirror = {},
    mirrorMax = 80,
    probers = {},
    threads = {},
    conns = {},
    watchdogConn = nil,
    totalCalls = 0,
    totalVoids = 0,
}

local function randomVoidReturn()
    local roll = math.random(4)
    if roll == 1 then return nil
    elseif roll == 2 then return false
    elseif roll == 3 then return {}
    else return nil, nil, nil, nil, nil, nil, nil, nil end
end

local function tallyProber()
    local tb = debug.traceback()
    for line in string.gmatch(tb, "[^\n]+") do
        for _, name in ipairs(VOID_CONTROLLER_NAMES) do
            if line:find(name, 1, true) then
                local entry = Voidspam.probers[name]
                if not entry then
                    entry = { name = name, hits = 0, last = 0 }
                    Voidspam.probers[name] = entry
                end
                entry.hits = entry.hits + 1
                entry.last = tick()
                return
            end
        end
    end
end

local function mirrorPush(url, body)
    table.insert(Voidspam.mirror, 1, {
        url = tostring(url),
        body = tostring(body or ""),
        time = os.date("%H:%M:%S"),
    })
    while #Voidspam.mirror > Voidspam.mirrorMax do
        table.remove(Voidspam.mirror)
    end
end

local function burstAllow()
    local now = tick()
    if now > Voidspam.burstResetAt then
        Voidspam.burstCount = 0
        Voidspam.burstResetAt = now + Voidspam.burstWindow
    end
    if Voidspam.burstCount >= Voidspam.burstMax then
        return false
    end
    Voidspam.burstCount = Voidspam.burstCount + 1
    return true
end

local function deepHookTable(tbl, prefix, depth)
    depth = depth or 0
    if depth > 4 or type(tbl) ~= "table" then return end
    for k, v in pairs(tbl) do
        local key = prefix .. "." .. tostring(k)
        if type(v) == "function" then
            if not Bypass.hooks[key] then
                local orig = v
                local wrapped = function(...)
                    Voidspam.totalCalls = Voidspam.totalCalls + 1
                    if Voidspam.enabled and burstAllow() then
                        tallyProber()
                        if math.random() < Voidspam.pressure then
                            Voidspam.totalVoids = Voidspam.totalVoids + 1
                            Bypass.voidVoids = Bypass.voidVoids + 1
                            Bypass.voidCount = Bypass.voidCount + 1
                            return randomVoidReturn()
                        end
                    end
                    return orig(...)
                end
                local ok = pcall(function() tbl[k] = wrapped end)
                if ok then
                    Bypass.hooks[key] = true
                    Bypass.refs[key] = { tbl = tbl, key = k, wrapped = wrapped, orig = orig }
                end
            end
        elseif type(v) == "table" then
            deepHookTable(v, key, depth + 1)
        end
    end
end

local function installEarlyInjection()
    if Bypass.earlyInjection then return true end
    if not hookfunction then return false end
    local ok = pcall(function()
        local oldGetService = game.GetService
        Bypass.initHooks.getService = hookfunction(oldGetService, wrap(function(self, name, ...)
            local svc = oldGetService(self, name, ...)
            if (name == "ReplicatedStorage" or name == "ServerStorage") and not Bypass.captured["_svc_" .. name] then
                Bypass.captured["_svc_" .. name] = svc
                task.spawn(function()
                    task.wait(0.05)
                    local reqEnv = getRequireEnv()
                    for _, desc in ipairs(svc:GetDescendants()) do
                        if desc:IsA("ModuleScript") then
                            local n = desc.Name
                            for _, target in ipairs(VOID_CONTROLLER_NAMES) do
                                if n == target or n:find(target) then
                                    if reqEnv and reqEnv[desc] then reqEnv[desc] = nil end
                                    break
                                end
                            end
                        end
                    end
                end)
            end
            return svc
        end))
    end)
    if ok then Bypass.earlyInjection = true return true end
    return false
end

local function installKickHook()
    if Bypass.hooks.kick then return end
    if not hookfunction then return end
    pcall(function()
        local oldKick = lp.Kick
        Bypass.hooks.kick = true
        hookfunction(oldKick, wrap(function(self, ...)
            if Bypass.kickImmune then
                Bypass.voidCount = Bypass.voidCount + 1
                return nil
            end
            return oldKick(self, ...)
        end))
    end)
end

local function installMetatableHook()
    if Bypass.hooks.mt then return end
    if not hookfunction then return end
    pcall(function()
        local env = getEnvFn()
        local oldMT = env and env.setmetatable or setmetatable
        local newMT
        newMT = hookfunction(oldMT, wrap(function(t, mt)
            if Bypass.mtShield and type(mt) == "table" then
                local mode = rawget(mt, "__mode")
                if mode then
                    local tb = debug.traceback()
                    if tb:find("MiscellaneousController")
                    or tb:find("CameraSecurity")
                    or tb:find("AnalyticsPipelineController")
                    or tb:find("SecurityController")
                    or tb:find("AntiCheatController") then
                        Bypass.voidCount = Bypass.voidCount + 1
                        Bypass.voidVoids = Bypass.voidVoids + 1
                        return newMT({1, 2, 3}, {})
                    end
                end
            end
            return newMT(t, mt)
        end))
        Bypass.hooks.mt = true
    end)
end

local function installTelemetryHook()
    if Bypass.hooks.telemetry then return end
    if not hookfunction then return end
    pcall(function()
        local oldPost = HttpService.PostAsync
        hookfunction(oldPost, wrap(function(self, url, body, ...)
            local lower = string.lower(tostring(url))
            local isTelemetry = lower:find("telemetry")
                or lower:find("analytics")
                or lower:find("detect")
                or lower:find("log")
                or lower:find("report")
                or lower:find("anticheat")
            if isTelemetry then
                mirrorPush(url, body)
                if Bypass.telemetryNull then
                    Bypass.voidCount = Bypass.voidCount + 1
                    Bypass.voidVoids = Bypass.voidVoids + 1
                    return "{}"
                end
            end
            return oldPost(self, url, body, ...)
        end))
        Bypass.hooks.telemetry = true
    end)
end

local function startControllerScanner()
    if Bypass.scanThreads[1] then return end
    table.insert(Bypass.scanThreads, task.spawn(function()
        while Bypass.controllerLock do
            task.wait(0.4)
            for _, name in ipairs(VOID_CONTROLLER_NAMES) do
                local ctrl = rawget(_G, name)
                if ctrl and type(ctrl) == "table" then
                    deepHookTable(ctrl, name)
                end
            end
            pcall(function()
                local reqEnv = getRequireEnv()
                if reqEnv then
                    for k, v in pairs(reqEnv) do
                        if type(v) == "table" and type(k) == "userdata" and k.Name then
                            if k.Name:find("Controller") or k.Name:find("Security")
                            or k.Name:find("Analytics") or k.Name:find("Telemetry") then
                                deepHookTable(v, k.Name)
                            end
                        end
                    end
                end
            end)
            for _, desc in ipairs(game:GetDescendants()) do
                if desc:IsA("ModuleScript") then
                    local n = desc.Name
                    if n:find("Controller") or n:find("Security")
                    or n:find("Analytics") or n:find("Telemetry") or n:find("AntiCheat") then
                        local key = "mod_" .. desc:GetFullName()
                        if not Bypass.hooks[key] then
                            pcall(function()
                                local m = require(desc)
                                if type(m) == "table" then
                                    deepHookTable(m, n)
                                    Bypass.hooks[key] = true
                                end
                            end)
                        end
                    end
                end
            end
        end
    end))
end

local function stopControllerScanner()
    for _, t in ipairs(Bypass.scanThreads) do pcall(task.cancel, t) end
    Bypass.scanThreads = {}
end

local function startWatchdog()
    if Voidspam.watchdogConn then return end
    Voidspam.watchdogConn = task.spawn(function()
        while Voidspam.enabled do
            task.wait(1.0)
            for key, ref in pairs(Bypass.refs) do
                pcall(function()
                    if ref.tbl[ref.key] ~= ref.wrapped then
                        ref.tbl[ref.key] = ref.wrapped
                    end
                end)
            end
            for _, name in ipairs(VOID_CONTROLLER_NAMES) do
                local ctrl = rawget(_G, name)
                if ctrl and type(ctrl) == "table" then
                    deepHookTable(ctrl, name)
                end
            end
        end
    end)
end

local function stopWatchdog()
    if Voidspam.watchdogConn then
        pcall(task.cancel, Voidspam.watchdogConn)
        Voidspam.watchdogConn = nil
    end
end

local function startVoidspam()
    if Voidspam.enabled then return end
    Voidspam.enabled = true
    table.insert(Voidspam.conns, RunService.Heartbeat:Connect(function()
        if not Voidspam.enabled then return end
        for _, name in ipairs(VOID_CONTROLLER_NAMES) do
            local ctrl = rawget(_G, name)
            if ctrl and type(ctrl) == "table" then deepHookTable(ctrl, name) end
        end
    end))
    table.insert(Voidspam.threads, task.spawn(function()
        while Voidspam.enabled do
            task.wait(1 / Voidspam.rate)
            for _, name in ipairs(VOID_CONTROLLER_NAMES) do
                local ctrl = rawget(_G, name)
                if ctrl and type(ctrl) == "table" then
                    deepHookTable(ctrl, name)
                end
            end
        end
    end))
    startWatchdog()
end

local function stopVoidspam()
    Voidspam.enabled = false
    for _, c in ipairs(Voidspam.conns) do pcall(function() c:Disconnect() end) end
    Voidspam.conns = {}
    for _, t in ipairs(Voidspam.threads) do pcall(task.cancel, t) end
    Voidspam.threads = {}
    stopWatchdog()
end

local FreshBypass = {
    enabled = false,
    kickImmune = false,
    fakeAlert = nil,
    origNamecall = nil,
    mt = nil,
    killed = {},
    killPatterns = {
        "anticheat", "anti_cheat", "ac_", "_ac", "detection",
        "ban", "kick", "security", "moderation", "telemetry"
    },
    panicKey = Enum.KeyCode.End,
    _descConn = nil,
    _panicConn = nil,
}

function FreshBypass.installNamecall()
    if not getrawmetatable then return false end
    FreshBypass.mt = getrawmetatable(game)
    if not FreshBypass.mt then return false end
    FreshBypass.origNamecall = FreshBypass.mt.__namecall
    if not FreshBypass.origNamecall then return false end
    setreadonly(FreshBypass.mt, false)
    FreshBypass.mt.__namecall = newcclosure(function(selfArg, ...)
        if not FreshBypass.enabled then
            return FreshBypass.origNamecall(selfArg, ...)
        end
        local m = getnamecallmethod()
        local plr = game:GetService("Players").LocalPlayer
        if selfArg == plr and (m == "Kick" or m == "kick") and FreshBypass.kickImmune then
            return
        end
        if m == "FireServer" and selfArg == FreshBypass.fakeAlert then
            return
        end
        if m == "WaitForChild" and select(1, ...) == "ClientAlert" then
            return FreshBypass.fakeAlert or FreshBypass.origNamecall(selfArg, ...)
        end
        return FreshBypass.origNamecall(selfArg, ...)
    end)
    setreadonly(FreshBypass.mt, true)
    return true
end

function FreshBypass.spawnFakeAlert()
    local plr = game:GetService("Players").LocalPlayer
    local existing = plr:FindFirstChild("ClientAlert")
    if existing then existing:Destroy() end
    local ev = Instance.new("RemoteEvent")
    ev.Name = "ClientAlert"
    ev.Parent = plr
    FreshBypass.fakeAlert = ev
    return ev
end

function FreshBypass.scanAndKill()
    local function check(obj)
        pcall(function()
            if obj:IsA("LocalScript") or obj:IsA("ModuleScript") then
                local n = obj.Name:lower()
                for _, p in ipairs(FreshBypass.killPatterns) do
                    if n:find(p) then
                        if not FreshBypass.killed[obj] then
                            obj.Disabled = true
                            FreshBypass.killed[obj] = true
                        end
                        break
                    end
                end
            end
        end)
    end
    for _, d in ipairs(game:GetDescendants()) do check(d) end
    FreshBypass._descConn = game.DescendantAdded:Connect(check)
    return true
end

function FreshBypass.installPanic()
    local uis = game:GetService("UserInputService")
    FreshBypass._panicConn = uis.InputBegan:Connect(function(input, gp)
        if gp then return end
        if input.KeyCode == FreshBypass.panicKey then
            FreshBypass.unload()
        end
    end)
    return true
end

function FreshBypass.enable()
    if FreshBypass.enabled then return end
    FreshBypass.enabled = true
    FreshBypass.kickImmune = true
    FreshBypass.spawnFakeAlert()
    FreshBypass.installNamecall()
    FreshBypass.scanAndKill()
    FreshBypass.installPanic()
    return true
end

function FreshBypass.unload()
    FreshBypass.enabled = false
    FreshBypass.kickImmune = false
    if FreshBypass._descConn then pcall(function() FreshBypass._descConn:Disconnect() end) end
    if FreshBypass._panicConn then pcall(function() FreshBypass._panicConn:Disconnect() end) end
    if FreshBypass.fakeAlert then pcall(function() FreshBypass.fakeAlert:Destroy() end) end
    if FreshBypass.mt and FreshBypass.origNamecall then
        pcall(function()
            setreadonly(FreshBypass.mt, false)
            FreshBypass.mt.__namecall = FreshBypass.origNamecall
            setreadonly(FreshBypass.mt, true)
        end)
    end
    FreshBypass.fakeAlert = nil
    return true
end

function FreshBypass.toggle(on)
    if on then FreshBypass.enable() else FreshBypass.unload() end
end

local genv = getgenv and getgenv() or _G
genv.drift = genv.drift or {}
local drift = genv.drift
drift.core = drift.core or {}
drift.core.bypass = FreshBypass
drift.core.bypassModule = Bypass

drift.core.constants = drift.core.constants or {
    kSilentItemDenylist = {Flamethrower = true, Grenade = true, Medkit = true, Molotov = true, SmokeGrenade = true, Flashbang = true, Warper = true, Warpstone = true, Grappler = true, Satchel = true},
    kSilentVerticalUp = Vector3.new(0, 0, 1),
    kSilentLookUp = Vector3.new(0, 0, 1),
    kFlickDefaultSpeed = 50,
    kFlickDefaultSmoothing = 40,
    kFlickDefaultDuration = 120,
    kFlickDefaultRandomness = 0,
    kFlickDefaultFov = 120,
    kFlickDefaultPart = "Head",
    kFlickDefaultCooldown = 80,
    kFlickDefaultDistanceCap = 300,
    kFlickDefaultEdgeMargin = 40,
    kFlickPitchLimit = math.rad(89),
    kAimRandomSpread = 0.05,
    kFlickPendingWindow = 0.18,
    kFlickFireSlack = 0.02,
    kFlickFireWait = 0.3,
    kFlickSmoothingStretch = 2.2,
    kFlickMotionRefAngle = 0.15,
    kFlickPostshotMinVel = 0.6,
    kFlickPostshotMinAcc = 0.8,
    kFlickPostshotMinJerk = 2.0,
    kFlickBind = "drift_flickbot_bind",
    kFlickShootBind = "drift_flickbot_shootbind",
    kDefaultFlickCurve = {0, 0.25, 0.55, 0.82, 1},
    kFlickRepeatModes = {click = true, always = true},
    kAimDefaultSmoothness = 50,
    kAimDefaultTrackAssist = 50,
    kAimDefaultMaxSpeed = 50,
    kDefaultPullCurve = {0, 0.25, 0.55, 0.82, 1},
    kAimDefaultRandomness = 0,
    kAimDefaultFovDeg = 20,
    kAimDefaultPart = "Head",
    kAimDefaultDeactivateOnMeleeUtility = false,
    kAimDefaultScopeCheck = false,
    kAimDefaultScopeWeapons = {["Sniper"] = true},
    kAimDefaultDistanceCap = 800,
    kAimDefaultEdgeMargin = 25,
    kAimDefaultPredictionMs = 0,
    kAimDefaultReactionTime = 0,
    kAimDefaultSwitchDelay = 0,
    kAimLosCacheTtl = 0.1,
    kAimFovDegMax = 89,
    kAimRetainScale = 1.3,
    kAimForgetTime = 0.3,
    kAimSwitchDeg = 6,
    kAimStickiness = 0.15,
    kAimPartHysteresisDeg = 2,
    kAimWanderShare = 0.35,
    kAimWanderSpeed = 1.7,
    kAimVelocityCap = 200,
    kAimVelocityFilter = 0.04,
    kAimAssistBind = "drift_aimassist_bind",
    kAimPitchLimit = math.rad(89),
    kAimFallbackScopeWeaponNames = {"Sniper", "Revolver", "Assault Rifle", "Burst Rifle", "Bow", "Crossbow", "Energy Rifle", "Paintball Gun", "Shotgun"},
    kFovCircleDisplayOrder = 1000000,
    kFovCircleDefaultThickness = 1.5,
    kFovCircleDefaultSpeed = 90,
    kAimDefaultFovColor = Color3.fromRGB(255, 255, 255),
    kManipulationRefresh = 0.15,
    kManipulationPrepareBudget = 8,
    kManipulationCacheAge = 0.18,
    kCombatFovCacheTtl = 0.033,
    kEspHealthSmoothDuration = 0.35,
    kEspAmmoCacheTtl = 0.2,
    kEspWeaponCacheTtl = 0.5,
    kEspRefreshRate = 30,
    kEspGuiName = "drift_esp",
    kEspGlowAssetId = "rbxassetid://110204605000367",
    kEspGlowPadding = 6,
    kEspGlowMaxOpacity = 0.95,
    kEspGradientAngle = 90,
    kEspGradientSpinRate = 0.004,
    kEspGradientFadeRate = 1.4,
    kEspGradientBreathRate = 0.9,
    kEspBreathGlowDepth = 0.45,
    kEspBreathFillDepth = 0.35,
    kEspBoxHalfHeight = 2.2,
    kEspBoxHalfHeightLarge = 2.8,
    kEspBoxHalfHeightLargeFallback = 6.5,
    kEspSkeletonThickness = 1,
    kEspSkeletonOpacity = 90,
    kEspSkeletonGlowStrength = 60,
    kEspSkeletonGlowSize = 2,
    kEspSkeletonColor = Color3.fromRGB(255, 255, 255),
    kEspRankCacheTtl = 3,
    kViewmodelMaterials = {"Forcefield", "Original", "Flat", "Foil", "Custom", "Reflective"},
    kViewmodelMaterialMap = {
        Forcefield = (Enum.Material and Enum.Material.ForceField) or nil,
        Original = nil,
        Flat = (Enum.Material and Enum.Material.Neon) or nil,
        Foil = (Enum.Material and Enum.Material.Foil) or nil,
        Custom = (Enum.Material and Enum.Material.SmoothPlastic) or nil,
        Reflective = (Enum.Material and Enum.Material.Glass) or nil,
    },
    kViewmodelScanThrottle = 0.15,
    kViewmodelHookRetryInterval = 1,
    kViewmodelWireMaterialDefault = (Enum.Material and Enum.Material.ForceField) or nil,
    kViewmodelWireWidthDefault = 0.0025,
    kRenderPreviewWindowSize = UDim2.fromOffset(275, 395),
    kRenderPreviewBoxSize = UDim2.fromOffset(114, 206),
    kRenderPreviewBoxPos = UDim2.new(0.5, 0, 0.5, 0),
    kRenderPreviewCameraFov = 30,
    kRenderPreviewCameraDist = 17.5,
    kRenderPreviewCameraCenter = Vector3.new(0, -0.6, 0),
    kRenderPreviewNeutralColor = Color3.fromRGB(48, 48, 56),
    kRenderPreviewHealthCycleSpeed = 1.4,
    kRenderPreviewHealthMin = 12,
    kRenderPreviewHealthMax = 150,
    kRenderPreviewDummySpecs = {
        {name = "Head", size = Vector3.new(1.2, 1.2, 1.2), pos = Vector3.new(0, 1.5, 0)},
        {name = "UpperTorso", size = Vector3.new(1.7, 1.15, 0.9), pos = Vector3.new(0, 0.35, 0)},
        {name = "LowerTorso", size = Vector3.new(1.5, 0.65, 0.85), pos = Vector3.new(0, -0.55, 0)},
        {name = "LeftUpperArm", size = Vector3.new(0.75, 1.05, 0.75), pos = Vector3.new(-1.3, 0.35, 0)},
        {name = "LeftLowerArm", size = Vector3.new(0.7, 1, 0.7), pos = Vector3.new(-1.3, -0.65, 0)},
        {name = "LeftHand", size = Vector3.new(0.65, 0.4, 0.65), pos = Vector3.new(-1.3, -1.35, 0)},
        {name = "RightUpperArm", size = Vector3.new(0.75, 1.05, 0.75), pos = Vector3.new(1.3, 0.35, 0)},
        {name = "RightLowerArm", size = Vector3.new(0.7, 1, 0.7), pos = Vector3.new(1.3, -0.65, 0)},
        {name = "RightHand", size = Vector3.new(0.65, 0.4, 0.65), pos = Vector3.new(1.3, -1.35, 0)},
        {name = "LeftUpperLeg", size = Vector3.new(0.75, 1.15, 0.75), pos = Vector3.new(-0.45, -1.45, 0)},
        {name = "LeftLowerLeg", size = Vector3.new(0.7, 1.1, 0.7), pos = Vector3.new(-0.45, -2.55, 0)},
        {name = "LeftFoot", size = Vector3.new(0.7, 0.4, 0.9), pos = Vector3.new(-0.45, -3.25, 0.1)},
        {name = "RightUpperLeg", size = Vector3.new(0.75, 1.15, 0.75), pos = Vector3.new(0.45, -1.45, 0)},
        {name = "RightLowerLeg", size = Vector3.new(0.7, 1.1, 0.7), pos = Vector3.new(0.45, -2.55, 0)},
        {name = "RightFoot", size = Vector3.new(0.7, 0.4, 0.9), pos = Vector3.new(0.45, -3.25, 0.1)},
    },
    kOcclusionChamsVisibleColor = Color3.fromRGB(120, 255, 140),
    kOcclusionChamsOccludedColor = Color3.fromRGB(255, 80, 80),
    kOcclusionChamsGlowColor = Color3.fromRGB(255, 80, 80),
    kOcclusionChamsGlowIntensity = 5,
    kOcclusionChamsTransparency = 0.35,
    kOcclusionChamsTickRate = 30,
    kOcclusionChamsRescanInterval = 2.5,
    kOcclusionChamsFilterTtl = 0.75,
    kShootingRangeDummiesTtl = 0.5,
    kOcclusionChamsRaycastBudget = 96,
    kOcclusionChamsTargetFrame = 1 / 60,
    kOcclusionChamsMinRaycastRatio = 0.25,
    kRankShortNames = {["Archnemesis"] = "arch nem", ["Nemesis"] = "nemesis", ["Onyx 3"] = "onyx 3", ["Onyx 2"] = "onyx 2", ["Onyx 1"] = "onyx 1", ["Diamond 3"] = "dia 3", ["Diamond 2"] = "dia 2", ["Diamond 1"] = "dia 1", ["Platinum 3"] = "plat 3", ["Platinum 2"] = "plat 2", ["Platinum 1"] = "plat 1", ["Gold 3"] = "gold 3", ["Gold 2"] = "gold 2", ["Gold 1"] = "gold 1", ["Silver 3"] = "silver 3", ["Silver 2"] = "silver 2", ["Silver 1"] = "silver 1", ["Bronze 3"] = "bronze 3", ["Bronze 2"] = "bronze 2", ["Bronze 1"] = "bronze 1", ["Unranked"] = "unranked"},
    kRankOrderDesc = {
        {name = "Archnemesis", elo = 3600}, {name = "Nemesis", elo = 3600},
        {name = "Onyx 3", elo = 3400}, {name = "Onyx 2", elo = 3200}, {name = "Onyx 1", elo = 3000},
        {name = "Diamond 3", elo = 2800}, {name = "Diamond 2", elo = 2600}, {name = "Diamond 1", elo = 2400},
        {name = "Platinum 3", elo = 2200}, {name = "Platinum 2", elo = 2000}, {name = "Platinum 1", elo = 1800},
        {name = "Gold 3", elo = 1600}, {name = "Gold 2", elo = 1400}, {name = "Gold 1", elo = 1200},
        {name = "Silver 3", elo = 1000}, {name = "Silver 2", elo = 800}, {name = "Silver 1", elo = 600},
        {name = "Bronze 3", elo = 400}, {name = "Bronze 2", elo = 200}, {name = "Bronze 1", elo = 0},
    },
    kDefaultSkyboxPreset = "Aesthetic",
    kDefaultSkyboxCustomId = "",
}

drift.core.gamemodules = drift.core.gamemodules or {
    getservice = function(self, name) return game:GetService(name) end,
    getcamera = function(self) return Workspace.CurrentCamera end,
    getplayer = function(self) return lp end,
}
drift.core.helpers = drift.core.helpers or {}
drift.core.helpers.capability = drift.core.helpers.capability or { raise = function() end, run = function(self, fn) local ok, res = pcall(fn) return ok, res end }
drift.core.helpers.entity = drift.core.helpers.entity or {
    isenemy = function(self, a, b) return a ~= b and a ~= nil end,
    isalive = function(self, p) if not p or not p.Character then return false end local hum = p.Character:FindFirstChildOfClass("Humanoid") return hum and hum.Health > 0 end,
    haslineofsight = function() return true end,
    getfightercontroller = function() return nil end,
}
drift.core.helpers.weapon = drift.core.helpers.weapon or {
    getfightercontroller = function() return nil end,
    iskatanadeflects = function() return false end,
    iskatanadeflecting = function() return false end,
}
drift.core.helpers.targetting = drift.core.helpers.targetting or {
    new = function()
        return {
            closesttocenter = function(self, cam, fov, targetpart, headhitchance, tbl)
                local best, bestDist = nil, fov
                local anchor = UserInputService:GetMouseLocation()
                if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
                    local vp = cam.ViewportSize
                    anchor = Vector2.new(vp.X / 2, vp.Y / 2)
                end
                for _, p in ipairs(Players:GetPlayers()) do
                    if p ~= lp and p.Character then
                        local part = p.Character:FindFirstChild(targetpart)
                        if part and part:IsA("BasePart") then
                            local pos, onScreen = cam:WorldToViewportPoint(part.Position)
                            if onScreen then
                                local dist = (Vector2.new(pos.X, pos.Y) - anchor).Magnitude
                                if dist < bestDist then
                                    bestDist = dist
                                    best = part
                                end
                            end
                        end
                    end
                end
                return best, best and best.Parent or nil
            end,
            hitpartfromname = function(self, char, name, _, _)
                if not char then return nil end
                return char:FindFirstChild(name) or char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
            end,
            iswithindistance = function() return true end,
        }
    end,
}
drift.core.helpers.muzzleposition = drift.core.helpers.muzzleposition or { new = function() return {} end }
drift.core.helpers.fovcircle = drift.core.helpers.fovcircle or {
    new = function()
        return { update = function() end, hide = function() end, destroy = function() end, resolveposition = function() return nil end }
    end,
}
drift.core.helpers.manipulation = drift.core.helpers.manipulation or {
    new = function()
        return { reset = function() end, solve = function() return nil, false end, reason = "", rays = 0, chance = 0 }
    end,
}
drift.core.helpers.methodcontextforwarder = drift.core.helpers.methodcontextforwarder or function(fn) return fn end
drift.core.helpers.projectileprediction = drift.core.helpers.projectileprediction or {
    solvetrajectory = function(self, cam, speed, _, pos, vel) return pos + vel * 0.1 end,
}
drift.core.helpers.aimcontroller = drift.core.helpers.aimcontroller or {
    new = function()
        return {
            reset = function() end, rebase = function() end, stoppitch = function() end,
            step = function(self, tx, ty, cx, cy, dt, motion)
                local alpha = math.clamp((motion and motion.smoothness or 50) / 100, 0.05, 1)
                return (tx - cx) * alpha, (ty - cy) * alpha
            end,
        }
    end,
}
drift.core.helpers.camerarotation = drift.core.helpers.camerarotation or {
    getcontroller = function() return nil end,
    lookrotation = function(pos, target)
        local delta = target - pos
        if delta.Magnitude < 0.001 then return nil end
        return Vector2.new(math.asin(math.clamp(delta.Unit.Y, -1, 1)), math.atan2(-delta.Unit.X, -delta.Unit.Z))
    end,
    readrotation = function(controller, cam)
        if not controller then return nil end
        local rot = controller.Rotation
        if typeof(rot) == "Vector2" then return rot end
        if cam then
            local lv = cam.CFrame.LookVector
            return Vector2.new(math.asin(math.clamp(lv.Y, -1, 1)), math.atan2(-lv.X, -lv.Z))
        end
        return nil
    end,
    writerotation = function(controller, rot)
        if not controller then return false end
        if type(controller.SetRotation) == "function" then pcall(controller.SetRotation, controller, rot) return true end
        return false
    end,
}
drift.core.helpers.flickmotion = drift.core.helpers.flickmotion or {
    new = function()
        return { reset = function() end, offset = function() end, retarget = function() end, start = function() return true, 0 end, duration = function() return 0.05 end, evaluate = function() return { pitch = 0, yaw = 0, done = true } end }
    end,
}
drift.core.helpers.match = drift.core.helpers.match or { inmatch = function() return true end, isplayerinmatch = function() return true end }
drift.core.helpers.shootingrange = drift.core.helpers.shootingrange or { isinrange = function() return false end, getdummies = function() return {} end, isdummy = function() return false end }
drift.core.helpers.npc = drift.core.helpers.npc or { isnpc = function() return false end, getnpcs = function() return {} end }
drift.core.helpers.gradient = drift.core.helpers.gradient or {
    cycleseq = function(name, c1, c2, c3)
        if c3 then
            return ColorSequence.new({
                ColorSequenceKeypoint.new(0, c1),
                ColorSequenceKeypoint.new(0.5, c2),
                ColorSequenceKeypoint.new(1, c3),
            })
        end
        return ColorSequence.new({
            ColorSequenceKeypoint.new(0, c1),
            ColorSequenceKeypoint.new(1, c2),
        })
    end,
    rainbow = function()
        return ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 1, 1)),
            ColorSequenceKeypoint.new(0.5, Color3.fromHSV(0.5, 1, 1)),
            ColorSequenceKeypoint.new(1, Color3.fromHSV(1, 1, 1)),
        })
    end,
    keypointsof = function(seq) if not seq then return nil end return seq.Keypoints end,
}
drift.core.helpers.weaponconfig = drift.core.helpers.weaponconfig or {
    toset = function(list) local out = {} for _, v in ipairs(list) do out[v] = true end return out end,
    tokey = function(k) return k end,
}
drift.core.helpers.loading = drift.core.helpers.loading or { new = function() return { waituntilready = function() end } end }
drift.core.ui = drift.core.ui or {}
drift.core.ui.fontloader = drift.core.ui.fontloader or { getregular = function() return Enum.Font.SourceSans end }
drift.core.ui.ui = drift.core.ui.ui or { gui = nil, mainwindowframe = nil, themes = { preset = {} } }
drift.render = drift.render or {}
drift.combat = drift.combat or {}
drift.require = drift.require or function(x) return x end

local function timed(tag, fn) return fn end
drift.timed = drift.timed or timed
genv.lilac = genv.lilac or {
    require = function(x) return x end,
    timed = timed,
    core = drift.core,
    render = drift.render,
    combat = drift.combat,
}
genv.lilac.timed = timed
genv.lilac.require = drift.require

drift.render.esp = drift.render.esp or (function()
    local i = {}; i.__index = i
    function i.new()
        return setmetatable({
            enabled = false, targets = {}, connections = {}, objects = {},
            boxes = false, names = false, distance = false, healthbar = false, skeleton = false,
            colorbox = Color3.fromRGB(216,126,157), colorbox2 = Color3.fromRGB(183,189,248), colorbox3 = Color3.fromRGB(202,211,245),
            colorglow = Color3.fromRGB(216,126,157), colorglow2 = Color3.fromRGB(183,189,248),
            colorfill = Color3.fromRGB(216,126,157), colorfill2 = Color3.fromRGB(183,189,248),
            colortext = Color3.fromRGB(255,255,255), colorflags = Color3.fromRGB(255,255,255),
            colorhealth1 = Color3.fromRGB(131,245,78), colorhealth2 = Color3.fromRGB(255,255,0), colorhealth3 = Color3.fromRGB(252,71,77),
            colorhealthhigh = Color3.fromRGB(131,245,78), colorhealthmid = Color3.fromRGB(255,255,0), colorhealthlow = Color3.fromRGB(252,71,77),
            colorammo1 = Color3.fromRGB(52,152,219), colorammo2 = Color3.fromRGB(0,206,201), colorammo3 = Color3.fromRGB(252,71,77),
            colorammo = Color3.fromRGB(52,152,219), fontsize = 12, fonttype = "lowercase",
            boxsizing = "Small", boxtype = "2D", boxthickness = 1, dynamicbox = false, boxrotation = 90,
            glowenabled = false, glowstrength = 75, fillenabled = false, filltransparency = 0.75,
            animatedgradients = false, animationmode = "Spin", animationspeed = 30, gradientangle = 90,
            threestop = false, healthbarmode = "Reactive", healthnumbers = true, healthfollowbar = true,
            healthsmooth = true, ammobar = false, ammonumbers = true, namepreference = "Display Name",
            distanceending = "m", weapons = false, showrank = false, showlevel = false, showwinstreak = false,
            skeletonthickness = 1, skeletonopacity = 90, skeletonglow = false, skeletonglowstrength = 60,
            skeletonglowsize = 2, colorskeleton = Color3.fromRGB(255,255,255), colorskeleton2 = Color3.fromRGB(255,255,255),
            colorskeleton3 = Color3.fromRGB(255,255,255), colorskeletonglow = Color3.fromRGB(255,255,255),
            colorskeletonglow2 = Color3.fromRGB(255,255,255), maxdistance = 5000, refreshrate = 30, scale = false
        }, i)
    end
    return i
end)()
drift.render.nametags = drift.render.nametags or { new = function() return { enabled = false, showhealth = true, showdistance = true, showweapon = false } end }
drift.render.viewmodel = drift.render.viewmodel or { new = function() return { offsetenabled = false, weaponchamsenabled = false, armschamsenabled = false, weaponwireframeenabled = false, armswireframeenabled = false, nomuzzleflash = false, nocamerashake = false, conns = {}, stopped = false, initialized = false } end }
drift.render.preview = drift.render.preview or { new = function() return { visible = false, isopen = false, userenabled = true, connections = {}, _built = false, animtoken = 0, yaw = 0, pitch = 0, zoom = 1, autorotate = true, setuserenabled = function() end, evaluatevisibility = function() end, updatetheme = function() end, update = function() end, destroy = function() end, show = function() end, hide = function() end } end }
drift.render.occlusionchams = drift.render.occlusionchams or (function()
    local i = {}; i.__index = i
    function i.new()
        return setmetatable({ enabled = false, glowenabled = false, visiblecolor = Color3.fromRGB(120,255,140), occludedcolor = Color3.fromRGB(255,80,80), glowcolor = Color3.fromRGB(255,80,80), glowintensity = 5, transparency = 0.35, refreshrate = 30, targets = {}, connections = {}, holder = nil, initialized = false, _runtime_initialized = false, _active = false }, i)
    end
    function i:enable() self.enabled = true end
    function i:disable() self.enabled = false end
    function i:setvisiblecolor(c) if typeof(c) == "Color3" then self.visiblecolor = c end end
    function i:setoccludedcolor(c) if typeof(c) == "Color3" then self.occludedcolor = c end end
    function i:setglowcolor(c) if typeof(c) == "Color3" then self.glowcolor = c end end
    function i:setglowenabled(v) self.glowenabled = (v == true) end
    function i:settransparency(v) self.transparency = math.clamp(tonumber(v) or 0.35, 0, 0.95) end
    function i:unload() self:disable() end
    return i
end)()
drift.render.skeleton = drift.render.skeleton or { new = function() return { update = function() end, hide = function() end } end }

local airflowSrc, fetchErr = safeGet("https://raw.githubusercontent.com/PookiePepelsss/Airflow-UI/refs/heads/main/Source.luau")
if not airflowSrc then
    warn("[drift.lol] Airflow fetch failed: " .. tostring(fetchErr))
    return
end

local airflowFn, loadErr = safeLoad(airflowSrc)
if not airflowFn then
    warn("[drift.lol] Airflow load failed: " .. tostring(loadErr))
    return
end

local Airflow = airflowFn()
Airflow:LoadFont({ Name = "ValleySans" })

local window = Airflow:CreateWindow({
    Name = "drift.lol",
    LoadingSubtitle = "drift",
    Theme = "Default",
    ToggleUIKeybind = "RightControl",
    ConfigurationSaving = { Enabled = true, FolderName = "Drift", FileName = "default" },
    Home = { Name = "Home", Stats = { "FPS", "Ping", "Executor", "Game", "Time" } },
})

local aimTab = window:CreateTab({ Name = "Aimbot", Icon = "crosshair" })
local visualsTab = window:CreateTab({ Name = "Visuals", Icon = "eye" })
local miscTab = window:CreateTab({ Name = "Misc", Icon = "sliders" })
local configTab = window:CreateTab({ Name = "Configs", Icon = "folder" })
local settingsTab = window:CreateTab({ Name = "Settings", Icon = "gear" })

local general = aimTab:AddLeftGroupbox({ Name = "Aimbot" })
general:AddToggle("Enabled", { Text = "Enabled", Default = false, Flag = "aim_enabled", Callback = function(v) end })
general:AddToggle("Silent Aim", { Text = "Silent aim", Default = false, Flag = "aim_silent", Callback = function(v) end })
general:AddToggle("Visible Only", { Text = "Visible only", Default = true, Flag = "aim_visible", Callback = function(v) end })
general:AddToggle("Ignore Teammates", { Text = "Ignore teammates", Default = true, Flag = "aim_team", Callback = function(v) end })
general:AddToggle("Ignore Knocked", { Text = "Ignore knocked", Default = false, Flag = "aim_knocked", Callback = function(v) end })
general:AddDropdown("Hitbox", { Text = "Hitbox", Values = {"Head", "UpperTorso", "HumanoidRootPart"}, Default = "Head", Flag = "aim_part", Callback = function(v) end })
general:AddDropdown("Priority", { Text = "Priority", Values = {"Crosshair", "Closest", "Lowest Health"}, Default = "Crosshair", Flag = "aim_priority", Callback = function(v) end })

local fov = aimTab:AddLeftGroupbox({ Name = "Field of view" })
fov:AddSlider("FOV Radius", { Text = "Radius", Min = 10, Max = 400, Default = 90, Rounding = 0, Suffix = "°", Flag = "fov_radius", Callback = function(v) end })
fov:AddToggle("Draw Circle", { Text = "Draw circle", Default = true, Flag = "fov_draw", Callback = function(v) end })

local smooth = aimTab:AddRightGroupbox({ Name = "Smoothing" })
smooth:AddSlider("Smoothness", { Text = "Smoothness", Min = 1, Max = 100, Default = 35, Rounding = 0, Suffix = "%", Flag = "aim_smooth", Callback = function(v) end })
smooth:AddDropdown("Curve", { Text = "Curve", Values = {"Linear", "Ease out", "Ease in", "Spring"}, Default = "Ease out", Flag = "aim_curve", Callback = function(v) end })
smooth:AddSlider("Hit Chance", { Text = "Hit chance", Min = 0, Max = 100, Default = 40, Rounding = 0, Suffix = "%", Flag = "aim_hitchance", Callback = function(v) end })
smooth:AddSlider("Max Distance", { Text = "Max distance", Min = 50, Max = 500, Default = 250, Rounding = 0, Suffix = " m", Flag = "aim_maxdist", Callback = function(v) end })

local pred = aimTab:AddRightGroupbox({ Name = "Prediction" })
pred:AddToggle("Predict Movement", { Text = "Predict movement", Default = true, Flag = "aim_prediction", Callback = function(v) end })

local triggerTab = window:CreateTab({ Name = "Triggerbot", Icon = "zap" })
local trigBox = triggerTab:AddLeftGroupbox({ Name = "Triggerbot" })
trigBox:AddToggle("Enabled", { Text = "Enabled", Default = false, Flag = "trig_enabled", Callback = function(v) end })
trigBox:AddSlider("Delay", { Text = "Delay", Min = 0, Max = 500, Default = 50, Rounding = 0, Suffix = " ms", Flag = "trig_delay", Callback = function(v) end })
trigBox:AddSlider("Hit Chance", { Text = "Hit chance", Min = 1, Max = 100, Default = 100, Rounding = 0, Suffix = "%", Flag = "trig_hitchance", Callback = function(v) end })
trigBox:AddToggle("Visible Only", { Text = "Visible only", Default = true, Flag = "trig_visible", Callback = function(v) end })

local espBox = visualsTab:AddLeftGroupbox({ Name = "ESP" })
espBox:AddToggle("Enabled", { Text = "Enabled", Default = false, Flag = "esp_enabled", Callback = function(v) end })
espBox:AddToggle("Boxes", { Text = "Boxes", Default = true, Flag = "esp_box", Callback = function(v) end })
espBox:AddToggle("Names", { Text = "Names", Default = true, Flag = "esp_names", Callback = function(v) end })
espBox:AddToggle("Distance", { Text = "Distance", Default = true, Flag = "esp_dist", Callback = function(v) end })
espBox:AddToggle("Health Bar", { Text = "Health bar", Default = true, Flag = "esp_health", Callback = function(v) end })
espBox:AddToggle("Skeleton", { Text = "Skeleton", Default = false, Flag = "esp_skel", Callback = function(v) end })

local chamBox = visualsTab:AddRightGroupbox({ Name = "Chams" })
chamBox:AddToggle("Occlusion Chams", { Text = "Occlusion chams", Default = false, Flag = "cham_enabled", Callback = function(v)
    if drift.render.occlusionchams then
        local inst = drift.render.occlusionchams.new()
        if v then inst:enable() else inst:disable() end
    end
end })
chamBox:AddToggle("Glow", { Text = "Glow", Default = false, Flag = "cham_glow", Callback = function(v) end })

local miscBox = miscTab:AddLeftGroupbox({ Name = "Voidspam" })
miscBox:AddToggle("Voidspam Active", { Text = "Voidspam active", Default = false, Flag = "void_active", Callback = function(v)
    if v then startVoidspam() else stopVoidspam() end
end })
miscBox:AddSlider("Voidspam Rate", { Text = "Rate (Hz)", Min = 10, Max = 240, Default = 120, Rounding = 0, Flag = "void_rate", Callback = function(v) Voidspam.rate = v end })
miscBox:AddSlider("Noise Pressure", { Text = "Pressure", Min = 10, Max = 100, Default = 70, Rounding = 0, Suffix = "%", Flag = "void_pressure", Callback = function(v) Voidspam.pressure = v / 100 end })

local bypassBox = miscTab:AddRightGroupbox({ Name = "Bypass" })
bypassBox:AddToggle("Bypass Active", { Text = "Bypass active", Default = false, Flag = "bp_active", Callback = function(v)
    FreshBypass.toggle(v)
end })
bypassBox:AddToggle("Kick Immunity", { Text = "Kick immunity", Default = true, Flag = "bp_kick", Callback = function(v)
    FreshBypass.kickImmune = v
    if v then installKickHook() end
end })
bypassBox:AddToggle("Metatable Shield", { Text = "Metatable shield", Default = false, Flag = "bp_mt", Callback = function(v)
    Bypass.mtShield = v
    if v then installMetatableHook() end
end })
bypassBox:AddToggle("Telemetry Null", { Text = "Telemetry null", Default = false, Flag = "bp_tel", Callback = function(v)
    Bypass.telemetryNull = v
    if v then installTelemetryHook() end
end })
bypassBox:AddToggle("Controller Lockdown", { Text = "Controller lockdown", Default = false, Flag = "bp_ctrl", Callback = function(v)
    Bypass.controllerLock = v
    if v then startControllerScanner() else stopControllerScanner() end
end })

local cfgBox = configTab:AddLeftGroupbox({ Name = "Config" })
cfgBox:AddButton("Save Config", { Text = "Save config", Func = function() end })
cfgBox:AddButton("Load Config", { Text = "Load config", Func = function() end })

installEarlyInjection()
installKickHook()
installMetatableHook()
installTelemetryHook()

print("[drift.lol] loaded")