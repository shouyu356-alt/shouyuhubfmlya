-- ============================================================
-- MVS2 v25 — AI自動プレイ搭載 完全版
-- 強化: カルマン予測 / スコア選定 / 差分ESP / 自律AI / 自動プレイ
-- ============================================================

local Env = (typeof(getgenv) == "function" and getgenv()) or _G

local function FindCtl()
    for _, v in pairs(Env) do
        if typeof(v) == "table" and typeof(v.Settings) == "table" and typeof(v.Runtime) == "table" and not v.Runtime.dead then return v end
    end
    return nil
end
local PrevCtl = FindCtl()
if PrevCtl and PrevCtl.Unload then pcall(PrevCtl.Unload) end

local function CRef(x)
    if typeof(cloneref) == "function" then
        local ok, r = pcall(cloneref, x)
        if ok and r then return r end
    end
    return x
end

local Players = CRef(game:GetService("Players"))
local RunService = CRef(game:GetService("RunService"))
local UserInputService = CRef(game:GetService("UserInputService"))
local TweenService = CRef(game:GetService("TweenService"))
local HttpService = CRef(game:GetService("HttpService"))
local Stats = CRef(game:GetService("Stats"))
local Workspace = CRef(game:GetService("Workspace"))
local VIM = nil
pcall(function() VIM = game:GetService("VirtualInputManager") end)

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait(0.2)
    LocalPlayer = Players.LocalPlayer
end

local Mouse = nil
pcall(function() Mouse = LocalPlayer:GetMouse() end)

-- ============================================================
-- 設定
-- ============================================================
local S = {
    silent = true, silentMouse = true, silentRay = true, silentCamRay = true,
    fireGate = true, weaponMode = "Auto", knifeSpeed = 130, knifeDrop = 50,
    gunTravel = 0.03, priority = "Score", maxDist = 800, maxBend = 0,
    trigger = false, multiFire = false, triggerDelay = 0, triggerCooldown = 380,
    instantFire = true, triggerRange = 300, triggerThrow = false,
    spinBot = false, spinSpeed = 720, stabRange = 14,
    espRoleColor = true, fov = 140, showFov = true, showLine = false,
    hitChance = 100, prediction = true, predAmount = 0.08, pingComp = true,
    targetMode = "Closest", sticky = false, predSelect = true, ffCheck = true,
    airTorso = true, fitRecent = true, partSurf = true, wallCheck = true,
    teamCheck = true, resolver = true, aimJitter = 0,
    esp = true, espChams = true, espName = true, espHealth = true,
    espDistance = true, espColor = "Red", espSkeleton = false, espTracer = false,
    espBoxStyle = "Box", espFill = false, espHeadDot = false, espArrows = true,
    espTargetCol = true, espDim = true, espOutline = true, espVisCol = true,
    espDistFade = true, espHpSmooth = true, espSkelMode = "Health",
    espSkelCol = "White", espSkelOutline = true, espSkelJoints = false,
    espSkelThick = 1, espWeaponName = false, showFpsHud = false,
    espMaxDist = 800, fpsBoost = false, fpsUltra = false, fpsUnlock = false,
    theme = "Dark", guiKey = "RightShift",
    -- AI・自動プレイ
    autoPlay = false, autoPlayMode = "Balanced",
    aiAim = true, aiMove = true, aiDodge = true, aiPredict = true,
    aiAggression = 50, aiReaction = 80, aiTeamPlay = true,
    aiLearn = true, aiAutoSwitch = true, aiAutoHeal = true,
    aiAutoChat = false, aiChatMsg = "gg",
    aiDifficulty = 1.0,
    -- 自動プレイ詳細
    autoPlayWalk = true, autoPlayJump = false, autoPlayStrafe = true,
    autoPlayCrouch = false, autoPlaySprint = true,
    autoPlayFollow = false, autoPlayFollowDist = 30,
    autoPlayRetreat = true, autoPlayRetreatHP = 30,
    autoPlayOrbit = true, autoPlayOrbitDist = 25,
    autoPlayOrbitSpeed = 0.8,
    autoPlayUseItems = true, autoPlaySearchRadius = 60,
    autoPlayRespawn = true, autoPlayRespawnDelay = 2,
    aiDebug = false,
}

-- ============================================================
-- ランタイム
-- ============================================================
local R = {
    dead = false, charDead = true, target = nil, part = nil, pos = nil, rawPos = nil,
    aimPoint = Vector2.new(0, 0), chanceOk = true, chanceAt = 0,
    inputs = {}, inputDown = false, myClass = nil, classCache = {},
    velCache = {}, visCache = {}, bboxCache = {}, targetSince = 0,
    targetKey = math.huge, holdUntil = 0, lastTrigger = 0, triggerPulse = 0,
    espFrame = 0, espFailAt = 0, toastN = 0, selfRay = false,
    hookMouse = false, hookRay = false, conns = {}, charConns = {}, espObjs = {},
    hbOrig = {}, partsCache = {}, teamCache = {}, classTool = {}, className = {},
    myTeamKey = "", rootCache = setmetatable({}, { __mode = "k" }),
    stickyEnt = {}, emptyParts = {}, cmpFn = function(a, b) return a.key > b.key end,
    multiIdx = 1, multiCur = nil, touchUi = false, playerList = nil,
    playerListAt = 0, dtEma = 1 / 60, loadTier = 0, visTtl = 0.1, rayMax = 3,
    fpsAcc = 0, fpsAt = 0, fpsNow = 0, lastChar = nil, camObj = nil,
    -- AI状態
    ai = {
        state = "Idle",
        lastStateAt = 0,
        aggression = 0.5,
        reaction = 0.8,
        targetHistory = {},
        learnData = {},
        moveDir = Vector3.new(0, 0, 0),
        moveTarget = nil,
        orbitAngle = 0,
        strafeDir = 1,
        strafeNext = 0,
        jumpNext = 0,
        retreatUntil = 0,
        lastEnemySeen = {},
        kills = 0,
        deaths = 0,
        assists = 0,
        lastHP = 100,
        lastHPAt = 0,
        patternQueue = {},
        skillLevel = 1.0,
        lastKillAt = 0,
        killStreak = 0,
    },
    autoPlay = {
        active = false,
        startAt = 0,
        actions = 0,
        lastActionAt = 0,
        moveConns = {},
        keyStates = {},
        uiShown = false,
        uiFrame = nil,
    },
}

-- ============================================================
-- 難読化
-- ============================================================
local NameRng = Random.new()
local NameChars = "abcdefghijklmnopqrstuvwxyz0123456789"
local function RName()
    local out = {}
    for i = 1, 12 do
        local n = NameRng:NextInteger(1, #NameChars)
        out[i] = string.sub(NameChars, n, n)
    end
    return table.concat(out)
end
local CTL = { Settings = S, Runtime = R, Unload = function() R.dead = true end }
local CTLKey = RName() .. "_" .. tostring(os.time() % 10000)
Env[CTLKey] = CTL
CTL.Key = CTLKey

local function Conn(c)
    R.conns[#R.conns + 1] = c
    return c
end

local function Cam() return Workspace.CurrentCamera end

-- ============================================================
-- Ping
-- ============================================================
local PingCache = { v = 60, at = 0 }
local function PingMs()
    local now = os.clock()
    if now - PingCache.at < 0.5 then return PingCache.v end
    PingCache.at = now
    local v = nil
    pcall(function() v = LocalPlayer:GetNetworkPing() * 1000 end)
    if not v or v <= 0 then
        pcall(function()
            local item = Stats.Network.ServerStatsItem:FindFirstChild("Data Ping")
            if item then v = item:GetValue() end
        end)
    end
    if v and v > 0 and v < 2000 then PingCache.v = PingCache.v * 0.6 + v * 0.4 end
    return PingCache.v
end

-- ============================================================
-- 武器判定
-- ============================================================
local KNIFE_WORDS = { "knife", "dagger", "blade", "katana", "sword", "kunai", "scythe", "axe", "shank", "shiv" }
local GUN_WORDS = { "gun", "revolver", "pistol", "sheriff", "blaster", "rifle", "shooter" }

local function NameHas(n, words)
    local low = string.lower(n)
    for _, w in ipairs(words) do
        if string.find(low, w, 1, true) then return true end
    end
    return false
end

local function ToolClass(tool)
    if not tool or not tool:IsA("Tool") then return nil end
    if NameHas(tool.Name, KNIFE_WORDS) then return "Knife" end
    if NameHas(tool.Name, GUN_WORDS) then return "Gun" end
    for _, ch in ipairs(tool:GetChildren()) do
        if NameHas(ch.Name, KNIFE_WORDS) then return "Knife" end
        if NameHas(ch.Name, GUN_WORDS) then return "Gun" end
    end
    return nil
end

local function CharOf(p)
    local ok, c = pcall(function() return p.Character end)
    if ok then return c end
    return nil
end

local function PlayerList()
    local now = os.clock()
    if R.playerList and now - R.playerListAt < 0.3 then return R.playerList end
    R.playerList = Players:GetPlayers()
    R.playerListAt = now
    return R.playerList
end

local function RefreshClasses()
    local lt, lc = nil, nil
    pcall(function() lt = LocalPlayer.Team end)
    pcall(function() lc = LocalPlayer.TeamColor end)
    local tkey = tostring(lt) .. "/" .. tostring(lc)
    if tkey ~= R.myTeamKey then
        R.myTeamKey = tkey
        R.teamCache = {}
    end
    for _, p in ipairs(PlayerList()) do
        local char = CharOf(p)
        local tool = nil
        if char then pcall(function() tool = char:FindFirstChildOfClass("Tool") end) end
        if R.classTool[p] ~= tool or R.className[p] ~= (tool and tool.Name or nil) then
            R.classTool[p] = tool
            R.className[p] = tool and tool.Name or nil
            local cls = tool and ToolClass(tool) or nil
            if p == LocalPlayer then R.myClass = cls else R.classCache[p] = cls end
        end
    end
end

local function IsEnemy(p)
    if p == LocalPlayer then return false end
    if not S.teamCheck then return true end
    local tc = R.teamCache[p]
    if tc and tc.key == R.myTeamKey then
        local vt, vc, va = nil, nil, nil
        pcall(function() vt = p.Team end)
        pcall(function() vc = p.TeamColor end)
        pcall(function() va = p:GetAttribute("Team") end)
        if tc.team == vt and tc.color == vc and tc.attr == va then return tc.enemy end
    end
    local enemy = true
    local lt, pt, pc2, pa = nil, nil, nil, nil
    pcall(function() lt = LocalPlayer.Team end)
    pcall(function() pt = p.Team end)
    pcall(function() pc2 = p.TeamColor end)
    pcall(function() pa = p:GetAttribute("Team") end)
    if lt ~= nil and pt ~= nil then
        enemy = (lt ~= pt)
    else
        local la = nil
        pcall(function() la = LocalPlayer:GetAttribute("Team") end)
        if la ~= nil and pa ~= nil then
            enemy = (la ~= pa)
        else
            local lc = nil
            pcall(function() lc = LocalPlayer.TeamColor end)
            if lc ~= nil and pc2 ~= nil then enemy = (lc ~= pc2) end
        end
    end
    R.teamCache[p] = { enemy = enemy, key = R.myTeamKey, team = pt, color = pc2, attr = pa }
    return enemy
end

local RSRef = nil
local function InHidden(char)
    if not char then return false end
    local now = os.clock()
    if now - (R.hiddenAt or 0) > 3 then
        R.hiddenAt = now
        R.hiddenFolder = nil
        if RSRef == nil then
            local ok, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
            if ok and rs then RSRef = rs end
        end
        if RSRef then pcall(function() R.hiddenFolder = RSRef:FindFirstChild("HiddenCharacters") end) end
    end
    local hc = R.hiddenFolder
    if hc and char:IsDescendantOf(hc) then return true end
    return false
end

local function HasFF(char)
    if not char then return false end
    local ff = nil
    pcall(function() ff = char:FindFirstChildOfClass("ForceField") end)
    return ff ~= nil
end

local function HumOf(c)
    if not c then return nil end
    return c:FindFirstChildOfClass("Humanoid")
end

local function PartOf(c, name)
    if not c then return nil end
    local p = c:FindFirstChild(name)
    if p and p:IsA("BasePart") then return p end
    return nil
end

local function RootOf(c)
    if not c then return nil end
    local r = R.rootCache[c]
    if r and r.Parent == c then return r end
    r = PartOf(c, "HumanoidRootPart") or PartOf(c, "Torso") or PartOf(c, "Head")
    if r then R.rootCache[c] = r end
    return r
end

local function WeaponClass()
    local cls = S.weaponMode
    if cls == "Auto" then return R.myClass end
    return cls
end

-- ============================================================
-- カルマンフィルタ予測
-- ============================================================
local GRAV = 196.2

local function NewKalman()
    return {
        x = { 0, 0, 0 },
        P = { { 100, 0, 0 }, { 0, 100, 0 }, { 0, 0, 100 } },
        Q = { { 0.01, 0, 0 }, { 0, 0.05, 0 }, { 0, 0, 0.1 } },
        R = 0.5, init = false,
    }
end

local function KalmanUpdate(k, z, dt)
    if not k.init then
        k.x[1], k.x[2], k.x[3] = z, 0, 0
        k.init = true
        return k.x[1], k.x[2], k.x[3]
    end
    local F = { { 1, dt, 0.5 * dt * dt }, { 0, 1, dt }, { 0, 0, 1 } }
    local xp = { 0, 0, 0 }
    for i = 1, 3 do for j = 1, 3 do xp[i] = xp[i] + F[i][j] * k.x[j] end end
    local Pp = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
    for i = 1, 3 do
        for j = 1, 3 do
            local s = 0
            for a = 1, 3 do for b = 1, 3 do s = s + F[i][a] * k.P[a][b] * F[j][b] end end
            Pp[i][j] = s + k.Q[i][j]
        end
    end
    local y = z - xp[1]
    local Sval = Pp[1][1] + k.R
    local K = { Pp[1][1] / Sval, Pp[2][1] / Sval, Pp[3][1] / Sval }
    k.x[1] = xp[1] + K[1] * y
    k.x[2] = xp[2] + K[2] * y
    k.x[3] = xp[3] + K[3] * y
    for i = 1, 3 do for j = 1, 3 do k.P[i][j] = Pp[i][j] - K[i] * Pp[1][j] end end
    return k.x[1], k.x[2], k.x[3]
end

local function VelTrackKF(p, root)
    local now = os.clock()
    local pos = root.Position
    local raw = Vector3.new(0, 0, 0)
    pcall(function() raw = root.AssemblyLinearVelocity end)
    local e = R.velCache[p]
    if not e or e.root ~= root then
        e = { root = root, kx = NewKalman(), ky = NewKalman(), kz = NewKalman(),
            vel = raw, acc = Vector3.new(0, 0, 0), lastT = now, lastPos = pos }
        R.velCache[p] = e
    end
    local dt = math.clamp(now - e.lastT, 0.001, 0.1)
    e.lastT = now
    local _, vx, ax = KalmanUpdate(e.kx, pos.X, dt)
    local _, vy, ay = KalmanUpdate(e.ky, pos.Y, dt)
    local _, vz, az = KalmanUpdate(e.kz, pos.Z, dt)
    local vel = Vector3.new(vx, vy, vz)
    local acc = Vector3.new(ax, ay, az)
    if vel.Magnitude > 320 then vel = raw end
    if acc.Magnitude > 400 then acc = acc.Unit * 400 end
    local err = (pos - (e.lastPos or pos)).Magnitude
    e.lastPos = pos
    if err > 8 and S.resolver then
        e.kx.init, e.ky.init, e.kz.init = false, false, false
        vel = raw
    end
    e.vel, e.acc = vel, acc
    return vel, acc
end

local function JitterVec(p, part)
    if not (S.aimJitter and S.aimJitter > 0) then return nil end
    if not R.jitter then R.jitter = {} end
    local je = R.jitter[p]
    local jnow = os.clock()
    if not je or je.part ~= part or jnow - je.at > 0.12 then
        local m = part.Size.Magnitude * 0.5 * (S.aimJitter / 100)
        je = { at = jnow, part = part, vec = Vector3.new((math.random() * 2 - 1) * m, (math.random() * 2 - 1) * m * 0.6, (math.random() * 2 - 1) * m) }
        R.jitter[p] = je
    end
    return je.vec
end

local function IsAirborne(char)
    local hum = HumOf(char)
    if not hum then return false end
    local air = false
    pcall(function()
        local st = hum:GetState()
        if st == Enum.HumanoidStateType.Freefall or st == Enum.HumanoidStateType.Jumping then air = true end
    end)
    return air
end

local function Predict(p, part, char)
    local pos = part.Position
    if not S.prediction then
        R.predVel = nil
        local jv0 = JitterVec(p, part)
        if jv0 then return pos + jv0 end
        return pos
    end
    local root = RootOf(char) or part
    local vel, acc = VelTrackKF(p, root)
    local t = S.predAmount
    if S.pingComp then
        local pm = PingMs()
        R.pingEma = R.pingEma and (R.pingEma * 0.65 + pm * 0.35) or pm
        t = t + (R.pingEma / 1000) * 0.5
        t = t + math.min(R.dtEma or 0.016, 0.033)
    end
    local cls = WeaponClass()
    local flyT = 0
    if cls == "Knife" then
        local lc = CharOf(LocalPlayer)
        local lroot = lc and RootOf(lc)
        local origin = lroot and lroot.Position or pos
        local spd = S.knifeSpeed
        local ltool = lc and lc:FindFirstChildOfClass("Tool")
        if R.tsTool ~= ltool then
            R.tsTool = ltool
            R.tsVal = nil
            if ltool then
                pcall(function()
                    local a = ltool:GetAttribute("ThrowSpeed")
                    if typeof(a) == "number" and a >= 20 then R.tsVal = a end
                end)
            end
        end
        if R.tsVal then spd = R.tsVal end
        local dist = (pos - origin).Magnitude
        flyT = dist / math.max(spd, 20)
        local guess = pos + vel * flyT
        flyT = (guess - origin).Magnitude / math.max(spd, 20)
        t = t + flyT
        if t > 3.0 then t = 3.0 end
    else
        t = t + S.gunTravel
        if t > 0.5 then t = 0.5 end
    end
    local lead = vel * t + acc * (0.5 * t * t * 0.25)
    local cap = (cls == "Knife") and 80 or 28
    if lead.Magnitude > cap then lead = lead.Unit * cap end
    local out = pos + lead
    if IsAirborne(char) then
        local corrY = -0.5 * GRAV * t * t - acc.Y * (0.5 * t * t * 0.25)
        if corrY < -80 then corrY = -80 elseif corrY > 0 then corrY = 0 end
        out = out + Vector3.new(0, corrY, 0)
    end
    R.predVel = vel + acc * t
    if cls == "Knife" and flyT > 0.02 then
        out = out + Vector3.new(0, 0.5 * GRAV * flyT * flyT * (S.knifeDrop / 100), 0)
    end
    local jv = JitterVec(p, part)
    if jv then
        if S.partSurf and R.loadTier < 2 then
            local cf = part.CFrame
            local rv, uv, lv = cf.RightVector, cf.UpVector, cf.LookVector
            local lx = math.clamp(jv:Dot(rv), -part.Size.X * 0.5, part.Size.X * 0.5)
            local ly = math.clamp(jv:Dot(uv), -part.Size.Y * 0.5, part.Size.Y * 0.5)
            local lz = math.clamp(jv:Dot(lv), -part.Size.Z * 0.5, part.Size.Z * 0.5)
            out = out + rv * lx + uv * ly + lv * lz
        else
            out = out + jv
        end
    end
    return out
end

-- ============================================================
-- 可視判定
-- ============================================================
local VisParams = RaycastParams.new()
VisParams.FilterType = Enum.RaycastFilterType.Exclude
VisParams.IgnoreWater = true
local VisFilterChar = nil

local function SyncVisFilter()
    local lc = CharOf(LocalPlayer)
    if lc == VisFilterChar then return end
    VisFilterChar = lc
    local filt = {}
    if lc then filt[#filt + 1] = lc end
    local c = Cam()
    if c then filt[#filt + 1] = c end
    VisParams.FilterDescendantsInstances = filt
end

local RayBudget = { n = 0, at = 0 }
local function Visible(p, part, char)
    if not S.wallCheck then return true end
    local now = os.clock()
    if now - RayBudget.at > 0.05 then RayBudget.at = now RayBudget.n = 0 end
    local e = R.visCache[p]
    if e and now - e.at < R.visTtl and (part.Position - e.pos).Magnitude < 2.5 then return e.v end
    if RayBudget.n >= R.rayMax then
        if e then return e.v end
        return true
    end
    local c = Cam()
    if not c then return true end
    SyncVisFilter()
    local origin = c.CFrame.Position
    RayBudget.n = RayBudget.n + 1
    R.selfRay = true
    local res = Workspace:Raycast(origin, part.Position - origin, VisParams)
    R.selfRay = false
    local v = true
    if res and not (char and res.Instance and res.Instance:IsDescendantOf(char)) then v = false end
    R.visCache[p] = { v = v, at = now, pos = part.Position }
    return v
end

local function AimPoint()
    local c = Cam()
    if R.touchOnly and c then return Vector2.new(c.ViewportSize.X / 2, c.ViewportSize.Y / 2) end
    local p = nil
    pcall(function() p = UserInputService:GetMouseLocation() end)
    if p then return p end
    if c then return Vector2.new(c.ViewportSize.X / 2, c.ViewportSize.Y / 2) end
    return Vector2.new(0, 0)
end

local function RollChance()
    local now = os.clock()
    if now - R.chanceAt > 0.15 then
        R.chanceAt = now
        R.chanceOk = (math.random(1, 100) <= S.hitChance)
    end
    return R.chanceOk
end

-- ============================================================
-- 部位
-- ============================================================
local CANDS = { "Head", "UpperTorso", "Torso", "HumanoidRootPart", "LowerTorso" }
local PART_BONUS = { Head = 0, UpperTorso = 16, Torso = 16, HumanoidRootPart = 10, LowerTorso = 12 }
local PART_VALUE = { Head = 100, UpperTorso = 85, Torso = 80, HumanoidRootPart = 70, LowerTorso = 75 }

local function PartsFor(p, char)
    local pc = R.partsCache[p]
    local stale = false
    if pc and pc.char == char then
        for _, pt in ipairs(pc.list) do if pt.Parent ~= char then stale = true break end end
        if not stale and #pc.list < 3 and os.clock() - (pc.at or 0) > 1 then stale = true end
    end
    if not pc or pc.char ~= char or stale then
        pc = { char = char, at = os.clock() }
        local list = {}
        for _, n in ipairs(CANDS) do
            local pt = PartOf(char, n)
            if pt then list[#list + 1] = pt pc[n] = pt end
        end
        if #list < 2 then
            pcall(function()
                for _, d in ipairs(char:GetDescendants()) do
                    if #list >= 24 then break end
                    if d:IsA("BasePart") and d.Name ~= "Handle" and not pc[d.Name] then
                        local ln = string.lower(d.Name)
                        if string.find(ln, "torso", 1, true) or string.find(ln, "root", 1, true) or string.find(ln, "head", 1, true) or string.find(ln, "arm", 1, true) or string.find(ln, "leg", 1, true) or string.find(ln, "body", 1, true) then
                            list[#list + 1] = d
                            pc[d.Name] = d
                        end
                    end
                end
            end)
        end
        pc.list = list
        R.partsCache[p] = pc
    end
    if S.targetMode == "Head" then
        local h = pc.Head or pc.HumanoidRootPart
        if h then
            local o = pc.one
            if not o then o = {} pc.one = o end
            o[1] = h
            return o
        end
        return R.emptyParts
    elseif S.targetMode == "Torso" then
        local t = pc.UpperTorso or pc.Torso or pc.HumanoidRootPart
        if t then
            local o = pc.one
            if not o then o = {} pc.one = o end
            o[1] = t
            return o
        end
        return R.emptyParts
    end
    return pc.list
end

-- ============================================================
-- AI 学習システム
-- ============================================================
local function AI_LearnInit()
    if not R.ai.learnData then R.ai.learnData = {} end
    if not R.ai.learnData.enemyStats then R.ai.learnData.enemyStats = {} end
    if not R.ai.learnData.weaponPref then R.ai.learnData.weaponPref = { Knife = 0.5, Gun = 0.5 } end
end

local function AI_LearnEnemy(p, info)
    AI_LearnInit()
    local st = R.ai.learnData.enemyStats[p]
    if not st then
        st = { encounters = 0, hits = 0, misses = 0, kills = 0, deaths = 0,
            lastDist = 0, lastWeapon = nil, avgReaction = 0.2, threatLevel = 1.0 }
        R.ai.learnData.enemyStats[p] = st
    end
    st.encounters = st.encounters + 1
    if info.hit then st.hits = st.hits + 1 end
    if info.miss then st.misses = st.misses + 1 end
    if info.kill then st.kills = st.kills + 1 end
    if info.death then st.deaths = st.deaths + 1 end
    if info.dist then st.lastDist = info.dist end
    if info.weapon then st.lastWeapon = info.weapon end
    if info.reaction then st.avgReaction = st.avgReaction * 0.8 + info.reaction * 0.2 end
    local hitRate = st.hits / math.max(st.hits + st.misses, 1)
    local kd = (st.kills + 1) / (st.deaths + 1)
    st.threatLevel = math.clamp(hitRate * 2 + kd * 0.5, 0.1, 5.0)
    return st
end

local function AI_GetEnemyThreat(p)
    AI_LearnInit()
    local st = R.ai.learnData.enemyStats[p]
    if not st then return 1.0 end
    return st.threatLevel
end

local function AI_LearnWeapon(cls, success)
    AI_LearnInit()
    local wp = R.ai.learnData.weaponPref
    if cls and wp[cls] then
        wp[cls] = wp[cls] * 0.95 + (success and 0.55 or 0.45) * 0.05
    end
end

-- ============================================================
-- AI 状態機械
-- ============================================================
local AI_STATES = {
    Idle = "Idle",
    Search = "Search",
    Engage = "Engage",
    Retreat = "Retreat",
    Dodge = "Dodge",
    Orbit = "Orbit",
    Follow = "Follow",
    Heal = "Heal",
}

local function AI_SetState(state)
    if R.ai.state ~= state then
        R.ai.state = state
        R.ai.lastStateAt = os.clock()
        if S.aiDebug then
            Notify("AI状態: " .. state)
        end
    end
end

-- ============================================================
-- AI 入力エミュレーション
-- ============================================================
local function AI_PressKey(keyCode, duration)
    if not VIM then return end
    pcall(function()
        VIM:SendKeyEvent(true, keyCode, false, game)
        if duration and duration > 0 then
            task.delay(duration, function()
                pcall(function() VIM:SendKeyEvent(false, keyCode, false, game) end)
            end)
        end
    end)
end

local function AI_ReleaseKey(keyCode)
    if not VIM then return end
    pcall(function()
        VIM:SendKeyEvent(false, keyCode, false, game)
    end)
end

local function AI_SetKeyState(key, down)
    if R.autoPlay.keyStates[key] == down then return end
    R.autoPlay.keyStates[key] = down
    if down then
        AI_PressKey(key, 0)
    else
        AI_ReleaseKey(key)
    end
end

local function AI_ReleaseAllKeys()
    for key, down in pairs(R.autoPlay.keyStates) do
        if down then AI_ReleaseKey(key) end
    end
    R.autoPlay.keyStates = {}
end

-- ============================================================
-- AI 移動
-- ============================================================
local function AI_GetMoveDirection()
    return R.ai.moveDir or Vector3.new(0, 0, 0)
end

local function AI_ComputeMoveTarget()
    local c = Cam()
    local lc = CharOf(LocalPlayer)
    local lroot = lc and RootOf(lc)
    if not c or not lroot then return nil end
    local myPos = lroot.Position
    local target = R.target
    local tpos = R.rawPos
    if target and tpos then
        local dist = (tpos - myPos).Magnitude
        local cls = WeaponClass()
        local desiredDist = cls == "Knife" and 10 or 60
        local hp = HumOf(lc) and HumOf(lc).Health or 100
        local maxHP = HumOf(lc) and HumOf(lc).MaxHealth or 100
        -- 撤退判定
        if S.autoPlayRetreat and hp / maxHP * 100 < S.autoPlayRetreatHP then
            AI_SetState(AI_STATES.Retreat)
            return myPos + (myPos - tpos).Unit * 40
        end
        -- 距離調整
        if dist > desiredDist * 1.5 then
            return tpos
        elseif dist < desiredDist * 0.7 then
            return myPos + (myPos - tpos).Unit * 20
        end
        -- オービット
        if S.autoPlayOrbit then
            R.ai.orbitAngle = R.ai.orbitAngle + S.autoPlayOrbitSpeed * 0.05
            local orbitR = S.autoPlayOrbitDist
            local orbitPos = tpos + Vector3.new(math.cos(R.ai.orbitAngle) * orbitR, 0, math.sin(R.ai.orbitAngle) * orbitR)
            return orbitPos
        end
        return tpos
    end
    -- 敵がいない場合: 探索
    if S.autoPlaySearchRadius > 0 then
        AI_SetState(AI_STATES.Search)
        if not R.ai.searchTarget or os.clock() - (R.ai.searchAt or 0) > 3 then
            R.ai.searchAt = os.clock()
            local angle = math.random() * math.pi * 2
            local r = math.random(10, S.autoPlaySearchRadius)
            R.ai.searchTarget = myPos + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
        end
        return R.ai.searchTarget
    end
    return nil
end

local function AI_ApplyMovement(dt)
    if not S.autoPlayMove then return end
    local lc = CharOf(LocalPlayer)
    local lroot = lc and RootOf(lc)
    if not lc or not lroot then return end
    local hum = HumOf(lc)
    if not hum or hum.Health <= 0 then return end
    local moveTarget = AI_ComputeMoveTarget()
    if not moveTarget then
        AI_ReleaseAllKeys()
        return
    end
    local myPos = lroot.Position
    local dir = moveTarget - myPos
    if dir.Magnitude < 2 then
        AI_ReleaseAllKeys()
        return
    end
    local lookDir = dir.Unit
    local c = Cam()
    if c then
        local camCF = c.CFrame
        local localDir = camCF:VectorToObjectSpace(lookDir)
        local fx = localDir.X
        local fz = -localDir.Z
        -- W/S
        if fz > 0.3 then
            AI_SetKeyState(Enum.KeyCode.W, true)
            AI_SetKeyState(Enum.KeyCode.S, false)
        elseif fz < -0.3 then
            AI_SetKeyState(Enum.KeyCode.S, true)
            AI_SetKeyState(Enum.KeyCode.W, false)
        else
            AI_SetKeyState(Enum.KeyCode.W, false)
            AI_SetKeyState(Enum.KeyCode.S, false)
        end
        -- A/D (ストレイフ)
        if S.autoPlayStrafe then
            if fx > 0.3 then
                AI_SetKeyState(Enum.KeyCode.D, true)
                AI_SetKeyState(Enum.KeyCode.A, false)
            elseif fx < -0.3 then
                AI_SetKeyState(Enum.KeyCode.A, true)
                AI_SetKeyState(Enum.KeyCode.D, false)
            else
                AI_SetKeyState(Enum.KeyCode.A, false)
                AI_SetKeyState(Enum.KeyCode.D, false)
            end
        end
        -- スプリント
        if S.autoPlaySprint and dir.Magnitude > 30 then
            AI_SetKeyState(Enum.KeyCode.LeftShift, true)
        else
            AI_SetKeyState(Enum.KeyCode.LeftShift, false)
        end
        -- ジャンプ
        if S.autoPlayJump then
            local now = os.clock()
            if now > (R.ai.jumpNext or 0) and math.random() < 0.02 then
                R.ai.jumpNext = now + 1.5 + math.random()
                AI_PressKey(Enum.KeyCode.Space, 0.05)
            end
        end
    end
end

-- ============================================================
-- AI ドッジ
-- ============================================================
local function AI_DodgeStep(dt)
    if not S.aiDodge then return end
    local lc = CharOf(LocalPlayer)
    local lroot = lc and RootOf(lc)
    if not lroot then return end
    local now = os.clock()
    if now < (R.ai.strafeNext or 0) then return end
    -- 敵の攻撃方向を検知
    local threat = false
    for _, p in ipairs(PlayerList()) do
        if IsEnemy(p) then
            local char = CharOf(p)
            local hum = HumOf(char)
            if char and hum and hum.Health > 0 then
                local root = RootOf(char)
                if root then
                    local dist = (root.Position - lroot.Position).Magnitude
                    if dist < 40 then
                        local tool = char:FindFirstChildOfClass("Tool")
                        if tool then threat = true break end
                    end
                end
            end
        end
    end
    if threat then
        R.ai.strafeDir = -R.ai.strafeDir
        local key = R.ai.strafeDir > 0 and Enum.KeyCode.D or Enum.KeyCode.A
        AI_PressKey(key, 0.15)
        R.ai.strafeNext = now + 0.3 + math.random() * 0.2
    end
end

-- ============================================================
-- AI 武器切替
-- ============================================================
local function AI_AutoSwitchWeapon()
    if not S.aiAutoSwitch then return end
    local lc = CharOf(LocalPlayer)
    if not lc then return end
    local target = R.target
    if not target then return end
    local dist = R.rawPos and (R.rawPos - lc:GetPivot().Position).Magnitude or 999
    local desiredCls = dist < 20 and "Knife" or "Gun"
    local currentCls = R.myClass
    if currentCls ~= desiredCls then
        -- インベントリから該当ツールを探す
        local backpack = LocalPlayer:FindFirstChild("Backpack")
        if backpack then
            for _, tool in ipairs(backpack:GetChildren()) do
                if tool:IsA("Tool") then
                    local cls = ToolClass(tool)
                    if cls == desiredCls then
                        pcall(function() tool.Parent = lc end)
                        break
                    end
                end
            end
        end
    end
end

-- ============================================================
-- AI メイン更新
-- ============================================================
local function AI_Update(dt)
    if not S.autoPlay then return end
    local lc = CharOf(LocalPlayer)
    local lroot = lc and RootOf(lc)
    if not lc or not lroot then return end
    local hum = HumOf(lc)
    if not hum or hum.Health <= 0 then
        R.autoPlay.active = false
        AI_ReleaseAllKeys()
        if S.autoPlayRespawn then
            task.delay(S.autoPlayRespawnDelay, function()
                if not R.dead and S.autoPlay then
                    R.autoPlay.active = true
                end
            end)
        end
        return
    end
    R.autoPlay.active = true
    -- 学習更新
    if S.aiLearn then
        local hp = hum.Health
        if hp < R.ai.lastHP then
            R.ai.lastHP = hp
            R.ai.lastHPAt = os.clock()
        end
        R.ai.lastHP = hp
    end
    -- 状態判定
    local hasTarget = R.target ~= nil
    if hasTarget then
        if R.ai.state ~= AI_STATES.Engage and R.ai.state ~= AI_STATES.Retreat then
            AI_SetState(AI_STATES.Engage)
        end
    else
        if R.ai.state == AI_STATES.Engage then
            AI_SetState(AI_STATES.Search)
        end
    end
    -- 移動
    if S.aiMove then
        AI_ApplyMovement(dt)
    end
    -- ドッジ
    if S.aiDodge then
        AI_DodgeStep(dt)
    end
    -- 武器切替
    if S.aiAutoSwitch then
        AI_AutoSwitchWeapon()
    end
    -- 自動射撃（triggerがオフでもAIが撃つ）
    if S.aiAim and hasTarget and R.part then
        local now = os.clock()
        local reactionDelay = (1 - S.aiReaction / 100) * 0.3
        if now - (R.ai.targetSeenAt or 0) > reactionDelay then
            R.ai.targetSeenAt = now
            -- トリガーを強制発動
            if not S.trigger then
                R.triggerPulse = now
                local char = CharOf(LocalPlayer)
                local tool = char and char:FindFirstChildOfClass("Tool")
                if tool then
                    pcall(function() tool:Activate() end)
                end
            end
        end
    end
    -- 自動回復（アイテム使用）
    if S.aiAutoHeal and hum.Health / hum.MaxHealth < 0.5 then
        local backpack = LocalPlayer:FindFirstChild("Backpack")
        if backpack then
            for _, item in ipairs(backpack:GetChildren()) do
                if item:IsA("Tool") then
                    local nm = string.lower(item.Name)
                    if string.find(nm, "med") or string.find(nm, "heal") or string.find(nm, "bandage") then
                        pcall(function() item.Parent = lc end)
                        break
                    end
                end
            end
        end
    end
    -- 自動チャット
    if S.aiAutoChat and S.aiChatMsg ~= "" then
        local now = os.clock()
        if now - (R.ai.lastChatAt or 0) > 30 then
            R.ai.lastChatAt = now
            pcall(function()
                local chatBar = LocalPlayer:FindFirstChild("PlayerGui")
                if chatBar then
                    local tb = chatBar:FindFirstChild("Chat", true)
                    if tb and tb:IsA("TextBox") then
                        tb.Text = S.aiChatMsg
                        local ev = tb:FindFirstChildOfClass("RemoteEvent")
                        if ev then ev:FireServer(S.aiChatMsg) end
                    end
                end
            end)
        end
    end
end

-- ============================================================
-- スコア選定
-- ============================================================
local function ScoreTarget(p, char, hum, part, screenDist, worldDist, isAir)
    local val = PART_VALUE[part.Name] or 50
    local distFactor = 1 / (1 + worldDist / 200)
    local screenFactor = 1 / (1 + screenDist / 150)
    local hpFactor = 1 + (1 - hum.Health / math.max(hum.MaxHealth, 1)) * 0.4
    local airPenalty = (isAir and part.Name == "Head") and 0.6 or 1
    local stickyBonus = (p == R.target) and 1.15 or 1
    local threatBonus = S.aiLearn and AI_GetEnemyThreat(p) or 1.0
    return val * distFactor * screenFactor * hpFactor * airPenalty * stickyBonus * threatBonus
end

local CandBuf = {}
local CommitSt = { c = nil, aim = nil, fovLim = 0, done = false }

local function CommitTgt(e, lax)
    local st = CommitSt
    local pred = Predict(e.p, e.part, e.char)
    local sp, on = st.c:WorldToViewportPoint(pred)
    local lim = lax and (st.fovLim * 1.4) or st.fovLim
    local cdx, cdy = sp.X - st.aim.X, sp.Y - st.aim.Y
    if on and math.sqrt(cdx * cdx + cdy * cdy) > lim then return false end
    if R.target ~= e.p then R.targetSince = os.clock() end
    R.target, R.part = e.p, e.part
    R.pos = pred
    R.posAt = os.clock()
    R.rawPos = e.part.Position
    R.targetKey = e.key
    R.warmP, R.warmTick = e.p, R.tickId or 0
    st.done = true
    return true
end

local function TryCommitVisible(e)
    if Visible(e.p, e.part, e.char) then return CommitTgt(e) end
    local c, aim = CommitSt.c, CommitSt.aim
    if not c or not aim then return false end
    for _, part in ipairs(PartsFor(e.p, e.char)) do
        if part ~= e.part then
            local sp, on = c:WorldToViewportPoint(part.Position)
            if on and sp.Z > 0 then
                local dx, dy = sp.X - aim.X, sp.Y - aim.Y
                if math.sqrt(dx * dx + dy * dy) <= CommitSt.fovLim * 1.25 and Visible(e.p, part, e.char) then
                    local old = e.part
                    e.part = part
                    if CommitTgt(e) then return true end
                    e.part = old
                end
            end
        end
    end
    return false
end

local function SelectTarget()
    local c = Cam()
    if not c or R.charDead then R.target, R.part, R.pos, R.rawPos = nil, nil, nil, nil return end
    local aim = R.aimPoint
    local camPos = c.CFrame.Position
    local fovLim = S.multiFire and 1000000 or S.fov
    local distLim = S.multiFire and 1000000 or S.maxDist
    R.scanKeepAt = os.clock()
    local n = 0
    for _, p in ipairs(PlayerList()) do
        if IsEnemy(p) then
            local char = CharOf(p)
            local hum = HumOf(char)
            if char and hum and hum.Health > 0 and not InHidden(char) and not (S.ffCheck and HasFF(char)) then
                local root0 = RootOf(char)
                local skip = false
                if root0 and p ~= R.target then
                    local rp, ron = c:WorldToViewportPoint(root0.Position)
                    local pdx, pdy = rp.X - aim.X, rp.Y - aim.Y
                    if not ron or rp.Z <= 0 or math.sqrt(pdx * pdx + pdy * pdy) > fovLim * 1.25 + 90 then skip = true end
                end
                local bestPart, bestScore = nil, -math.huge
                local farB = 0
                if root0 and (root0.Position - camPos).Magnitude > 150 then farB = 30 end
                local airP = S.airTorso and IsAirborne(char)
                if not skip then
                    for _, part in ipairs(PartsFor(p, char)) do
                        local aimPos = part.Position
                        if S.predSelect and S.prediction and R.loadTier < 2 then aimPos = Predict(p, part, char) end
                        local sp, on = c:WorldToViewportPoint(aimPos)
                        if on and sp.Z > 0 then
                            local sdx, sdy = sp.X - aim.X, sp.Y - aim.Y
                            local d = math.sqrt(sdx * sdx + sdy * sdy)
                            local wd = (part.Position - camPos).Magnitude
                            if d <= fovLim * 1.25 and wd <= distLim then
                                local score = ScoreTarget(p, char, hum, part, d, wd, airP)
                                if farB > 0 and (part.Name == "UpperTorso" or part.Name == "Torso" or part.Name == "HumanoidRootPart") then score = score * 1.1 end
                                if score > bestScore then bestScore = score bestPart = part end
                            end
                        end
                    end
                end
                if bestPart then
                    n = n + 1
                    local e = CandBuf[n]
                    if not e then e = {} CandBuf[n] = e end
                    e.p, e.char, e.part, e.key = p, char, bestPart, bestScore
                end
            end
        end
    end
    for i = n + 1, #CandBuf do CandBuf[i] = nil end
    table.sort(CandBuf, R.cmpFn)
    CommitSt.c, CommitSt.aim, CommitSt.fovLim, CommitSt.done = c, aim, fovLim, false
    local now = os.clock()
    if not S.multiFire and R.target and R.part and (S.sticky or now < R.holdUntil) then
        local char = CharOf(R.target)
        local hum = HumOf(char)
        local stickyOk = char and hum and hum.Health > 0 and R.part.Parent == char and IsEnemy(R.target) and not InHidden(char) and not (S.ffCheck and HasFF(char))
        if stickyOk then
            local sroot = RootOf(char)
            if sroot and (sroot.Position - camPos).Magnitude > distLim then stickyOk = false end
        end
        if stickyOk then
            local bestPart, bestKey = R.part, math.huge
            for _, part in ipairs(PartsFor(R.target, char)) do
                local sp2, on2 = c:WorldToViewportPoint(part.Position)
                if on2 and sp2.Z > 0 then
                    local ddx, ddy = sp2.X - aim.X, sp2.Y - aim.Y
                    local d2 = math.sqrt(ddx * ddx + ddy * ddy)
                    local k2 = d2 - (PART_BONUS[part.Name] or 0)
                    if R.rawPos and (R.rawPos - camPos).Magnitude > 150 and (part.Name == "UpperTorso" or part.Name == "Torso" or part.Name == "HumanoidRootPart") then k2 = k2 - 30 end
                    if d2 <= S.fov * 1.4 and k2 < bestKey then bestKey = k2 bestPart = part end
                end
            end
            local sp, on = c:WorldToViewportPoint(bestPart.Position)
            local kdx, kdy = sp.X - aim.X, sp.Y - aim.Y
            if on and math.sqrt(kdx * kdx + kdy * kdy) <= S.fov * 1.4 and Visible(R.target, bestPart, char) then
                local e0 = R.stickyEnt
                e0.p, e0.char, e0.part, e0.key = R.target, char, bestPart, R.targetKey
                if CommitTgt(e0, true) then return end
            end
        end
    end
    if S.multiFire then
        R.multiKeepAt = os.clock()
        if n == 0 then R.target, R.part, R.pos, R.rawPos = nil, nil, nil, nil R.multiCurP = nil return end
        local start = 1
        if R.multiCurP then
            for i = 1, n do if CandBuf[i].p == R.multiCurP then start = i + 1 break end end
        end
        for k = 0, n - 1 do
            local idx = (start - 1 + k) % n + 1
            local e = CandBuf[idx]
            if TryCommitVisible(e) then
                R.multiCur = idx
                R.multiCurP = e.p
                return
            end
        end
        R.target, R.part, R.pos, R.rawPos = nil, nil, nil, nil
        return
    end
    local holdT = S.sticky and 0.12 or 0.05
    for i = 1, n do
        local e = CandBuf[i]
        if TryCommitVisible(e) then
            R.holdUntil = now + holdT
            return
        end
    end
    if not CommitSt.done and R.target and R.part then
        local char = CharOf(R.target)
        local hum = HumOf(char)
        local keep = false
        if char and hum and hum.Health > 0 and R.part.Parent == char and IsEnemy(R.target) and not InHidden(char) and not (S.ffCheck and HasFF(char)) then
            local sp, on = c:WorldToViewportPoint(R.part.Position)
            local fdx, fdy = sp.X - aim.X, sp.Y - aim.Y
            if on and math.sqrt(fdx * fdx + fdy * fdy) <= S.fov * 1.4 and (R.part.Position - camPos).Magnitude <= distLim then keep = true end
        end
        if keep then
            R.pos = Predict(R.target, R.part, char)
            R.posAt = os.clock()
            R.rawPos = R.part.Position
            R.warmP, R.warmTick = R.target, R.tickId or 0
        else
            R.target, R.part, R.pos, R.rawPos = nil, nil, nil, nil
        end
    end
end

-- ============================================================
-- 射撃判定
-- ============================================================
local function IsFiring()
    if os.clock() - (R.triggerPulse or 0) < 0.3 then return true end
    if R.inputDown then return true end
    local ok1, r1 = pcall(function() return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) end)
    if ok1 then return r1 == true end
    local ok2, r2 = pcall(function() return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) end)
    if ok2 and r2 then return true end
    return false
end

local function BendAllowedRaw()
    if S.maxBend and S.maxBend > 0 and R.pos then
        local c = Cam()
        if c then
            local fwd = c.CFrame.LookVector
            local dir = R.pos - c.CFrame.Position
            if dir.Magnitude > 0.01 then
                local ang = math.deg(math.acos(math.clamp(fwd:Dot(dir.Unit), -1, 1)))
                if ang > S.maxBend then return false end
            end
        end
    end
    return true
end

local function BendAllowed()
    local nowB = os.clock()
    if R.bendAt and nowB - R.bendAt < 0.008 then return R.bendVal end
    local v = BendAllowedRaw()
    R.bendAt, R.bendVal = nowB, v
    return v
end

local function BendPos()
    local p = R.pos
    if not p then return nil end
    local v = R.predVel
    if v and R.posAt then
        local dt = os.clock() - R.posAt
        if dt > 0 and dt < 0.06 then return p + v * dt end
    end
    return p
end

local function SilentReady()
    if R.dead or R.charDead or not S.silent then return false end
    if not R.part or not R.pos then return false end
    if S.fireGate and not IsFiring() then return false end
    if not BendAllowed() then return false end
    return RollChance()
end

local function OriginNear(origin)
    local c = Cam()
    if c and (origin - c.CFrame.Position).Magnitude <= 30 then return true end
    local lc = CharOf(LocalPlayer)
    local root = lc and RootOf(lc)
    if root and (origin - root.Position).Magnitude <= 30 then return true end
    return false
end

local function ControlsModule()
    if R.pmCache then return R.pmCache end
    local ok, pm = pcall(function()
        local ps = LocalPlayer:FindFirstChild("PlayerScripts")
        local mod = ps and ps:FindFirstChild("PlayerModule")
        if not mod then return nil end
        local m = require(mod)
        return m and m:GetControls()
    end)
    if ok and pm then R.pmCache = pm return pm end
    return nil
end

local function CornerTouch()
    if not VIM then return end
    local id = 91237
    pcall(function()
        local b = Enum.UserInputState.Begin.Value
        VIM:SendTouchEvent(id, b, 3, 3)
        VIM:SendTouchEvent(id, 3, 3, b)
    end)
    pcall(function()
        local e = Enum.UserInputState.End.Value
        VIM:SendTouchEvent(id, e, 3, 3)
        VIM:SendTouchEvent(id, 3, 3, e)
    end)
end

local function RestoreTouch(full)
    if not R.touchOnly or R.dead then return end
    local now = os.clock()
    if R.restoreAt and now - R.restoreAt < 0.03 then return end
    R.restoreAt = now
    local cache = R.tgCache
    if not cache or now - cache.at > 1 or (cache.tg and not cache.tg.Parent) then
        cache = { at = now }
        R.tgCache = cache
        pcall(function()
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            if pg then
                cache.tg = pg:FindFirstChild("TouchGui")
                cache.tcf = cache.tg and cache.tg:FindFirstChild("TouchControlFrame")
                cache.controls = pg:FindFirstChild("Controls")
                cache.mob = cache.controls and cache.controls:FindFirstChild("Mobile")
            end
        end)
    end
    pcall(function()
        local tg = cache.tg
        if tg then
            if tg:IsA("ScreenGui") and not tg.Enabled then tg.Enabled = true end
            local tcf = cache.tcf
            if tcf and tcf:IsA("GuiObject") and not tcf.Visible then tcf.Visible = true end
        end
        local controls = cache.controls
        if controls then
            if controls:IsA("ScreenGui") and not controls.Enabled then controls.Enabled = true end
            local mob = cache.mob
            if mob and mob:IsA("GuiObject") and not mob.Visible then mob.Visible = true end
        end
    end)
    if full then
        local pm = ControlsModule()
        if pm then
            local okE = pcall(function() pm:Enable() end)
            if not okE then R.pmCache = nil end
        end
    end
    CornerTouch()
end

local function Wrap(fn)
    if typeof(newcclosure) == "function" then
        local ok, r = pcall(newcclosure, fn)
        if ok and r then return r end
    end
    return fn
end

local function CallerIsGame()
    local nowG = os.clock()
    if R.callerAt and nowG - R.callerAt < 0.008 then return R.callerVal end
    local v = true
    if typeof(checkcaller) == "function" then
        local ok, r = pcall(checkcaller)
        if ok then v = not r end
    end
    R.callerAt, R.callerVal = nowG, v
    return v
end

local function InstallHooks()
    if R.hookMouse and R.hookRay then return end
    if typeof(hookmetamethod) ~= "function" then return end
    R.hasGnc = (typeof(getnamecallmethod) == "function")
    if S.silentMouse and Mouse and not R.hookMouse then
        local ok = pcall(function()
            local oldIndex
            oldIndex = hookmetamethod(game, "__index", Wrap(function(self, key)
                if self ~= Mouse or R.dead or not S.silent or not S.silentMouse then return oldIndex(self, key) end
                local isAimKey = (key == "Hit" or key == "Target" or key == "UnitRay")
                if not isAimKey or not CallerIsGame() or not SilentReady() then
                    return oldIndex(self, key)
                end
                if key == "Hit" then
                    local orig = oldIndex(self, key)
                    local bp = BendPos() or R.pos
                    if typeof(orig) == "CFrame" then
                        return CFrame.new(bp) * (orig - orig.Position)
                    end
                    return CFrame.new(bp)
                elseif key == "Target" then
                    return R.part
                elseif key == "UnitRay" then
                    local orig = oldIndex(self, key)
                    if typeof(orig) == "Ray" then
                        local dir = (BendPos() or R.pos) - orig.Origin
                        if dir.Magnitude > 0.01 then return Ray.new(orig.Origin, dir.Unit) end
                    end
                    local c = Cam()
                    if c then
                        local dir = (BendPos() or R.pos) - c.CFrame.Position
                        if dir.Magnitude > 0.01 then return Ray.new(c.CFrame.Position, dir.Unit) end
                    end
                    return oldIndex(self, key)
                end
                return oldIndex(self, key)
            end))
            R.hookMouse = true
        end)
        if not ok then R.hookMouse = false end
    end
    if (S.silentRay or S.silentCamRay) and not R.hookRay then
        local ok2 = pcall(function()
            local oldName
            oldName = hookmetamethod(game, "__namecall", Wrap(function(self, ...)
                if R.dead or R.selfRay or not S.silent then return oldName(self, ...) end
                local isWs = (self == Workspace)
                local isCam = (not isWs) and (self == R.camObj)
                if not isWs and not isCam then return oldName(self, ...) end
                if isWs and not S.silentRay then return oldName(self, ...) end
                if isCam and not S.silentCamRay then return oldName(self, ...) end
                local method = nil
                if R.hasGnc then
                    local okM, m = pcall(getnamecallmethod)
                    if okM then method = m end
                end
                if not method then return oldName(self, ...) end
                local isWsRay = isWs and (method == "Raycast" or method == "FindPartOnRay" or method == "FindPartOnRayWithIgnoreList" or method == "FindPartOnRayWithWhitelist")
                local isCamRay = isCam and (method == "ScreenPointToRay" or method == "ViewportPointToRay" or method == "ScreenPointToRayWithoutInset" or method == "ViewportPointToRayWithoutInset")
                if not isWsRay and not isCamRay then return oldName(self, ...) end
                if not CallerIsGame() or not SilentReady() then return oldName(self, ...) end
                if isCamRay then
                    local ray = oldName(self, ...)
                    if typeof(ray) == "Ray" then
                        local dir = (BendPos() or R.pos) - ray.Origin
                        if dir.Magnitude > 0.01 then return Ray.new(ray.Origin, dir.Unit * ray.Direction.Magnitude) end
                    end
                    return ray
                end
                local args = { ... }
                local nargs = select("#", ...)
                if isWsRay then
                    if method == "Raycast" and typeof(args[1]) == "Vector3" and typeof(args[2]) == "Vector3" and OriginNear(args[1]) then
                        local len = args[2].Magnitude
                        local dir = (BendPos() or R.pos) - args[1]
                        if dir.Magnitude > 0 then args[2] = dir.Unit * len end
                        return oldName(self, table.unpack(args, 1, nargs))
                    elseif method ~= "Raycast" and typeof(args[1]) == "Ray" and OriginNear(args[1].Origin) then
                        local r = args[1]
                        local dir = (BendPos() or R.pos) - r.Origin
                        if dir.Magnitude > 0 then dir = dir.Unit * r.Direction.Magnitude end
                        args[1] = Ray.new(r.Origin, dir)
                        return oldName(self, table.unpack(args, 1, nargs))
                    end
                    return oldName(self, ...)
                end
                return oldName(self, ...)
            end))
            R.hookRay = true
        end)
        if not ok2 then R.hookRay = false end
    end
end

-- ============================================================
-- ESP
-- ============================================================
local ESP_COLORS = {
    Red = Color3.fromRGB(255, 70, 70), Green = Color3.fromRGB(70, 255, 120),
    Blue = Color3.fromRGB(80, 150, 255), Purple = Color3.fromRGB(190, 110, 255),
    White = Color3.fromRGB(245, 245, 245), Orange = Color3.fromRGB(255, 150, 50),
    Cyan = Color3.fromRGB(60, 230, 230), Pink = Color3.fromRGB(255, 110, 190),
}
local GOLD_COL = Color3.fromRGB(255, 210, 60)
local SKEL_OUT_COL = Color3.fromRGB(5, 5, 8)
local KNIFE_COL = Color3.fromRGB(255, 80, 110)
local GUN_COL = Color3.fromRGB(80, 170, 255)
local function ShadeCol(c, f) return Color3.new(c.R * f, c.G * f, c.B * f) end
local function DesatCol(c) return Color3.new(c.R * 0.45 + 0.18, c.G * 0.45 + 0.18, c.B * 0.5 + 0.2) end

local DrawingOk = false
pcall(function()
    if typeof(Drawing) == "table" or typeof(Drawing) == "userdata" then
        local probe = Drawing.new("Square")
        probe:Remove()
        DrawingOk = true
    end
end)
pcall(function()
    if DrawingOk then
        local probe2 = Drawing.new("Text")
        probe2:Remove()
        R.drawText = true
    end
end)
pcall(function()
    if DrawingOk then
        local probe3 = Drawing.new("Line")
        probe3:Remove()
        local probe4 = Drawing.new("Circle")
        probe4:Remove()
        R.drawLine = true
    end
end)

local BONES = {
    { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}
local BONE_TIER = { 1, 1, 2, 2, 3, 2, 2, 3, 2, 2, 3, 2, 2, 3 }

local function SetIfChanged(draw, prop, value)
    if draw[prop] ~= value then draw[prop] = value return true end
    return false
end

local function ClearESP(p)
    local o = R.espObjs[p]
    if o then
        for _, d in pairs(o.draws) do
            if type(d) == "table" and d[1] ~= nil then
                for _, sd in ipairs(d) do pcall(function() sd:Remove() end) end
            else
                pcall(function() d:Remove() end)
            end
        end
        R.espObjs[p] = nil
    end
end

local function HideESP(o)
    if o.hidden then return end
    o.hidden = true
    for _, d in pairs(o.draws) do
        if type(d) == "table" and d[1] ~= nil then
            for _, sd in ipairs(d) do pcall(function() sd.Visible = false end) end
        else
            pcall(function() d.Visible = false end)
        end
    end
end

local function BuildESP(p)
    local ok, o = pcall(function()
        local box = Drawing.new("Square")
        box.Thickness = 1 box.Filled = false box.Transparency = 1 box.ZIndex = 5 box.Visible = false
        local fill = Drawing.new("Square")
        fill.Thickness = 0 fill.Filled = true fill.Transparency = 0.3 fill.ZIndex = 4 fill.Visible = false
        local hpBg = Drawing.new("Square")
        hpBg.Thickness = 0 hpBg.Filled = true hpBg.Transparency = 0.55
        hpBg.Color = Color3.fromRGB(10, 10, 14) hpBg.ZIndex = 5 hpBg.Visible = false
        local hp = Drawing.new("Square")
        hp.Thickness = 0 hp.Filled = true hp.Transparency = 1 hp.ZIndex = 6 hp.Visible = false
        local nameT, infoT = nil, nil
        if R.drawText then
            nameT = Drawing.new("Text")
            nameT.Center = true nameT.Outline = true nameT.Size = 13 nameT.Transparency = 1 nameT.ZIndex = 5 nameT.Visible = false
            pcall(function() nameT.Font = Drawing.Fonts.UI end)
            infoT = Drawing.new("Text")
            infoT.Center = true infoT.Outline = true infoT.Size = 12 infoT.Transparency = 1 infoT.ZIndex = 5 infoT.Visible = false
            pcall(function() infoT.Font = Drawing.Fonts.UI end)
        end
        local boxOut = Drawing.new("Square")
        boxOut.Thickness = 3 boxOut.Filled = false boxOut.Transparency = 1
        boxOut.Color = SKEL_OUT_COL boxOut.ZIndex = 4 boxOut.Visible = false
        local draws = { box = box, hp = hp, hpBg = hpBg, fill = fill, name = nameT, info = infoT, boxOut = boxOut }
        if R.drawLine then
            local lok, lg = pcall(function()
                local tracer = Drawing.new("Line")
                tracer.Thickness = 1 tracer.Transparency = 0.7 tracer.ZIndex = 4 tracer.Visible = false
                local dot = Drawing.new("Circle")
                dot.Thickness = 1 dot.Filled = true dot.Transparency = 1 dot.ZIndex = 6 dot.Visible = false
                local skel = {}
                for i = 1, #BONES do
                    local ln = Drawing.new("Line")
                    ln.Thickness = 1 ln.Transparency = 1 ln.ZIndex = 5 ln.Visible = false
                    skel[i] = ln
                end
                local skelOut = {}
                for i = 1, #BONES do
                    local ln = Drawing.new("Line")
                    ln.Thickness = 3 ln.Transparency = 1 ln.Color = SKEL_OUT_COL ln.ZIndex = 4 ln.Visible = false
                    skelOut[i] = ln
                end
                local skelJt = {}
                for i = 1, 5 do
                    local jt = Drawing.new("Circle")
                    jt.Thickness = 1 jt.Filled = true jt.Transparency = 1 jt.ZIndex = 6 jt.Visible = false
                    skelJt[i] = jt
                end
                local corner = {}
                for i = 1, 8 do
                    local ln = Drawing.new("Line")
                    ln.Thickness = 1 ln.Transparency = 1 ln.ZIndex = 5 ln.Visible = false
                    corner[i] = ln
                end
                return { tracer = tracer, dot = dot, skel = skel, skelOut = skelOut, skelJt = skelJt, corner = corner }
            end)
            if lok and lg then
                draws.tracer = lg.tracer draws.dot = lg.dot draws.skel = lg.skel
                draws.skelOut = lg.skelOut draws.skelJt = lg.skelJt draws.corner = lg.corner
            end
        end
        local aok, av = pcall(function()
            local tri = Drawing.new("Triangle")
            tri.Filled = true tri.Transparency = 0.9 tri.ZIndex = 5 tri.Visible = false
            return tri
        end)
        if aok and av then draws.arrow = av end
        return { draws = draws, hidden = true, nameKey = false }
    end)
    if ok and o then
        R.espObjs[p] = o
        return o
    end
    R.espFailAt = os.clock()
    return nil
end

local function RefreshESP()
    if not DrawingOk or not S.esp then
        for p, o in pairs(R.espObjs) do HideESP(o) end
        return
    end
    local c = Cam()
    if not c then return end
    local lc = CharOf(LocalPlayer)
    local lroot = lc and RootOf(lc)
    local now = os.clock()
    for _, p in ipairs(PlayerList()) do
        if p ~= LocalPlayer then
            local o = R.espObjs[p]
            local show = false
            if IsEnemy(p) then
                local char = CharOf(p)
                local hum = HumOf(char)
                local root = char and RootOf(char)
                local distW = root and (root.Position - (lroot and lroot.Position or c.CFrame.Position)).Magnitude or math.huge
                if char and hum and hum.Health > 0 and root and not InHidden(char) and distW <= S.espMaxDist then
                    if S.espArrows then
                        if not o and now - R.espFailAt > 2 then o = BuildESP(p) end
                        if o and o.draws.arrow then
                            local spA, onA = c:WorldToViewportPoint(root.Position)
                            local vp = c.ViewportSize
                            if spA.Z <= 0 or not onA or spA.X < 0 or spA.Y < 0 or spA.X > vp.X or spA.Y > vp.Y then
                                HideESP(o)
                                local ccx, ccy = vp.X / 2, vp.Y / 2
                                local dx, dy = spA.X - ccx, spA.Y - ccy
                                if spA.Z <= 0 then dx, dy = -dx, -dy end
                                local len = math.sqrt(dx * dx + dy * dy)
                                if len < 1 then dx, dy, len = 0, -1, 1 end
                                dx, dy = dx / len, dy / len
                                local rr = math.min(vp.X, vp.Y) * 0.40
                                local ax, ay = ccx + dx * rr, ccy + dy * rr
                                local distA = (root.Position - c.CFrame.Position).Magnitude
                                local sf = 1.25 - math.clamp(distA / 800, 0, 1) * 0.55
                                local isTgtA = (p == R.target)
                                if isTgtA and S.espTargetCol then sf = sf * 1.25 end
                                local tri = o.draws.arrow
                                tri.PointA = Vector2.new(ax + dx * 16 * sf, ay + dy * 16 * sf)
                                tri.PointB = Vector2.new(ax - dx * 8 * sf - dy * 8 * sf, ay - dy * 8 * sf + dx * 8 * sf)
                                tri.PointC = Vector2.new(ax - dx * 8 * sf + dy * 8 * sf, ay - dy * 8 * sf - dx * 8 * sf)
                                local acol = ESP_COLORS[S.espColor] or ESP_COLORS.Red
                                local acls = R.classCache[p]
                                if S.espRoleColor and acls == "Knife" then acol = KNIFE_COL
                                elseif S.espRoleColor and acls == "Gun" then acol = GUN_COL end
                                if isTgtA and S.espTargetCol then acol = GOLD_COL end
                                tri.Color = acol
                                tri.Transparency = isTgtA and 1 or 0.85
                                tri.Visible = true
                                o.hidden = false
                                show = true
                            end
                        end
                    end
                    local bc = nil
                    if not show then bc = R.bboxCache[p] end
                    if not show and (not bc or bc.char ~= char or now - bc.at > 0.5) then
                        local okB, cf, size = pcall(function() return char:GetBoundingBox() end)
                        if okB and cf then
                            bc = { char = char, size = size, off = root.CFrame:ToObjectSpace(cf), at = now }
                            R.bboxCache[p] = bc
                        else bc = nil end
                    end
                    if bc then
                        local cf, size = root.CFrame * bc.off, bc.size
                        local topW = (cf * CFrame.new(0, size.Y / 2, 0)).Position
                        local botW = (cf * CFrame.new(0, -size.Y / 2, 0)).Position
                        local tsp = c:WorldToViewportPoint(topW)
                        local bsp = c:WorldToViewportPoint(botW)
                        if tsp.Z > 0 and bsp.Z > 0 and bsp.Y > tsp.Y and (bsp.Y - tsp.Y) >= 6 then
                            if not o and now - R.espFailAt > 2 then o = BuildESP(p) end
                            if o then
                                local h = bsp.Y - tsp.Y
                                local w = h * 0.55
                                local tlS = c:WorldToViewportPoint((cf * CFrame.new(-size.X / 2, size.Y / 2, 0)).Position)
                                local trS = c:WorldToViewportPoint((cf * CFrame.new(size.X / 2, size.Y / 2, 0)).Position)
                                local cx = tsp.X
                                if tlS.Z > 0 and trS.Z > 0 then
                                    local w2 = math.abs(trS.X - tlS.X)
                                    if w2 >= 8 then w = w2 end
                                    cx = (tlS.X + trS.X) / 2
                                end
                                local col = ESP_COLORS[S.espColor] or ESP_COLORS.Red
                                local pcls = R.classCache[p]
                                if S.espRoleColor and pcls == "Knife" then col = KNIFE_COL
                                elseif S.espRoleColor and pcls == "Gun" then col = GUN_COL end
                                local isTgt = (p == R.target)
                                if isTgt and S.espTargetCol then col = GOLD_COL end
                                local alpha = 1
                                local visKnown, visOk = false, true
                                do
                                    local ve = R.visCache[p]
                                    if ve and now - ve.at < 0.6 then visKnown, visOk = true, ve.v end
                                end
                                if S.espDim and visKnown and not visOk then alpha = 0.45 end
                                if S.espDistFade then
                                    local fade = 1.15 - (distW / math.max(S.espMaxDist, 1)) * 0.55
                                    if fade < 0.45 then fade = 0.45 elseif fade > 1 then fade = 1 end
                                    alpha = alpha * fade
                                end
                                if S.espVisCol and visKnown and not visOk then col = DesatCol(col) end
                                local d = o.draws
                                if (o.boneChar ~= char or o.boneParts == nil or (o.bonePartial and now - (o.boneAt or 0) > 1)) and (S.espSkeleton or S.espSkelJoints or S.espHeadDot or S.espTargetCol) then
                                    o.boneChar = char o.boneAt = now
                                    local bp, bl, seen, partial = {}, {}, {}, false
                                    for i = 1, #BONES do
                                        local pa, pb = PartOf(char, BONES[i][1]), PartOf(char, BONES[i][2])
                                        if not pa or not pb then partial = true end
                                        bp[i] = { pa, pb }
                                        if pa and not seen[pa] then seen[pa] = true bl[#bl + 1] = pa end
                                        if pb and not seen[pb] then seen[pb] = true bl[#bl + 1] = pb end
                                    end
                                    o.boneParts, o.boneList, o.bonePartial = bp, bl, partial
                                    o.headPart = PartOf(char, "Head")
                                    if not o.projP then o.projP, o.projOn = {}, {} end
                                end
                                if d.arrow then d.arrow.Visible = false end
                                local frac = 0
                                if hum.MaxHealth > 0 then frac = math.clamp(hum.Health / hum.MaxHealth, 0, 1) end
                                if S.espHpSmooth then
                                    local pf = o.hpFrac
                                    if pf == nil or math.abs(frac - pf) > 0.5 then pf = frac else pf = pf + (frac - pf) * 0.35 end
                                    o.hpFrac = pf frac = pf
                                end
                                if o.hpCol == nil or math.abs(frac - (o.hpColF or -1)) > 0.02 then
                                    o.hpColF = frac
                                    o.hpCol = Color3.fromRGB(255 - math.floor(185 * frac), 60 + math.floor(195 * frac), 70)
                                end
                                local hpCol = o.hpCol
                                if d.fill then
                                    SetIfChanged(d.fill, "Visible", S.espChams and S.espFill)
                                    if d.fill.Visible then
                                        SetIfChanged(d.fill, "Position", Vector2.new(cx - w / 2, tsp.Y))
                                        SetIfChanged(d.fill, "Size", Vector2.new(w, h))
                                        SetIfChanged(d.fill, "Color", col)
                                        SetIfChanged(d.fill, "Transparency", 0.22 * alpha)
                                    end
                                end
                                local pad = 2
                                local bx, by = cx - w / 2 - pad, tsp.Y - pad
                                local bw, bh = w + pad * 2, h + pad * 2
                                local cornerMode = S.espBoxStyle == "Corner" and d.corner ~= nil
                                if d.boxOut then
                                    SetIfChanged(d.boxOut, "Visible", S.espChams and not cornerMode and S.espOutline)
                                    if d.boxOut.Visible then
                                        SetIfChanged(d.boxOut, "Position", Vector2.new(bx, by))
                                        SetIfChanged(d.boxOut, "Size", Vector2.new(bw, bh))
                                        SetIfChanged(d.boxOut, "Transparency", alpha)
                                    end
                                end
                                SetIfChanged(d.box, "Visible", S.espChams and not cornerMode)
                                if d.box.Visible then
                                    SetIfChanged(d.box, "Position", Vector2.new(bx, by))
                                    SetIfChanged(d.box, "Size", Vector2.new(bw, bh))
                                    SetIfChanged(d.box, "Color", col)
                                    SetIfChanged(d.box, "Transparency", alpha)
                                    SetIfChanged(d.box, "Thickness", isTgt and 2 or 1)
                                end
                                if d.corner then
                                    local cl = math.min(w, h) * 0.28
                                    local xl, xr = cx - w / 2, cx + w / 2
                                    for i = 1, 8 do
                                        local ln = d.corner[i]
                                        SetIfChanged(ln, "Visible", S.espChams and cornerMode)
                                        if ln.Visible then
                                            local fx, fy, tx2, ty2
                                            if i == 1 then fx, fy, tx2, ty2 = xl, tsp.Y, xl + cl, tsp.Y
                                            elseif i == 2 then fx, fy, tx2, ty2 = xr, tsp.Y, xr - cl, tsp.Y
                                            elseif i == 3 then fx, fy, tx2, ty2 = xl, tsp.Y, xl, tsp.Y + cl
                                            elseif i == 4 then fx, fy, tx2, ty2 = xr, tsp.Y, xr, tsp.Y + cl
                                            elseif i == 5 then fx, fy, tx2, ty2 = xl, bsp.Y, xl + cl, bsp.Y
                                            elseif i == 6 then fx, fy, tx2, ty2 = xr, bsp.Y, xr - cl, bsp.Y
                                            elseif i == 7 then fx, fy, tx2, ty2 = xl, bsp.Y, xl, bsp.Y - cl
                                            else fx, fy, tx2, ty2 = xr, bsp.Y, xr, bsp.Y - cl end
                                            SetIfChanged(ln, "From", Vector2.new(fx, fy))
                                            SetIfChanged(ln, "To", Vector2.new(tx2, ty2))
                                            SetIfChanged(ln, "Color", col)
                                            SetIfChanged(ln, "Transparency", alpha)
                                        end
                                    end
                                end
                                if d.hpBg then
                                    SetIfChanged(d.hpBg, "Visible", S.espHealth)
                                    if d.hpBg.Visible then
                                        SetIfChanged(d.hpBg, "Position", Vector2.new(bx - 6, by))
                                        SetIfChanged(d.hpBg, "Size", Vector2.new(5, bh))
                                    end
                                end
                                SetIfChanged(d.hp, "Visible", S.espHealth)
                                if d.hp.Visible then
                                    SetIfChanged(d.hp, "Position", Vector2.new(bx - 5, by + bh * (1 - frac)))
                                    SetIfChanged(d.hp, "Size", Vector2.new(3, bh * frac))
                                    SetIfChanged(d.hp, "Color", hpCol)
                                end
                                if d.tracer then
                                    SetIfChanged(d.tracer, "Visible", S.espTracer)
                                    if d.tracer.Visible then
                                        SetIfChanged(d.tracer, "From", Vector2.new(c.ViewportSize.X / 2, c.ViewportSize.Y))
                                        SetIfChanged(d.tracer, "To", Vector2.new(cx, bsp.Y))
                                        SetIfChanged(d.tracer, "Color", col)
                                        SetIfChanged(d.tracer, "Transparency", 0.7 * alpha)
                                    end
                                end
                                if d.dot then
                                    SetIfChanged(d.dot, "Visible", S.espHeadDot or (isTgt and S.espTargetCol))
                                    if d.dot.Visible then
                                        local headP = o.headPart or PartOf(char, "Head")
                                        local hsp = headP and c:WorldToViewportPoint(headP.Position) or tsp
                                        SetIfChanged(d.dot, "Position", Vector2.new(hsp.X, hsp.Y))
                                        SetIfChanged(d.dot, "Radius", math.clamp(h * 0.09, 2, 9) * ((isTgt and S.espTargetCol) and 1.35 or 1))
                                        SetIfChanged(d.dot, "Color", col)
                                        SetIfChanged(d.dot, "Transparency", alpha)
                                    end
                                end
                                if d.skel then
                                    local showSkel = S.espSkeleton and R.loadTier < 2 and o.boneParts ~= nil
                                    local skC1, skC2, skC3 = col, col, col
                                    local skTh = 1
                                    if showSkel then
                                        local skBase = col
                                        if S.espSkelMode == "Health" then skBase = hpCol
                                        elseif S.espSkelMode == "Custom" then skBase = ESP_COLORS[S.espSkelCol] or col end
                                        if S.espSkelMode ~= "Role" then
                                            if isTgt and S.espTargetCol then skBase = GOLD_COL end
                                            if S.espVisCol and visKnown and not visOk then skBase = DesatCol(skBase) end
                                        end
                                        skC1 = skBase skC2 = ShadeCol(skBase, 0.8) skC3 = ShadeCol(skBase, 0.62)
                                        skTh = math.clamp(math.floor(h / 70 + 0.5), 1, 3) * S.espSkelThick
                                        if skTh > 4 then skTh = 4 end
                                        for _, pt in ipairs(o.boneList) do
                                            local sp5, on5 = c:WorldToViewportPoint(pt.Position)
                                            o.projP[pt] = sp5 o.projOn[pt] = on5
                                        end
                                    end
                                    for i = 1, #BONES do
                                        local ln = d.skel[i]
                                        local lo = d.skelOut and d.skelOut[i]
                                        local vis = false
                                        if showSkel then
                                            local bp = o.boneParts[i]
                                            local pa, pb = bp[1], bp[2]
                                            if pa and pb then
                                                local sa, sb = o.projP[pa], o.projP[pb]
                                                if sa and sb and o.projOn[pa] and o.projOn[pb] and sa.Z > 0 and sb.Z > 0 then
                                                    local tier = BONE_TIER[i]
                                                    SetIfChanged(ln, "From", Vector2.new(sa.X, sa.Y))
                                                    SetIfChanged(ln, "To", Vector2.new(sb.X, sb.Y))
                                                    SetIfChanged(ln, "Color", tier == 1 and skC1 or tier == 2 and skC2 or skC3)
                                                    SetIfChanged(ln, "Transparency", alpha * (tier == 1 and 1 or tier == 2 and 0.92 or 0.85))
                                                    SetIfChanged(ln, "Thickness", (i == 1) and (skTh + 1) or skTh)
                                                    vis = true
                                                    if lo and S.espSkelOutline then
                                                        SetIfChanged(lo, "From", ln.From)
                                                        SetIfChanged(lo, "To", ln.To)
                                                        SetIfChanged(lo, "Thickness", ln.Thickness + 2)
                                                        SetIfChanged(lo, "Transparency", alpha * 0.9)
                                                    end
                                                end
                                            end
                                        end
                                        SetIfChanged(ln, "Visible", vis)
                                        if lo then SetIfChanged(lo, "Visible", vis and S.espSkelOutline == true) end
                                    end
                                    if d.skelJt then
                                        local jvis = showSkel and S.espSkelJoints
                                        for j = 1, 5 do
                                            local jt = d.skelJt[j]
                                            local jv2 = false
                                            if jvis then
                                                local jp = nil
                                                if j == 1 then jp = o.headPart
                                                elseif j == 2 then jp = o.boneParts[5][2]
                                                elseif j == 3 then jp = o.boneParts[8][2]
                                                elseif j == 4 then jp = o.boneParts[11][2]
                                                else jp = o.boneParts[14][2] end
                                                local sp6 = jp and o.projP[jp]
                                                if sp6 and o.projOn[jp] and sp6.Z > 0 then
                                                    SetIfChanged(jt, "Position", Vector2.new(sp6.X, sp6.Y))
                                                    SetIfChanged(jt, "Radius", math.clamp(h * 0.05, 1.5, 5))
                                                    SetIfChanged(jt, "Color", skC1)
                                                    SetIfChanged(jt, "Transparency", alpha)
                                                    jv2 = true
                                                end
                                            end
                                            SetIfChanged(jt, "Visible", jv2)
                                        end
                                    end
                                end
                                if d.name then
                                    SetIfChanged(d.name, "Visible", S.espName)
                                    if S.espName then
                                        SetIfChanged(d.name, "Position", Vector2.new(cx, tsp.Y - 17))
                                        if o.nameKey ~= pcls then
                                            o.nameKey = pcls
                                            d.name.Text = (pcls == "Knife" and "[刀] " or pcls == "Gun" and "[銃] " or "") .. p.DisplayName
                                        end
                                        SetIfChanged(d.name, "Color", col)
                                        SetIfChanged(d.name, "Transparency", alpha)
                                    end
                                end
                                if d.info then
                                    SetIfChanged(d.info, "Visible", S.espDistance)
                                    if S.espDistance then
                                        SetIfChanged(d.info, "Position", Vector2.new(cx, bsp.Y + 3))
                                        local dist = math.floor(distW)
                                        local wname = S.espWeaponName and R.className[p] or nil
                                        local ikey = dist * 100000 + math.floor(hum.Health) * 10 + (S.espHealth and 1 or 0)
                                        if o.infoKey ~= ikey or o.infoKeyW ~= wname then
                                            o.infoKey = ikey o.infoKeyW = wname
                                            local tx = S.espHealth and string.format("%dm  %d", dist, math.floor(hum.Health)) or string.format("%dm", dist)
                                            if wname then tx = tx .. "  " .. wname end
                                            d.info.Text = tx
                                        end
                                        if dist < 60 then SetIfChanged(d.info, "Color", Color3.fromRGB(255, 120, 120))
                                        elseif dist < 200 then SetIfChanged(d.info, "Color", Color3.fromRGB(235, 235, 240))
                                        else SetIfChanged(d.info, "Color", Color3.fromRGB(170, 180, 200)) end
                                        SetIfChanged(d.info, "Transparency", alpha)
                                    end
                                end
                                o.hidden = false
                                show = true
                            end
                        end
                    end
                end
            end
            if o and not show then HideESP(o) end
        end
    end
end

-- ============================================================
-- FPS ブースト
-- ============================================================
local function FpsCharSet()
    local now = os.clock()
    if not R.fpsCharSet or now - (R.fpsCharAt or 0) > 2 then
        R.fpsCharAt = now
        local t = {}
        pcall(function()
            for _, p in ipairs(Players:GetPlayers()) do
                if p.Character then t[p.Character] = true end
            end
        end)
        R.fpsCharSet = t
    end
    return R.fpsCharSet
end

local function FpsIsCharPart(d)
    local set = FpsCharSet()
    local node = d
    for _ = 1, 8 do
        node = node and node.Parent
        if not node then return false end
        if set[node] then return true end
    end
    return false
end

local function FpsTouch(d, ultra)
    local ok, cls = pcall(function() return d.ClassName end)
    if not ok or not cls then return end
    if cls == "ParticleEmitter" or cls == "Trail" or cls == "Beam" or cls == "Fire" or cls == "Smoke" or cls == "Sparkles" then
        if not R.fpsOrig[d] then
            local en = true
            pcall(function() en = d.Enabled end)
            R.fpsOrig[d] = { k = "fx", e = en }
        end
        pcall(function() d.Enabled = false end)
    elseif cls == "Decal" or cls == "Texture" then
        if not R.fpsOrig[d] then
            local tr = 0
            pcall(function() tr = d.Transparency end)
            R.fpsOrig[d] = { k = "dc", t = tr }
        end
        pcall(function() d.Transparency = 1 end)
    elseif ultra then
        local isPart = false
        pcall(function() isPart = d:IsA("BasePart") end)
        if isPart and not FpsIsCharPart(d) then
            if not R.fpsOrig[d] then
                local rec = nil
                pcall(function() rec = { k = "pt", m = d.Material, r = d.Reflectance } end)
                if rec then R.fpsOrig[d] = rec end
            end
            pcall(function()
                d.Material = Enum.Material.SmoothPlastic
                d.Reflectance = 0
            end)
        end
    end
end

local function FpsRestoreKind(kind)
    if not R.fpsOrig then return end
    for d, o in pairs(R.fpsOrig) do
        if o.k == kind then
            if kind == "fx" then pcall(function() d.Enabled = o.e end)
            elseif kind == "dc" then pcall(function() d.Transparency = o.t end)
            elseif kind == "pt" then pcall(function() d.Material = o.m d.Reflectance = o.r end) end
            R.fpsOrig[d] = nil
        end
    end
end

local function FpsRestoreAll()
    FpsRestoreKind("fx")
    FpsRestoreKind("dc")
    FpsRestoreKind("pt")
end

local function FpsApply()
    local on = S.fpsBoost
    pcall(function()
        local L = game:GetService("Lighting")
        if R.fpsLit == nil then
            local fx = {}
            for _, ch in ipairs(L:GetChildren()) do
                if ch:IsA("PostEffect") then fx[ch] = ch.Enabled end
            end
            R.fpsLit = { gs = L.GlobalShadows, fog = L.FogEnd, fx = fx }
        end
        for _, ch in ipairs(L:GetChildren()) do
            if ch:IsA("PostEffect") and R.fpsLit.fx[ch] == nil then
                local en2 = true
                pcall(function() en2 = ch.Enabled end)
                R.fpsLit.fx[ch] = en2
            end
        end
        L.GlobalShadows = on and false or R.fpsLit.gs
        if on then L.FogEnd = 100000 else L.FogEnd = R.fpsLit.fog end
        for fxo, en in pairs(R.fpsLit.fx) do pcall(function() fxo.Enabled = on and false or en end) end
    end)
    pcall(function()
        local T = Workspace.Terrain
        if T then
            if R.fpsTer == nil then R.fpsTer = { wr = T.WaterReflectivity, ws = T.WaterWaveSize, wsp = T.WaterWaveSpeed, dec = T.Decoration } end
            if on then
                T.WaterReflectivity = 0 T.WaterWaveSize = 0 T.WaterWaveSpeed = 0 T.Decoration = false
            else
                T.WaterReflectivity = R.fpsTer.wr T.WaterWaveSize = R.fpsTer.ws
                T.WaterWaveSpeed = R.fpsTer.wsp T.Decoration = R.fpsTer.dec
            end
        end
    end)
    pcall(function()
        if on then
            if R.fpsQual == nil then R.fpsQual = settings().Rendering.QualityLevel end
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        elseif R.fpsQual ~= nil then
            settings().Rendering.QualityLevel = R.fpsQual
        end
    end)
    if on then
        if not R.fpsOrig then R.fpsOrig = setmetatable({}, { __mode = "k" }) end
        for _, d in ipairs(Workspace:GetDescendants()) do pcall(FpsTouch, d, S.fpsUltra) end
        if not S.fpsUltra then FpsRestoreKind("pt") end
        if not R.fpsConn then
            R.fpsConn = Workspace.DescendantAdded:Connect(function(d)
                if S.fpsBoost and not R.dead then pcall(FpsTouch, d, S.fpsUltra) end
            end)
            Conn(R.fpsConn)
        end
        if not R.fpsLitConn then
            pcall(function()
                R.fpsLitConn = game:GetService("Lighting").ChildAdded:Connect(function(ch)
                    if S.fpsBoost and not R.dead and R.fpsLit then
                        pcall(function()
                            if ch:IsA("PostEffect") and R.fpsLit.fx[ch] == nil then
                                R.fpsLit.fx[ch] = ch.Enabled
                                ch.Enabled = false
                            end
                        end)
                    end
                end)
                Conn(R.fpsLitConn)
            end)
        end
    else
        if R.fpsConn then pcall(function() R.fpsConn:Disconnect() end) R.fpsConn = nil end
        if R.fpsLitConn then pcall(function() R.fpsLitConn:Disconnect() end) R.fpsLitConn = nil end
        FpsRestoreAll()
        R.fpsLit = nil R.fpsTer = nil R.fpsQual = nil
    end
end

local function FpsCapApply()
    pcall(function()
        if typeof(setfpscap) ~= "function" then return end
        if S.fpsUnlock then
            if R.fpsCapPrev == nil then
                R.fpsCapPrev = 60
                if typeof(getfpscap) == "function" then
                    local v = getfpscap()
                    if typeof(v) == "number" and v > 0 then R.fpsCapPrev = v end
                end
            end
            setfpscap(1000)
        elseif R.fpsCapPrev ~= nil then
            setfpscap(R.fpsCapPrev)
        end
    end)
end

-- ============================================================
-- GUI
-- ============================================================
local GuiParent = nil
pcall(function() if typeof(gethui) == "function" then GuiParent = gethui() end end)
if not GuiParent then pcall(function() GuiParent = game:GetService("CoreGui") end) end
if not GuiParent then GuiParent = LocalPlayer:WaitForChild("PlayerGui") end

local Overlay = Instance.new("ScreenGui")
Overlay.Name = RName()
Overlay.ResetOnSpawn = false
Overlay.DisplayOrder = 40 + math.random(0, 8)
Overlay.IgnoreGuiInset = true
if typeof(protectgui) == "function" then pcall(protectgui, Overlay) end
if not pcall(function() Overlay.Parent = GuiParent end) then
    pcall(function() Overlay.Parent = LocalPlayer:WaitForChild("PlayerGui") end)
end

local function Mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do
        if k ~= "Parent" then o[k] = v end
    end
    o.Parent = parent
    return o
end

R.colWhite = Color3.fromRGB(255, 255, 255)
R.colGreen = Color3.fromRGB(52, 211, 153)

local FovRing = Mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false }, Overlay)
Mk("UICorner", { CornerRadius = UDim.new(0.5, 0) }, FovRing)
local FovStroke = Mk("UIStroke", { Color = R.colWhite, Thickness = 1.5, Transparency = 0.35 }, FovRing)

local LineF = Mk("Frame", { AnchorPoint = Vector2.new(0, 0.5), BackgroundColor3 = R.colWhite, BackgroundTransparency = 0.3, BorderSizePixel = 0, Visible = false, Size = UDim2.new(0, 0, 0, 1) }, Overlay)

local FpsHud = Mk("TextLabel", { AnchorPoint = Vector2.new(0, 0), Position = UDim2.new(0, 10, 0, 10), Size = UDim2.new(0, 150, 0, 22), BackgroundTransparency = 1, BorderSizePixel = 0, TextColor3 = R.colWhite, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, Visible = false, Text = "" }, Overlay)
R.fpsHud = FpsHud
pcall(function() FpsHud.Font = Enum.Font.SourceSansBold end)

-- AI HUD
local AiHud = Mk("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.new(0, 220, 0, 120), BackgroundColor3 = Color3.fromRGB(12, 12, 18), BackgroundTransparency = 0.25, BorderSizePixel = 0, Visible = false }, Overlay)
Mk("UICorner", { CornerRadius = UDim.new(0, 8) }, AiHud)
local AiHudTitle = Mk("TextLabel", { Position = UDim2.new(0, 8, 0, 4), Size = UDim2.new(1, -16, 0, 20), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(255, 210, 60), TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, Text = "AI AUTO", Font = Enum.Font.SourceSansBold }, AiHud)
local AiHudState = Mk("TextLabel", { Position = UDim2.new(0, 8, 0, 26), Size = UDim2.new(1, -16, 0, 18), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(230, 230, 240), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Text = "状態: Idle", Font = Enum.Font.SourceSans }, AiHud)
local AiHudTarget = Mk("TextLabel", { Position = UDim2.new(0, 8, 0, 46), Size = UDim2.new(1, -16, 0, 18), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(230, 230, 240), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Text = "目標: なし", Font = Enum.Font.SourceSans }, AiHud)
local AiHudKills = Mk("TextLabel", { Position = UDim2.new(0, 8, 0, 66), Size = UDim2.new(1, -16, 0, 18), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(230, 230, 240), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Text = "K/D/A: 0/0/0", Font = Enum.Font.SourceSans }, AiHud)
local AiHudReact = Mk("TextLabel", { Position = UDim2.new(0, 8, 0, 86), Size = UDim2.new(1, -16, 0, 18), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(160, 170, 190), TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, Text = "反応: 80% / 攻撃: 50%", Font = Enum.Font.SourceSans }, AiHud)

local WindUI = nil
do
    local src = nil
    pcall(function() src = game:HttpGet("https://raw.githubusercontent.com/Footagesus/WindUI/d2c9bac5f96f997418d680d19cb759892542e492/dist/main.lua") end)
    if src and typeof(loadstring) == "function" then
        local fn = nil
        pcall(function() fn = loadstring(src) end)
        if fn then pcall(function() WindUI = fn() end) end
    end
end
R.windUI = WindUI

local function Notify(text)
    if WindUI then
        pcall(function() WindUI:Notify({ Title = "MVS2", Content = text, Duration = 3, Icon = "crosshair" }) end)
    end
end

local DEFAULTS = {}
for k, v in pairs(S) do DEFAULTS[k] = v end

local CLAMPS = {
    fov = { 40, 400 }, hitChance = { 10, 100 }, predAmount = { 0, 0.3 },
    knifeSpeed = { 60, 300 }, knifeDrop = { 0, 100 }, gunTravel = { 0, 0.15 },
    maxDist = { 100, 1200 }, maxBend = { 0, 120 }, triggerDelay = { 0, 600 },
    triggerCooldown = { 10, 1500 }, triggerRange = { 30, 600 }, stabRange = { 6, 30 },
    spinSpeed = { 180, 3600 }, espMaxDist = { 50, 1500 }, aimJitter = { 0, 50 }, espSkelThick = { 1, 3 },
    aiAggression = { 0, 100 }, aiReaction = { 0, 100 }, aiDifficulty = { 0.5, 2.0 },
    autoPlayFollowDist = { 5, 100 }, autoPlayRetreatHP = { 5, 80 }, autoPlayOrbitDist = { 5, 60 },
    autoPlayOrbitSpeed = { 0.1, 3.0 }, autoPlaySearchRadius = { 0, 200 }, autoPlayRespawnDelay = { 0, 10 },
}
local ENUMS = {
    weaponMode = { Auto = true, Knife = true, Gun = true },
    priority = { Score = true, Screen = true, Distance = true, Health = true },
    targetMode = { Closest = true, Head = true, Torso = true },
    espColor = { Red = true, Green = true, Blue = true, Purple = true, White = true, Orange = true, Cyan = true, Pink = true },
    espSkelMode = { Role = true, Health = true, Custom = true },
    espSkelCol = { Red = true, Green = true, Blue = true, Purple = true, White = true, Orange = true, Cyan = true, Pink = true },
    espBoxStyle = { Box = true, Corner = true },
    theme = { Dark = true, Indigo = true, Emerald = true, Rose = true, Amber = true, Sky = true, Midnight = true, Violet = true },
    guiKey = { RightShift = true, Insert = true, LeftAlt = true, RightControl = true },
    autoPlayMode = { Balanced = true, Aggressive = true, Defensive = true, Sniper = true, Rusher = true },
}

local function SanitizeConfig()
    for k, range in pairs(CLAMPS) do
        local v = S[k]
        if typeof(v) ~= "number" or v ~= v then S[k] = DEFAULTS[k]
        else S[k] = math.clamp(v, range[1], range[2]) end
    end
    for k, set in pairs(ENUMS) do
        if typeof(S[k]) ~= "string" or not set[S[k]] then S[k] = DEFAULTS[k] end
    end
    for k in pairs(S) do
        if typeof(S[k]) ~= typeof(DEFAULTS[k]) then S[k] = DEFAULTS[k] end
    end
end

local CFG_FILE = "settings_cache.json"
local function SaveConfig()
    local ok = pcall(function()
        if typeof(writefile) ~= "function" then error("no writefile") end
        local data = {}
        for k, v in pairs(S) do data[k] = v end
        writefile(CFG_FILE, HttpService:JSONEncode(data))
    end)
    if ok then Notify("設定を保存した") else Notify("保存できない環境です") end
end

local function LoadConfig(silentLoad)
    local ok = pcall(function()
        if typeof(readfile) ~= "function" then error("no readfile") end
        local raw = readfile(CFG_FILE)
        local data = HttpService:JSONDecode(raw)
        if typeof(data) == "table" then
            for k, v in pairs(data) do
                if S[k] ~= nil and typeof(S[k]) == typeof(v) then S[k] = v end
            end
        end
    end)
    SanitizeConfig()
    if ok then
        if R.guiSyncFns then for _, f in ipairs(R.guiSyncFns) do pcall(f) end end
        if WindUI then pcall(function() WindUI:SetTheme(S.theme) end) end
        pcall(FpsApply) pcall(FpsCapApply)
        if S.silent then pcall(InstallHooks) end
        if R.windWindow then
            pcall(function()
                local kc = Enum.KeyCode[S.guiKey]
                if kc and R.windWindow.SetToggleKey then R.windWindow:SetToggleKey(kc) end
            end)
        end
        if not silentLoad then Notify("設定を読み込んだ") end
    elseif not silentLoad then
        Notify("保存された設定がありません")
    end
    return ok
end

local function ApplyPreset()
    local P = { silent = true, fireGate = true, instantFire = true, wallCheck = true, teamCheck = true, prediction = true, predSelect = true, fitRecent = true, partSurf = true, resolver = true, esp = true, espChams = true, espSkeleton = true, espSkelOutline = true, espVisCol = true, espDim = true, espDistFade = true, espHpSmooth = true, espArrows = true, espName = true, espHealth = true, espDistance = true, showFov = true, autoPlay = true, aiAim = true, aiMove = true, aiDodge = true, aiPredict = true, aiTeamPlay = true, aiLearn = true, aiAutoSwitch = true, aiAutoHeal = true }
    for k, v in pairs(P) do S[k] = v end
    SanitizeConfig()
    if R.guiSyncFns then for _, f in ipairs(R.guiSyncFns) do pcall(f) end end
    if S.silent then pcall(InstallHooks) end
    Notify("推奨プリセットを適用した")
end

local function ResetConfig()
    for k, v in pairs(DEFAULTS) do S[k] = v end
    SanitizeConfig()
    if R.guiSyncFns then for _, f in ipairs(R.guiSyncFns) do pcall(f) end end
    if WindUI then pcall(function() WindUI:SetTheme(S.theme) end) end
    pcall(FpsApply) pcall(FpsCapApply)
    if S.silent then pcall(InstallHooks) end
    Notify("初期設定に戻した")
end

local function BuildGui()
    if not WindUI then return end
    R.guiSyncFns = {}
    local toggleKey = nil
    pcall(function() toggleKey = Enum.KeyCode[S.guiKey] end)
    local okW, Window = pcall(function()
        return WindUI:CreateWindow({
            Title = "discord@kurudojindegomen",
            Author = "Murderers vs Sheriffs 2 v25 AI",
            Icon = "crosshair",
            Folder = "MVS2",
            Size = UDim2.fromOffset(640, 480),
            MinSize = Vector2.new(560, 380),
            MaxSize = Vector2.new(960, 680),
            Theme = S.theme,
            ToggleKey = toggleKey,
            HideSearchBar = false,
            NewElements = true,
            Topbar = { Height = 44, ButtonsType = "Default" },
            OpenButton = { Title = "MVS2", CornerRadius = UDim.new(1, 0), StrokeThickness = 2, Enabled = true, Draggable = true, OnlyMobile = false, Scale = 0.5 },
        })
    end)
    if not okW then Window = nil end
    if not Window then return end
    R.windWindow = Window
    R.guiOpen = true
    pcall(function() Window:OnOpen(function() R.guiOpen = true end) end)
    pcall(function() Window:OnClose(function() R.guiOpen = false end) end)
    if R.touchOnly then
        pcall(function() Window:Close() end)
        R.guiOpen = false
    end
    pcall(function() Window:Tag({ Title = "v25 AI MAX", Icon = "cpu", Color = Color3.fromHex("#1c1c1c"), Border = true }) end)

    local function Tog(sec, title, desc, key, cb)
        local el = sec:Toggle({ Title = title, Desc = desc, Value = S[key], Callback = function(v)
            S[key] = v
            if cb then cb(v) end
        end })
        R.guiSyncFns[#R.guiSyncFns + 1] = function() if el and el.Set then pcall(function() el:Set(S[key], false) end) end end
        return el
    end
    local function Sli(sec, title, desc, key, min, max, step, cb)
        local el = sec:Slider({ Title = title, Desc = desc, Step = step, Value = { Min = min, Max = max, Default = S[key] }, Callback = function(v)
            S[key] = v
            if cb then cb(v) end
        end })
        R.guiSyncFns[#R.guiSyncFns + 1] = function() if el and el.Set then pcall(function() el:Set(S[key]) end) end end
        return el
    end
    local function Drop(sec, title, desc, key, pairsList, cb)
        local dispOf, valOf, values = {}, {}, {}
        for i, pr in ipairs(pairsList) do
            values[i] = pr[1] dispOf[pr[2]] = pr[1] valOf[pr[1]] = pr[2]
        end
        local el = sec:Dropdown({ Title = title, Desc = desc, Values = values, Value = dispOf[S[key]] or values[1], Callback = function(d)
            local v = valOf[d]
            if v ~= nil then S[key] = v if cb then cb(v) end end
        end })
        R.guiSyncFns[#R.guiSyncFns + 1] = function()
            if el then
                local disp = dispOf[S[key]] or values[1]
                if el.Select then pcall(function() el:Select(disp) end)
                elseif el.Set then pcall(function() el:Set(disp) end) end
            end
        end
        return el
    end

    local TabAI = Window:Tab({ Title = "AI", Icon = "cpu", Border = true })
    local TabAuto = Window:Tab({ Title = "自動プレイ", Icon = "play", Border = true })
    local TabSilent = Window:Tab({ Title = "サイレント", Icon = "crosshair", Border = true })
    local TabTrig = Window:Tab({ Title = "トリガー", Icon = "zap", Border = true })
    local TabESP = Window:Tab({ Title = "ESP", Icon = "eye", Border = true })
    local TabSys = Window:Tab({ Title = "設定", Icon = "settings", Border = true })

    do
        local sec = TabAI:Section({ Title = "AI 制御" })
        Tog(sec, "AI エイム", "AIが自動で照準・射撃を制御", "aiAim")
        Tog(sec, "AI 移動", "AIが自動で移動・ストレイフ", "aiMove")
        Tog(sec, "AI ドッジ", "敵の攻撃を検知して回避", "aiDodge")
        Tog(sec, "AI 予測", "AIが敵の動きを先読み", "aiPredict")
        Tog(sec, "AI 武器切替", "距離に応じて刀/銃を自動切替", "aiAutoSwitch")
        Tog(sec, "AI 自動回復", "体力低下時に回復アイテムを使用", "aiAutoHeal")
        Tog(sec, "AI 学習", "敵の行動パターンを学習して強化", "aiLearn")
        Tog(sec, "AI チームプレイ", "味方の位置を考慮した行動", "aiTeamPlay")
        Tog(sec, "AI デバッグ", "AI状態を通知で表示", "aiDebug")
        local sec2 = TabAI:Section({ Title = "AI パラメータ" })
        Sli(sec2, "攻撃性", "高いほど積極的に攻める（%）", "aiAggression", 0, 100, 5)
        Sli(sec2, "反応速度", "高いほど敵を早く認識（%）", "aiReaction", 0, 100, 5)
        Sli(sec2, "難易度", "AIの全体的な強さ倍率", "aiDifficulty", 0.5, 2.0, 0.1)
        local sec3 = TabAI:Section({ Title = "AI 自動チャット" })
        Tog(sec3, "自動チャット", "定期的にメッセージを送信", "aiAutoChat")
        local chatEl = sec3:Input({ Title = "チャットメッセージ", Desc = "送信するテキスト", Value = S.aiChatMsg, Callback = function(v) S.aiChatMsg = v end })
        R.guiSyncFns[#R.guiSyncFns + 1] = function() if chatEl and chatEl.Set then pcall(function() chatEl:Set(S.aiChatMsg) end) end end
    end

    do
        local sec = TabAuto:Section({ Title = "自動プレイ" })
        Tog(sec, "自動プレイ有効", "AIが完全自動でゲームをプレイ", "autoPlay")
        Drop(sec, "プレイモード", "Balanced=均衡 / Aggressive=攻撃 / Defensive=防御 / Sniper=狙撃 / Rusher=突撃", "autoPlayMode", { { "均衡", "Balanced" }, { "攻撃", "Aggressive" }, { "防御", "Defensive" }, { "狙撃", "Sniper" }, { "突撃", "Rusher" } })
        Tog(sec, "自動移動", "AIが自動で歩く", "autoPlayMove")
        Tog(sec, "自動ストレイフ", "左右に動いて被弾を減らす", "autoPlayStrafe")
        Tog(sec, "自動スプリント", "長距離移動時にダッシュ", "autoPlaySprint")
        Tog(sec, "自動ジャンプ", "ランダムにジャンプして回避", "autoPlayJump")
        Tog(sec, "自動オービット", "敵の周りを回転しながら攻撃", "autoPlayOrbit")
        Tog(sec, "自動撤退", "体力低下時に後退", "autoPlayRetreat")
        Tog(sec, "自動リスポーン", "死亡後に自動で復帰", "autoPlayRespawn")
        local sec2 = TabAuto:Section({ Title = "自動プレイ詳細" })
        Sli(sec2, "オービット距離", "敵の周りを回る半径（m）", "autoPlayOrbitDist", 5, 60, 5)
        Sli(sec2, "オービット速度", "回転速度（rad/s）", "autoPlayOrbitSpeed", 0.1, 3.0, 0.1)
        Sli(sec2, "撤退HP", "このHP%以下で撤退", "autoPlayRetreatHP", 5, 80, 5)
        Sli(sec2, "探索半径", "敵がいない時に探す範囲（m）", "autoPlaySearchRadius", 0, 200, 10)
        Sli(sec2, "リスポーン遅延", "死亡後の復帰待ち（秒）", "autoPlayRespawnDelay", 0, 10, 0.5)
    end

    do
        local sec = TabSilent:Section({ Title = "サイレントエイム" })
        Tog(sec, "有効", "カメラを動かさず弾道だけを敵へ曲げる", "silent", function(v) if v then InstallHooks() end end)
        Tog(sec, "Mouse.Hit / Target 曲げ", "ゲームがマウス座標を読む経路を書き換える", "silentMouse", function(v) if v then InstallHooks() end end)
        Tog(sec, "Raycast 系 曲げ", "Workspace のレイ判定の向きを書き換える", "silentRay", function(v) if v then InstallHooks() end end)
        Tog(sec, "カメラレイ曲げ", "Camera の ScreenPointToRay 等の向きを書き換える", "silentCamRay", function(v) if v then InstallHooks() end end)
        Tog(sec, "射撃中のみ曲げる", "撃っていない間は照準データを素通しする", "fireGate")
        local sec2 = TabSilent:Section({ Title = "ターゲット" })
        Drop(sec2, "狙う部位", "頭・胴体・最も近いを選択", "targetMode", { { "最も近い", "Closest" }, { "頭", "Head" }, { "胴体", "Torso" } })
        Drop(sec2, "優先度", "スコア=総合評価 / 画面 / 距離 / 体力", "priority", { { "スコア", "Score" }, { "画面", "Screen" }, { "距離", "Distance" }, { "体力", "Health" } })
        Sli(sec2, "FOV", "この円の中の敵だけを狙う（px）", "fov", 40, 400, 5)
        Sli(sec2, "最大距離", "これより遠い敵は狙わない（m）", "maxDist", 100, 1200, 25)
        Sli(sec2, "命中率", "100 未満では一定割合で曲げない（%）", "hitChance", 10, 100, 5)
        Sli(sec2, "最大偏向角", "カメラ向きから大きく外れた射撃は曲げない", "maxBend", 0, 120, 5)
        Tog(sec2, "壁チェック", "壁の向こうの敵は狙わない", "wallCheck")
        Tog(sec2, "チームチェック", "味方を狙わない", "teamCheck")
        Tog(sec2, "スティッキー", "一度狙った敵を少し優先し続ける", "sticky")
        Tog(sec2, "保護チェック", "スポーン保護中の敵を狙わない", "ffCheck")
        local sec3 = TabSilent:Section({ Title = "予測" })
        Tog(sec3, "予測", "カルマンフィルタで着弾位置を先読み", "prediction")
        Tog(sec3, "予測位置で選定", "候補選定も予測位置で行う", "predSelect")
        Tog(sec3, "空中は胴体優先", "ジャンプ中の敵は頭より胴体を優先", "airTorso")
        Tog(sec3, "加重フィット", "直近の動きを重く見る", "fitRecent")
        Tog(sec3, "表面クランプ", "狙う点を部位の表面に収める", "partSurf")
        Sli(sec3, "予測量", "基本の先読み時間（秒）", "predAmount", 0, 0.3, 0.005)
        Tog(sec3, "Ping 補正", "自分の Ping 分だけ予測を伸ばす", "pingComp")
        Tog(sec3, "リゾルバ", "速度急変時にフィルタをリセット", "resolver")
        Sli(sec3, "ヒット位置ばらつき", "狙う点を部位の中でばらつかせる（%）", "aimJitter", 0, 50, 1)
        Drop(sec3, "武器種別", "自動は装備中の武器で判定", "weaponMode", { { "自動", "Auto" }, { "刀", "Knife" }, { "銃", "Gun" } })
        Sli(sec3, "投げ速度", "刀の投げの速さ（studs/秒）", "knifeSpeed", 60, 300, 5)
        Sli(sec3, "投げ落下補正", "投げの放物線落下補正（%）", "knifeDrop", 0, 100, 5)
        Sli(sec3, "銃の到達時間", "銃弾の到達遅れ（秒）", "gunTravel", 0, 0.15, 0.005)
        local sec4 = TabSilent:Section({ Title = "表示" })
        Tog(sec4, "FOV 円", "有効範囲を画面に表示", "showFov")
        Tog(sec4, "ターゲット線", "狙っている敵へ線を表示", "showLine")
    end

    do
        local sec = TabTrig:Section({ Title = "トリガーボット" })
        Tog(sec, "有効", "狙った敵が確定したら自動で攻撃", "trigger")
        Tog(sec, "全員オート", "画面に写った敵全員を順番に自動で撃つ", "multiFire")
        Tog(sec, "即時発射", "敵を認識した瞬間に撃つ", "instantFire")
        Sli(sec, "発動遅延", "同じ敵を狙い続けてから撃つまで（ms）", "triggerDelay", 0, 600, 10)
        Sli(sec, "クールダウン", "発動間隔の下限（ms）", "triggerCooldown", 10, 1500, 10)
        Sli(sec, "範囲（銃・投げ）", "この距離まで自動発動（m）", "triggerRange", 30, 600, 10)
        Sli(sec, "斬撃の範囲（刀）", "刀の接近攻撃が届く距離（m）", "stabRange", 6, 30, 1)
        Tog(sec, "刀の自動投げ", "斬撃範囲の外では投げる", "triggerThrow")
    end

    do
        local sec = TabESP:Section({ Title = "ESP" })
        Tog(sec, "有効", "敵の情報を壁越しに表示", "esp")
        Tog(sec, "ボックス", "体の枠を描く", "espChams")
        Drop(sec, "ボックス形式", "通常は四角、コーナーは四隅だけ", "espBoxStyle", { { "通常", "Box" }, { "コーナー", "Corner" } })
        Tog(sec, "塗りつぶし", "ボックス内を薄く塗る", "espFill")
        Tog(sec, "スケルトン", "骨格の線を描く", "espSkeleton")
        Tog(sec, "スケルトン輪郭", "骨格の下に黒い輪郭", "espSkelOutline")
        Drop(sec, "スケルトンの色", "体力 / 役割 / 固定", "espSkelMode", { { "体力", "Health" }, { "役割", "Role" }, { "固定", "Custom" } })
        Drop(sec, "スケルトン固定色", "固定色の選択", "espSkelCol", { { "赤", "Red" }, { "緑", "Green" }, { "青", "Blue" }, { "紫", "Purple" }, { "白", "White" }, { "橙", "Orange" }, { "水色", "Cyan" }, { "桃", "Pink" } })
        Sli(sec, "スケルトンの太さ", "線の太さの倍率", "espSkelThick", 1, 3, 1)
        Tog(sec, "関節ドット", "関節に点を表示", "espSkelJoints")
        Tog(sec, "武器名表示", "距離表示に武器名も出す", "espWeaponName")
        Tog(sec, "トレーサー", "画面下から敵へ線を引く", "espTracer")
        Tog(sec, "頭ドット", "頭の位置に点を表示", "espHeadDot")
        Tog(sec, "名前＋武器", "頭上に名前と装備武器を表示", "espName")
        Tog(sec, "武器で色分け", "刀持ちは赤、銃持ちは青", "espRoleColor")
        Tog(sec, "体力バー", "左に体力バーを表示", "espHealth")
        Tog(sec, "距離", "下に距離と体力を表示", "espDistance")
        Sli(sec, "ESP 距離上限", "これより遠い敵は表示しない（m）", "espMaxDist", 50, 1500, 25)
        Tog(sec, "画面外の矢印", "画面外の敵を矢印で示す", "espArrows")
        Tog(sec, "ターゲット強調", "狙っている敵を金色＋太枠で表示", "espTargetCol")
        Tog(sec, "壁越し減光", "壁の向こうの敵を薄く表示", "espDim")
        Tog(sec, "ボックス輪郭", "ボックスの外側に黒い輪郭", "espOutline")
        Tog(sec, "可視で色分け", "見えている敵は通常色、壁越しはくすんだ色", "espVisCol")
        Tog(sec, "距離フェード", "遠い敵ほど薄く表示", "espDistFade")
        Tog(sec, "体力バーの滑らかさ", "体力バーの変化を滑らかに", "espHpSmooth")
        Drop(sec, "ESP の色", "武器色分けがオフの時の色", "espColor", { { "赤", "Red" }, { "緑", "Green" }, { "青", "Blue" }, { "紫", "Purple" }, { "白", "White" }, { "橙", "Orange" }, { "水色", "Cyan" }, { "桃", "Pink" } })
    end

    do
        local sec = TabSys:Section({ Title = "状態" })
        R.statusPara = sec:Paragraph({ Title = "状態", Desc = "初期化中" })
        local secF = TabSys:Section({ Title = "FPS ブースト" })
        R.fpsPara = secF:Paragraph({ Title = "現在の FPS", Desc = "計測中" })
        Tog(secF, "FPS ブースト", "影・ポストエフェクト・パーティクルを切る", "fpsBoost", function() FpsApply() end)
        Tog(secF, "超軽量（材質フラット）", "全パーツの材質をフラット化", "fpsUltra", function() FpsApply() end)
        Tog(secF, "FPS 上限解除", "FPS キャップを 1000 に", "fpsUnlock", function() FpsCapApply() end)
        Tog(secF, "FPS を画面に表示", "左上に現在の FPS を常時表示", "showFpsHud")
        local secS = TabSys:Section({ Title = "スピンボット" })
        Tog(secS, "スピンボット", "自分の体を高速で回転させ続ける", "spinBot")
        Sli(secS, "回転速度", "1秒あたりの回転角度（度）", "spinSpeed", 180, 3600, 60)
        local sec2 = TabSys:Section({ Title = "テーマ・キー" })
        Drop(sec2, "テーマ", "WindUI の配色テーマ", "theme", { { "Dark", "Dark" }, { "Indigo", "Indigo" }, { "Emerald", "Emerald" }, { "Rose", "Rose" }, { "Amber", "Amber" }, { "Sky", "Sky" }, { "Midnight", "Midnight" }, { "Violet", "Violet" } }, function(v)
            pcall(function() WindUI:SetTheme(v) end)
        end)
        Drop(sec2, "GUI 開閉キー", "Insert は常に併用できる", "guiKey", { { "右Shift", "RightShift" }, { "Insert", "Insert" }, { "左Alt", "LeftAlt" }, { "右Ctrl", "RightControl" } }, function(v)
            pcall(function()
                local kc = Enum.KeyCode[v]
                if kc and Window.SetToggleKey then Window:SetToggleKey(kc) end
            end)
        end)
        local sec3 = TabSys:Section({ Title = "設定ファイル" })
        sec3:Button({ Title = "設定を保存", Desc = "今の設定をファイルに保存", Callback = function() SaveConfig() end })
        sec3:Button({ Title = "設定を読込", Desc = "保存した設定を読み込む", Callback = function() LoadConfig(false) end })
        sec3:Button({ Title = "推奨プリセット", Desc = "AI＋自動プレイ＋ESP の推奨構成を適用", Callback = function() ApplyPreset() end })
        sec3:Button({ Title = "初期設定に戻す", Desc = "全ての設定を初期値に戻す", Callback = function() ResetConfig() end })
        sec3:Button({ Title = "アンロード", Desc = "全機能を止めて GUI を消す", Color = Color3.fromHex("#ff4830"), Callback = function() CTL.Unload() end })
    end
    pcall(function() Window:SelectTab(1) end)
end

-- ============================================================
-- 入力
-- ============================================================
Conn(UserInputService.InputBegan:Connect(function(input, gpe)
    if input.UserInputType == Enum.UserInputType.Touch then R.touchOnly = true end
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        R.inputs[input] = true R.inputDown = true R.inputStamp = os.clock()
    elseif input.UserInputType == Enum.UserInputType.Touch then
        if not R.touchOnly or gpe then
            R.inputs[input] = true R.inputDown = true R.inputStamp = os.clock()
        end
    end
    if gpe then return end
    if input.KeyCode == Enum.KeyCode.Insert and R.windWindow then
        pcall(function()
            if R.guiOpen then R.windWindow:Close() else R.windWindow:Open() end
        end)
    end
end))

Conn(UserInputService.InputEnded:Connect(function(input)
    if R.inputs[input] then
        R.inputs[input] = nil
        if not next(R.inputs) then R.inputDown = false end
    end
end))

-- ============================================================
-- ステータス
-- ============================================================
local function UpdateStatus()
    local hookOk = R.hookMouse or R.hookRay
    local clsTx = R.myClass == "Knife" and "刀" or R.myClass == "Gun" and "銃" or "素手"
    local stx = (hookOk and "フック有効" or (typeof(hookmetamethod) == "function" and "フック未確認" or "フック不可")) .. "・" .. clsTx
    if R.statusText ~= stx then
        R.statusText = stx
        if R.statusPara then pcall(function() R.statusPara:SetDesc(stx) end) end
    end
    local ftx = string.format("現在 %d FPS", math.floor((R.fpsNow or 0) + 0.5))
    pcall(function()
        if typeof(getfpscap) == "function" then
            local cap = getfpscap()
            if typeof(cap) == "number" and cap > 0 then ftx = ftx .. string.format("（上限 %d）", math.floor(cap)) end
        end
    end)
    if R.fpsText ~= ftx then
        R.fpsText = ftx
        if R.fpsPara then pcall(function() R.fpsPara:SetDesc(ftx) end) end
    end
    if R.fpsHud then
        local hv = S.showFpsHud == true
        if R.fpsHud.Visible ~= hv then R.fpsHud.Visible = hv end
        if hv and R.fpsHud.Text ~= ftx then R.fpsHud.Text = ftx end
    end
end

-- ============================================================
-- スピンボット
-- ============================================================
local function SpinStep(dt)
    if not S.spinBot or R.charDead then return end
    local char = CharOf(LocalPlayer)
    local root = RootOf(char)
    if not char or not root then return end
    R.spinAng = (R.spinAng or 0) + math.rad(S.spinSpeed) * (dt or 0.016)
    local pos = root.Position
    local ang = R.spinAng % (math.pi * 2)
    pcall(function()
        root.CFrame = CFrame.new(pos) * CFrame.Angles(0, ang, 0)
    end)
end

-- ============================================================
-- トリガー
-- ============================================================
local function WeaponReady(tool, char)
    if not tool then return false end
    local ok, cd = pcall(function() return tool:GetAttribute("Cooldown") end)
    if ok and typeof(cd) == "number" and cd > 0 then return false end
    local ok2, rel = pcall(function() return tool:GetAttribute("Reloading") end)
    if ok2 and rel == true then return false end
    local ok3, ammo = pcall(function() return tool:GetAttribute("Ammo") end)
    if ok3 and typeof(ammo) == "number" and ammo <= 0 then return false end
    return true
end

local function TriggerStep()
    if not (S.trigger or S.multiFire or S.autoPlay) or R.charDead then return end
    if not R.part or not R.target or not R.rawPos then return end
    if S.silent and not RollChance() then return end
    local c = Cam()
    if not c then return end
    local now = os.clock()
    if not S.multiFire and S.instantFire then
        if R.warmP ~= R.target or R.warmTick == nil or (R.tickId or 0) - R.warmTick > 1 then return end
        local charT = CharOf(R.target)
        local humT = HumOf(charT)
        if not charT or not humT or humT.Health <= 0 or R.part.Parent ~= charT or not IsEnemy(R.target) or InHidden(charT) or (S.ffCheck and HasFF(charT)) then return end
        if S.wallCheck and not Visible(R.target, R.part, charT) then return end
    end
    local dist = (R.rawPos - c.CFrame.Position).Magnitude
    local cls = WeaponClass()
    local char = CharOf(LocalPlayer)
    local tool = char and char:FindFirstChildOfClass("Tool")
    if not tool then return end
    if not WeaponReady(tool, char) then return end
    if not S.multiFire and not S.instantFire and now - (R.targetSince or 0) < S.triggerDelay / 1000 then return end
    local cdFloor = S.instantFire and 10 or 50
    if now - (R.lastTrigger or 0) < math.max(S.triggerCooldown, cdFloor) / 1000 then return end
    local function markFired()
        R.lastTrigger = now
        R.triggerPulse = now
    end
    if cls == "Knife" and dist > S.stabRange then
        if not S.triggerThrow then return end
        if not S.multiFire and dist > S.triggerRange then return end
        if R.throwBackoff and now < R.throwBackoff then return end
        local remote = nil
        pcall(function()
            for _, ch in ipairs(tool:GetChildren()) do
                if ch:IsA("RemoteEvent") and string.find(string.lower(ch.Name), "throw", 1, true) then remote = ch return end
            end
        end)
        if remote then
            markFired()
            pcall(function() remote:FireServer() end)
            return
        end
        local kp = nil
        pcall(function() if typeof(keypress) == "function" then kp = keypress end end)
        if not kp and not VIM then R.throwBackoff = now + 1 return end
        markFired()
        local hold = 0.025 + math.random() * 0.02
        if kp then
            pcall(function()
                kp(Enum.KeyCode.E.Value)
                task.delay(hold, function() pcall(function() if typeof(keyrelease) == "function" then keyrelease(Enum.KeyCode.E.Value) end end) end)
            end)
        else
            pcall(function()
                VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game)
                task.delay(hold, function() pcall(function() VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game) end) end)
            end)
        end
        return
    end
    if not S.multiFire and dist > S.triggerRange and cls ~= "Knife" then return end
    if not S.multiFire and cls == "Knife" and dist > S.triggerRange then return end
    local hasPress, hasClick = false, false
    if not R.touchOnly then
        pcall(function() hasPress = (typeof(mouse1press) == "function" and typeof(mouse1release) == "function") end)
        pcall(function() hasClick = (typeof(mouse1click) == "function") end)
    end
    markFired()
    pcall(function() tool:Activate() end)
    if R.touchOnly then
        local ap = R.aimPoint
        local remote = nil
        pcall(function()
            for _, ch in ipairs(tool:GetDescendants()) do
                if ch:IsA("RemoteEvent") then
                    local nm = string.lower(ch.Name)
                    if string.find(nm, "shoot", 1, true) or string.find(nm, "fire", 1, true) then remote = ch return end
                end
            end
        end)
        if remote then pcall(function() remote:FireServer() end) end
        local sent = false
        if VIM then
            pcall(function()
                local bs = Enum.UserInputState.Begin.Value
                VIM:SendTouchEvent(977001, bs, ap.X, ap.Y)
                sent = true
            end)
            pcall(function()
                local bs = Enum.UserInputState.Begin.Value
                VIM:SendTouchEvent(977001, ap.X, ap.Y, bs)
                sent = true
            end)
            if sent then
                task.delay(0.03, function()
                    pcall(function() VIM:SendTouchEvent(977001, Enum.UserInputState.End.Value, ap.X, ap.Y) end)
                    pcall(function() VIM:SendTouchEvent(977001, ap.X, ap.Y, Enum.UserInputState.End.Value) end)
                end)
            end
        end
        if not sent and VIM then
            pcall(function()
                VIM:SendMouseButtonEvent(ap.X, ap.Y, 0, true, game, 0)
                task.delay(0.03, function() pcall(function() VIM:SendMouseButtonEvent(ap.X, ap.Y, 0, false, game, 0) end) end)
            end)
        end
        task.delay(0.02, RestoreTouch)
    elseif hasPress then
        pcall(function()
            mouse1press()
            task.delay(0.03, function() pcall(mouse1release) end)
        end)
    elseif hasClick then
        pcall(mouse1click)
    elseif VIM then
        local ap = R.aimPoint
        pcall(function()
            VIM:SendMouseButtonEvent(ap.X, ap.Y, 0, true, game, 0)
            task.delay(0.03, function() pcall(function() VIM:SendMouseButtonEvent(ap.X, ap.Y, 0, false, game, 0) end) end)
        end)
    end
end

local function PulseTool(tool)
    if not tool then return end
    local okT = false
    pcall(function() okT = tool:IsA("Tool") end)
    if not okT then return end
    if not R.pulsedTools then R.pulsedTools = {} end
    if R.pulsedTools[tool] then return end
    R.pulsedTools[tool] = true
    pcall(function()
        tool.Activated:Connect(function() R.triggerPulse = os.clock() end)
    end)
end

local DiedConn = nil
local function BindLocalCharacter(char)
    R.target, R.part, R.pos, R.rawPos = nil, nil, nil, nil
    VisFilterChar = nil
    if DiedConn then pcall(function() DiedConn:Disconnect() end) DiedConn = nil end
    if R.actChildConn then pcall(function() R.actChildConn:Disconnect() end) R.actChildConn = nil end
    R.pulsedTools = {}
    pcall(function()
        for _, ch in ipairs(char:GetChildren()) do PulseTool(ch) end
        R.actChildConn = char.ChildAdded:Connect(function(ch) PulseTool(ch) end)
    end)
    local hum = HumOf(char)
    if hum then
        R.charDead = hum.Health <= 0
        DiedConn = hum.Died:Connect(function()
            R.charDead = true
            R.target, R.part, R.pos, R.rawPos = nil, nil, nil, nil
            R.ai.deaths = R.ai.deaths + 1
            R.ai.killStreak = 0
            if S.aiLearn then
                for _, p in ipairs(PlayerList()) do
                    if IsEnemy(p) then
                        AI_LearnEnemy(p, { death = true })
                    end
                end
            end
        end)
    else
        R.charDead = true
        task.spawn(function()
            local h = nil
            pcall(function() h = char:WaitForChild("Humanoid", 5) end)
            if h and not R.dead and CharOf(LocalPlayer) == char then BindLocalCharacter(char) end
        end)
    end
end

-- ============================================================
-- AI HUD更新
-- ============================================================
local function UpdateAiHud()
    if not S.autoPlay then
        if AiHud.Visible then AiHud.Visible = false end
        return
    end
    AiHud.Visible = true
    AiHudState.Text = "状態: " .. R.ai.state
    local tgtName = "なし"
    if R.target then
        local ok, dn = pcall(function() return R.target.DisplayName end)
        if ok and dn then tgtName = dn end
    end
    AiHudTarget.Text = "目標: " .. tgtName
    AiHudKills.Text = string.format("K/D/A: %d/%d/%d", R.ai.kills, R.ai.deaths, R.ai.assists)
    AiHudReact.Text = string.format("反応: %d%% / 攻撃: %d%%", math.floor(S.aiReaction), math.floor(S.aiAggression))
end

-- ============================================================
-- 初期化
-- ============================================================
pcall(function() R.touchOnly = UserInputService.TouchEnabled end)
pcall(function()
    Conn(UserInputService.LastInputTypeChanged:Connect(function(t)
        if R.touchOnly and t ~= Enum.UserInputType.Touch then RestoreTouch() end
    end))
end)

AI_LearnInit()
pcall(BuildGui)
if S.silent then pcall(InstallHooks) end
pcall(FpsApply)
pcall(FpsCapApply)
pcall(function() if S.silent then pcall(LoadConfig, true) end end)

-- ============================================================
-- メインループ
-- ============================================================
Conn(RunService.RenderStepped:Connect(function(dt)
    if R.dead then return end
    R.tickId = (R.tickId or 0) + 1
    if dt and dt > 0 and dt < 0.25 then R.dtEma = R.dtEma * 0.95 + dt * 0.05 end

    -- FPS計測
    R.fpsAcc = (R.fpsAcc or 0) + 1
    R.fpsAt = R.fpsAt or os.clock()
    local now = os.clock()
    if now - R.fpsAt >= 0.5 then
        R.fpsNow = R.fpsAcc / (now - R.fpsAt)
        R.fpsAcc = 0
        R.fpsAt = now
    end

    -- キャラクタ状態
    local char = CharOf(LocalPlayer)
    if char ~= R.lastChar then
        R.lastChar = char
        if char then BindLocalCharacter(char) end
    end
    local hum = char and HumOf(char)
    R.charDead = not hum or hum.Health <= 0

    -- カメラ・照準
    R.camObj = Cam()
    R.aimPoint = AimPoint()

    -- クラス更新
    RefreshClasses()

    -- ターゲット選定
    SelectTarget()

    -- AI更新
    AI_Update(dt)

    -- スピンボット
    SpinStep(dt)

    -- トリガー
    TriggerStep()

    -- ESP（2フレームに1回）
    if R.espFrame % 2 == 0 then
        RefreshESP()
    end
    R.espFrame = R.espFrame + 1

    -- FOV円
    local c = R.camObj
    if c and S.showFov then
        local vp = c.ViewportSize
        local cx, cy = vp.X / 2, vp.Y / 2
        FovRing.Visible = true
        FovRing.Position = UDim2.new(0, cx, 0, cy)
        FovRing.Size = UDim2.new(0, S.fov * 2, 0, S.fov * 2)
        FovStroke.Transparency = 0.35
    else
        FovRing.Visible = false
    end

    -- ターゲット線
    if c and S.showLine and R.target and R.part then
        local sp, on = c:WorldToViewportPoint(R.part.Position)
        if on and sp.Z > 0 then
            local vp = c.ViewportSize
            LineF.Visible = true
            LineF.Position = UDim2.new(0, vp.X / 2, 0, vp.Y / 2)
            LineF.Size = UDim2.new(0, sp.X - vp.X / 2, 0, 1)
            LineF.Rotation = math.deg(math.atan2(sp.Y - vp.Y / 2, sp.X - vp.X / 2))
        else
            LineF.Visible = false
        end
    else
        LineF.Visible = false
    end

    -- ステータス・AI HUD
    if R.espFrame % 15 == 0 then
        UpdateStatus()
        UpdateAiHud()
    end
end))

-- ============================================================
-- アンロード時クリーンアップ
-- ============================================================
R.cleanup = function()
    for _, c in ipairs(R.conns) do pcall(function() c:Disconnect() end) end
    for _, o in pairs(R.espObjs) do ClearESP(o) end
    pcall(function() Overlay:Destroy() end)
    pcall(FpsRestoreAll)
    pcall(function()
        if typeof(setfpscap) == "function" and R.fpsCapPrev then setfpscap(R.fpsCapPrev) end
    end)
    R.dead = true
end

Notify("v25 AI MAX 起動完了")
