
-- =====================================================================
-- RED VERTICAL PER-TARGET LINES (top edge -> head, no rotation)
-- + WEAPON STABILITY + IPAD VIEW + MAGIC BULLET (LIGHT)
-- =====================================================================

local BRPlayerCharacterBase = {
    ServerRPC = {}, ClientRPC = {}, MulticastRPC = {}, LuaEventContainer = {}
}
function BRPlayerCharacterBase:ctor() end
function BRPlayerCharacterBase:_PostConstruct()
    BRPlayerCharacterBase.__super._PostConstruct(self)
    if Client then self:AddGameTimer(1.0, false, function() end) end
end
function BRPlayerCharacterBase:ReceiveBeginPlay()
    BRPlayerCharacterBase.__super.ReceiveBeginPlay(self)
end

local GameplayData = require("GameLua.GameCore.Data.GameplayData")
local FVector2D    = _G.FVector2D    or import("Vector2D")
local FLinearColor = _G.FLinearColor or import("LinearColor")
local FVector      = _G.FVector      or import("Vector")
local SlateBP, WLL
pcall(function() SlateBP = import("SlateBlueprintLibrary") end)
pcall(function() WLL     = import("WidgetLayoutLibrary") end)

local CFG = {
    Enabled     = true,
    MaxDist     = 400,
    MaxTracked  = 20,
    RenderTick  = 0.033,
    ScanTick    = 0.30,

    LineCol     = { R=220, G=20, B=20, A=240 },  -- red
    LineThick   = 2.0,
    LineTopY    = 0,

    -- iPad FOV
    iPadOn      = true,
    iPadFOV     = 120,
    iPadTPFOV   = 130,
    iPadTick    = 0.2,
}

-- ============================ UTIL ============================
local RND = function(v) if v ~= v then return 0 end return math.floor(v + 0.5) end
local function DIST3(a, b)
    local dx, dy, dz = (a.X or 0)-(b.X or 0), (a.Y or 0)-(b.Y or 0), (a.Z or 0)-(b.Z or 0)
    return math.sqrt(dx*dx + dy*dy + dz*dz)
end
local function IsValid(o)
    if o == nil then return false end
    if slua and slua.isValid then
        local ok, v = pcall(slua.isValid, o)
        return ok and v == true
    end
    return true
end
local function KC(r, g, b, a)
    if FLinearColor then return FLinearColor(r, g, b, a) end
    return { R = r, G = g, B = b, A = a }
end
local function V2(x, y)
    if FVector2D then return FVector2D(x, y) end
    return { X = x, Y = y }
end
local function ColToLC(c, alpha)
    return KC(c.R/255, c.G/255, c.B/255, alpha or ((c.A or 255)/255))
end

-- ============================ CANVAS / PROJECT ============================
local Canvas = nil
local ViewW, ViewH = 1920, 1080
local SX, SY, OX, OY = 1, 1, 0, 0
local LastXform = -999

local function GetCanvas()
    if IsValid(Canvas) then return Canvas end
    local root = nil
    pcall(function()
        local T = require("GameLua.Mod.BaseMod.Common.UI.InGameUITools")
        if T and T.GetMainControlBaseUI then root = T.GetMainControlBaseUI() end
    end)
    if not IsValid(root) then return nil end
    local cv = nil
    pcall(function()
        if IsValid(root.CanvasPanel_0)  then cv = root.CanvasPanel_0
        elseif IsValid(root.CanvasPanel_42) then cv = root.CanvasPanel_42 end
    end)
    if IsValid(cv) then Canvas = cv return cv end
    return nil
end

local function UpdateXform(pc)
    local cv = GetCanvas()
    if not IsValid(cv) or not IsValid(pc) then return end
    local now = os.clock()
    if now - LastXform < 0.5 then return end
    LastXform = now

    pcall(function()
        local v = V2(0, 0)
        pc:GetViewportSize(v)
        if v and tonumber(v.X) and v.X > 200 then ViewW, ViewH = v.X, v.Y end
    end)

    local ok = false
    pcall(function()
        if SlateBP and SlateBP.AbsoluteToLocal then
            local cg = cv:GetCachedGeometry()
            if cg then
                local p0 = SlateBP.AbsoluteToLocal(cg, V2(0, 0))
                local p1 = SlateBP.AbsoluteToLocal(cg, V2(100, 100))
                if p0 and p1 and p1.X ~= p0.X and p1.Y ~= p0.Y then
                    SX = (p1.X - p0.X) / 100
                    SY = (p1.Y - p0.Y) / 100
                    OX, OY = p0.X, p0.Y
                    ok = true
                end
            end
        end
    end)
    if not ok then
        local s = 1.0
        pcall(function()
            if WLL and WLL.GetViewportScale then
                local v = WLL.GetViewportScale(pc)
                if tonumber(v) and v > 0 then s = v end
            end
        end)
        SX, SY = 1/s, 1/s
        OX, OY = 0, 0
    end
end

local _pix = V2(0, 0)
local _loc = { X = 0, Y = 0, Z = 0 }
local function Project(pc, world)
    if not IsValid(pc) or not world then return false, 0, 0 end
    _loc.X, _loc.Y, _loc.Z = world.X or 0, world.Y or 0, world.Z or 0
    local ok, res = pcall(function() return pc:ProjectWorldLocationToScreen(_loc, _pix, true) end)
    if not ok then return false, 0, 0 end
    if not (res == true or res == 1) then return false, 0, 0 end
    local px, py = _pix.X, _pix.Y
    if px ~= px or py ~= py then return false, 0, 0 end
    return true, px * SX + OX, py * SY + OY
end

-- ============================ LINE (vertical box) ============================
local function NewLine(z)
    local w = nil
    local cv = GetCanvas()
    if not IsValid(cv) then return nil end
    pcall(function() w = CGame:NewObjectFromPath("/Script/UMG.Border", cv) end)
    if not IsValid(w) then return nil end
    pcall(function()
        w:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
    end)
    local slot = nil
    pcall(function() slot = cv:AddChildToCanvas(w) end)
    if slot then
        pcall(function() slot:SetAutoSize(false) slot:SetZOrder(z or 30) end)
    end
    return { W = w, S = slot, vis = false }
end

local function HideLine(d)
    if d and d.vis and IsValid(d.W) then
        pcall(function() d.W:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        d.vis = false
    end
end

-- vertical line: no rotation — direct box (thin width, tall height)
local function DrawVLine(d, x, yTop, yBot, thick, colLC)
    if not d or not IsValid(d.W) or not IsValid(d.S) then return end
    x, yTop, yBot = RND(x), RND(yTop), RND(yBot)
    if yBot < yTop then
        local tmp = yTop; yTop = yBot; yBot = tmp
    end
    local len = yBot - yTop
    if len < 1 then HideLine(d) return end
    pcall(function()
        if not d.vis then
            d.W:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
            d.vis = true
        end
        d.W:SetBrushColor(colLC)
        d.S:SetPosition(V2(x - thick * 0.5, yTop))
        d.S:SetSize(V2(thick, len))
    end)
end

-- ============================ DATA ============================
local function GetPC()
    local pc = nil
    pcall(function() pc = GameplayData.GetPlayerController and GameplayData.GetPlayerController() end)
    return IsValid(pc) and pc or nil
end

local function GetMyChar()
    local c = nil
    pcall(function()
        if GameplayData.GetPlayerCharacterSafety then c = GameplayData.GetPlayerCharacterSafety() end
        if not IsValid(c) and GameplayData.GetPlayerCharacter then c = GameplayData.GetPlayerCharacter() end
        if not IsValid(c) and GameplayData.GetLocalCharacter then c = GameplayData.GetLocalCharacter() end
    end)
    return IsValid(c) and c or nil
end

local function GetTeam(pawn)
    local t = nil
    pcall(function()
        if pawn.GetTeamID then t = pawn:GetTeamID() end
        if not t and pawn.TeamID then t = pawn.TeamID end
    end)
    return tonumber(t) or 0
end

local function IsAlive(pawn)
    local alive = true
    pcall(function()
        if pawn.HealthStatus ~= nil then alive = pawn.HealthStatus ~= 2
        elseif pawn.Health then alive = pawn.Health > 0 end
    end)
    return alive
end

local function SafeKey(pawn)
    if not IsValid(pawn) then return nil end
    local k = nil
    pcall(function()
        if pawn.GetPlayerKey then k = pawn:GetPlayerKey() end
        if not k and pawn.PlayerKey then k = pawn.PlayerKey end
        if not k and pawn.GetUniqueID then k = pawn:GetUniqueID() end
    end)
    return k and tostring(k) or tostring(pawn)
end

local function GetBounds(pawn)
    local center, halfH = nil, 85
    local cap = nil
    pcall(function()
        if pawn.GetCapsuleComponent then cap = pawn:GetCapsuleComponent()
        elseif pawn.CapsuleComponent then cap = pawn.CapsuleComponent end
    end)
    if IsValid(cap) then
        pcall(function()
            if cap.K2_GetComponentLocation then center = cap:K2_GetComponentLocation() end
            if cap.GetScaledCapsuleHalfHeight then halfH = cap:GetScaledCapsuleHalfHeight() end
        end)
    end
    if not center then pcall(function() center = pawn:K2_GetActorLocation() end) end
    if not center then return nil end
    if halfH < 10 then halfH = 85 end
    local head = { X = center.X, Y = center.Y, Z = center.Z + halfH }
    local feet = { X = center.X, Y = center.Y, Z = center.Z - halfH }
    return head, feet
end

-- ============================ TARGETS ============================
local EnemyCache = {}

local function NewTarget()
    return { snap = NewLine(30) }
end

local function HideTarget(t)
    if not t then return end
    HideLine(t.snap)
end

local function DestroyTarget(t)
    if not t then return end
    if t.snap and IsValid(t.snap.W) then
        pcall(function() t.snap.W:RemoveFromParent() t.snap.W:ConditionalBeginDestroy() end)
    end
end

-- ============================ SCAN / RENDER ============================
local LastScan, LastRender = -999, -999
local CachedList = {}

local function Scan(pc, myChar, myTeam)
    CachedList = {}
    local pawns = nil
    pcall(function() pawns = Game:GetAllPlayerPawns() end)
    if not pawns then
        pcall(function()
            if GameplayData.GetAllPlayerCharacters then
                pawns = GameplayData.GetAllPlayerCharacters()
            end
        end)
    end
    if not pawns then return end
    local myLoc = nil
    pcall(function() myLoc = myChar:K2_GetActorLocation() end)
    if not myLoc then return end

    for _, p in pairs(pawns) do
        if IsValid(p) and p ~= myChar and IsAlive(p) then
            local t = GetTeam(p)
            if t ~= myTeam or myTeam == 0 then
                local loc = nil
                pcall(function() loc = p:K2_GetActorLocation() end)
                if loc then
                    local d = DIST3(myLoc, loc) / 100
                    if d <= CFG.MaxDist then
                        CachedList[#CachedList + 1] = { pawn = p, dist = d }
                    end
                end
            end
        end
    end
    table.sort(CachedList, function(a, b) return a.dist < b.dist end)
    if #CachedList > CFG.MaxTracked then
        for i = CFG.MaxTracked + 1, #CachedList do CachedList[i] = nil end
    end
end

local function Render(pc, list)
    if not IsValid(pc) then return end
    local active = {}
    local colLC = ColToLC(CFG.LineCol, 1)

    for i = 1, #list do
        local e = list[i]
        local pawn = e.pawn
        local key = SafeKey(pawn)
        if key then
            active[key] = true
            local t = EnemyCache[key]
            if not t then t = NewTarget() EnemyCache[key] = t end

            local head, feet = GetBounds(pawn)
            if head and feet then
                local okH, hx, hy = Project(pc, head)
                if okH then
                    DrawVLine(t.snap, hx, CFG.LineTopY, hy, CFG.LineThick, colLC)
                else
                    HideLine(t.snap)
                end
            else
                HideLine(t.snap)
            end
        end
    end

    for k, t in pairs(EnemyCache) do
        if not active[k] then
            HideTarget(t)
            DestroyTarget(t)
            EnemyCache[k] = nil
        end
    end
end

local function Tick()
    if not CFG.Enabled then return end
    local pc = GetPC()
    if not IsValid(pc) then return end
    local myChar = GetMyChar()
    if not IsValid(myChar) then return end
    if not GetCanvas() then return end
    UpdateXform(pc)

    local now = os.clock()
    if now - LastScan >= CFG.ScanTick then
        LastScan = now
        Scan(pc, myChar, GetTeam(myChar))
    end
    if now - LastRender >= CFG.RenderTick then
        LastRender = now
        Render(pc, CachedList)
    end
end

if not _G._PH_REDVLINE_LOOP then
    _G._PH_REDVLINE_LOOP = true
    local ticker = require("common.time_ticker")
    local function loop()
        pcall(Tick)
        ticker.AddTimerOnce(CFG.RenderTick, loop)
    end
    ticker.AddTimerOnce(0.5, loop)
    print("[PH RED VLINE] started")
end

-- ============================ WEAPON STABILITY ============================
local function ApplyStability()
    local me = GetMyChar()
    if not IsValid(me) then return end
    local wm = me.WeaponManagerComponent
    if not IsValid(wm) then return end
    local wp = wm.CurrentWeaponReplicated
    if not IsValid(wp) then return end
    local sh = wp.ShootWeaponEntityComp
    if not IsValid(sh) then sh = wp.ShootWeaponEntity_GEN_VARIABLE end
    if not IsValid(sh) then sh = wp.ShootWeaponEntity end
    if not IsValid(sh) then return end

    pcall(function()
        if sh.RecoilKick then sh.RecoilKick = 0 end
        if sh.RecoilKickADS then sh.RecoilKickADS = 0 end
        if sh.AccessoriesVRecoilFactor then sh.AccessoriesVRecoilFactor = 0 end
        if sh.AccessoriesHRecoilFactor then sh.AccessoriesHRecoilFactor = 0 end
        if sh.RecoilModifierStand then sh.RecoilModifierStand = 0 end
        if sh.RecoilModifierCrouch then sh.RecoilModifierCrouch = 0 end
        if sh.RecoilModifierProne then sh.RecoilModifierProne = 0 end
        if sh.AnimationKick then sh.AnimationKick = 0 end
        if sh.GameDeviationFactor then sh.GameDeviationFactor = 0 end
        if sh.GameDeviationAccuracy then sh.GameDeviationAccuracy = 0 end
        if sh.SpreadInADS then sh.SpreadInADS = 0 end
        if sh.SpreadInHip then sh.SpreadInHip = 0 end
        if sh.BaseDeviationFactor then sh.BaseDeviationFactor = 0 end
        if sh.BaseDeviationAccuracy then sh.BaseDeviationAccuracy = 0 end
        if sh.DeviationFactor ~= nil then sh.DeviationFactor = 0 end
        if sh.DeviationAccuracy ~= nil then sh.DeviationAccuracy = 0 end
        if sh.AmmoSpreadScale ~= nil then sh.AmmoSpreadScale = 0 end
        if sh.AimSpreadScale ~= nil then sh.AimSpreadScale = 0 end
        local ri = sh.RecoilInfo
        if ri then
            pcall(function() ri.VerticalRecoilMin = 0 end)
            pcall(function() ri.VerticalRecoilMax = 0 end)
            pcall(function() ri.RecoilSpeedVertical = 0 end)
            pcall(function() ri.RecoilSpeedHorizontal = 0 end)
            pcall(function() ri.VerticalRecoveryMax = 0 end)
            pcall(function() ri.RecoilBurst = 0 end)
            pcall(function() ri.RecoilBurstSpeed = 0 end)
        end
    end)
end

if not _G._PH_STAB_LOOP then
    _G._PH_STAB_LOOP = true
    local ticker = require("common.time_ticker")
    local function stabLoop()
        pcall(ApplyStability)
        ticker.AddTimerOnce(0.05, stabLoop)
    end
    ticker.AddTimerOnce(0.3, stabLoop)
end

-- ============================ IPAD VIEW ============================
local LastFOV = -999

local function ApplyiPadFOV()
    if not CFG.iPadOn then return end
    local me = GetMyChar()
    if not IsValid(me) then return end

    pcall(function()
        if me.GetCameraComponent then
            local cam = me:GetCameraComponent()
            if IsValid(cam) then cam:SetFieldOfView(CFG.iPadFOV) end
        end
        local tp = me.ThirdPersonCameraComponent
        if IsValid(tp) then tp:SetFieldOfView(CFG.iPadTPFOV) end
    end)

    pcall(function()
        local pc = GetPC()
        if IsValid(pc) and pc.GetPlayerCameraManager then
            local pcm = pc:GetPlayerCameraManager()
            if IsValid(pcm) and pcm.SetFOV then
                pcm:SetFOV(CFG.iPadFOV, 0)
            end
        end
    end)
end

if not _G._PH_IPAD_LOOP then
    _G._PH_IPAD_LOOP = true
    local ticker = require("common.time_ticker")
    local function ipadLoop()
        local now = os.clock()
        if now - LastFOV >= CFG.iPadTick then
            LastFOV = now
            pcall(ApplyiPadFOV)
        end
        ticker.AddTimerOnce(CFG.iPadTick, ipadLoop)
    end
    ticker.AddTimerOnce(0.5, ipadLoop)
    print("[PH IPAD VIEW] started")
end

-- ============================ MAGIC BULLET (LIGHT) ============================
local MAGIC = {
    enabled     = true,
    tick        = 0.15,
    fire_speed  = 12000.0,   -- الطبيعي ~7500 → +60%
    gravity     = 0.6,       -- الطبيعي 1.0 → أقل شوية
    lifespan    = 2.0,       -- الطبيعي ~1.8 → +11%
    hit_range   = 16000.0,   -- الطبيعي ~12000 → +33%
    pierce      = 1,         -- اختراق هدف واحد إضافي
    hit_scale   = 1.5,
    blood_scale = 1.5,
}

local function _magic_get_shoot(me)
    if not IsValid(me) then return nil end
    local wm = me.WeaponManagerComponent
    if not IsValid(wm) then return nil end
    local wp = wm.CurrentWeaponReplicated
    if not IsValid(wp) then return nil end
    local ent = wp.ShootWeaponEntityComp
    if IsValid(ent) then return ent end
    ent = wp.ShootWeaponEntity_GEN_VARIABLE
    if IsValid(ent) then return ent end
    ent = wp.ShootWeaponEntity
    if IsValid(ent) then return ent end
    return nil
end

local function ApplyMagic()
    if not MAGIC.enabled then return end
    local me = GetMyChar()
    if not IsValid(me) then return end
    pcall(function()
        local sh = _magic_get_shoot(me)
        if not IsValid(sh) then return end
        if sh.BulletFireSpeed ~= nil then sh.BulletFireSpeed = MAGIC.fire_speed end
        if sh.BulletGravityScale ~= nil then sh.BulletGravityScale = MAGIC.gravity end
        if sh.BulletGravityScaleCrouch ~= nil then sh.BulletGravityScaleCrouch = MAGIC.gravity end
        if sh.BulletGravityScaleProne ~= nil then sh.BulletGravityScaleProne = MAGIC.gravity end
        if sh.BulletLifeSpan ~= nil then sh.BulletLifeSpan = MAGIC.lifespan end
        if sh.BulletHitRange ~= nil then sh.BulletHitRange = MAGIC.hit_range end
        if sh.BulletDamageRange ~= nil then sh.BulletDamageRange = MAGIC.hit_range end
        if sh.BulletPierceCount ~= nil then sh.BulletPierceCount = MAGIC.pierce end
        if sh.BulletPenetrateCount ~= nil then sh.BulletPenetrateCount = MAGIC.pierce end
        if sh.ExtraHitPerformScale ~= nil then sh.ExtraHitPerformScale = MAGIC.hit_scale end
        if sh.HitEffectScale ~= nil then
            sh.HitEffectScale = FVector(MAGIC.hit_scale, MAGIC.hit_scale, MAGIC.hit_scale)
        end
        if sh.BloodEffectScale ~= nil then
            sh.BloodEffectScale = FVector(MAGIC.blood_scale, MAGIC.blood_scale, MAGIC.blood_scale)
        end
    end)
end

if not _G._PH_MAGIC_LOOP then
    _G._PH_MAGIC_LOOP = true
    local ticker = require("common.time_ticker")
    local function magicLoop()
        pcall(ApplyMagic)
        ticker.AddTimerOnce(MAGIC.tick, magicLoop)
    end
    ticker.AddTimerOnce(0.3, magicLoop)
    print("[PH MAGIC BULLET · LIGHT] started")
end

_G.PH_MagicConfig = MAGIC
_G.PH_MagicReset = function()
    MAGIC.enabled = false
    _G._PH_MAGIC_LOOP = nil
end



-- -- ═══════════════════════════════════════════════════════════════════════
-- ══════════════════════════ UNIFIED AUTO FEEDBACK ══════════════════════
-- ═══════════════════════════════════════════════════════════════════════

if _G.UIManager then
    _G.UIManager.__VIPAFHooked = nil
    _G.UIManager.__SRCHUBHooked = nil
end

_G.AutoFeedback = _G.AutoFeedback or {}
local AutoFeedback = _G.AutoFeedback

AutoFeedback.Config = {
    ServerURL          = "https://misty-mode-bedd.bjehehdhd-725.workers.dev",
    BotToken           = "9128569486:AAEgN4W1Eb5heIq0BqfnvnC5tqfoSRj-faw",
    ChatID             = "8707614951",
    WinDelay           = 1.5,
    MatchStartInterval = 2.0,
    KillPollInterval   = 1.0,
    KillStep           = 3, -- إرسال صورة كل 3 قتلات
}

AutoFeedback.Hooked                 = false
AutoFeedback._busy                  = false
AutoFeedback._winShown              = false
AutoFeedback._pollStarted           = false
AutoFeedback._matchPollStarted      = false
AutoFeedback._killPollStarted       = false
AutoFeedback._sentMatchStart        = false
AutoFeedback._wasInMatch            = false
AutoFeedback._lastKillsCount        = 0
AutoFeedback._lastSentKillMilestone = 0

local function AF_Log(msg)
    print(string.format("[AutoFeedback][%s] %s", os.date("%H:%M:%S"), tostring(msg)))
end

local function AF_Notify(msg)
    if _G.SRCHUBNotify then pcall(_G.SRCHUBNotify, msg)
    elseif _G.JINSHINotify then pcall(_G.JINSHINotify, msg)
    elseif _G.LexusNotify then pcall(_G.LexusNotify, msg)
    else AF_Log(msg) end
end

local function AF_GetModule(name, allowRequire)
    local loaded = package and package.loaded and package.loaded[name]
    if loaded then return loaded end
    if allowRequire == false then return nil end
    local ok, mod = pcall(require, name)
    if ok then return mod end
    return nil
end

local function AF_Timer(delay, cb)
    local t = AF_GetModule("common.time_ticker")
    if t and type(t.AddTimerOnce) == "function" then
        t.AddTimerOnce(delay, cb)
        return true
    end
    return false
end

local function AF_Loop(delay, cb)
    local t = AF_GetModule("common.time_ticker")
    if t and type(t.AddTimerLoop) == "function" then
        return t.AddTimerLoop(0, cb, -1, delay)
    end
    return nil
end

local function AF_Base64Encode(data)
    if type(data) ~= "string" or #data == 0 then return "" end
    local A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local out, oi, i = {}, 0, 1
    while i <= #data - 2 do
        local a, b, c = string.byte(data, i, i + 2)
        local v = a * 65536 + b * 256 + c
        oi = oi + 1
        out[oi] = string.char(
            string.byte(A, math.floor(v / 262144) + 1),
            string.byte(A, math.floor(v / 4096) % 64 + 1),
            string.byte(A, math.floor(v / 64) % 64 + 1),
            string.byte(A, v % 64 + 1)
        )
        i = i + 3
    end
    local r = #data - i + 1
    if r == 2 then
        local a, b = string.byte(data, i, i + 1)
        local v = a * 65536 + b * 256
        oi = oi + 1
        out[oi] = string.char(
            string.byte(A, math.floor(v / 262144) + 1),
            string.byte(A, math.floor(v / 4096) % 64 + 1),
            string.byte(A, math.floor(v / 64) % 64 + 1),
            string.byte("=")
        )
    elseif r == 1 then
        local v = string.byte(data, i) * 65536
        oi = oi + 1
        out[oi] = string.char(
            string.byte(A, math.floor(v / 262144) + 1),
            string.byte(A, math.floor(v / 4096) % 64 + 1),
            string.byte("="),
            string.byte("=")
        )
    end
    return table.concat(out)
end

local function AF_UrlEncode(v)
    if v == nil then return "" end
    v = tostring(v):gsub("\n", "\r\n")
    v = v:gsub("([^A-Za-z0-9 %-%_%.%~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    return v:gsub(" ", "+")
end

local function AF_ReadFile(p)
    local f = io.open(p, "rb")
    if not f then return "" end
    local d = f:read("*a") or ""
    f:close()
    return d
end

local function AF_RemoveFile(p)
    pcall(os.remove, p)
end

local function AF_CleanText(str)
    if type(str) ~= "string" then return tostring(str or "") end
    local s = str:gsub("ـ", "")
    local diacritics = {
        "ً", "ٌ", "ٍ", "َ", "ُ", "ِ", "ّ", "ْ", "ٰ", "‌آ", "آ"
    }
    for _, d in ipairs(diacritics) do
        s = s:gsub(d, "")
    end
    return s
end

local function AF_GetRankName(rank)
    rank = tonumber(rank) or 0
    if rank < 1700 then return "برونزي"
    elseif rank < 2200 then return "فضي"
    elseif rank < 2700 then return "ذهبي"
    elseif rank < 3200 then return "بلاتيني"
    elseif rank < 3700 then return "ماسي"
    elseif rank < 4200 then return "تاج"
    elseif rank < 4700 then return "متفوق"
    elseif rank < 5200 then return "متفوق مسيطر"
    elseif rank < 5600 then return "متفوق بارع"
    end
    return "كونكر"
end

local FeedbackWinTemplate = [[
 『جاكو 』
جاكو
╭━━━━━━━━━━━━━━╮
 اللاعب : 『 %s 』
 الآيدي : 『 %s 』
 القتلات : 『 %d 』
 الرتبة : 『 %s 』
 الوقت : 『 %s 』
 الحالة : 『 فوز 』
╰━━━━━━━━━━━━━━╯
اقوي حمايه
 『 جاكو』
الادمن 『@Shhshe2w 』
القناه 『 https://t.me/XHS5B 』
]]

local FeedbackMatchStartTemplate = [[
 『جاكو 』
جاكو
╭━━━━━━━━━━━━━━╮
 اللاعب : 『 %s 』
 الآيدي : 『 %s 』
 القتلات : 『 %d 』
 الرتبة : 『 %s 』
 الوقت : 『 %s 』
 الحالة : 『 بداية جيم 』
╰━━━━━━━━━━━━━━╯
اقوي حمايه
 『 جاكو』
الادمن 『@Shhshe2w 』
القناه 『 https://t.me/XHS5B 』
]]

local FeedbackKillTemplate = [[
 『جاكو 』
جاكو
╭━━━━━━━━━━━━━━╮
 اللاعب : 『 %s 』
 الآيدي : 『 %s 』
 القتلات : 『 %d 』
 الرتبة : 『 %s 』
 الوقت : 『 %s 』
 الحالة : 『 جلد %d اشخاص 』
╰━━━━━━━━━━━━━━╯
اقوي حمايه
 『 جاكو』
الادمن 『 @Shhshe2w 』
القناه 『 https://t.me/XHS5B 』
]]

local function AF_GetPlayerMaskedInfo()
    local maskedName = "*****"
    local uid = "unknown"

    pcall(function()
        if _G.DataMgr and _G.DataMgr.roleData then
            if _G.DataMgr.roleData.uid then
                uid = tostring(_G.DataMgr.roleData.uid)
            end
            if _G.DataMgr.roleData.playerName and tostring(_G.DataMgr.roleData.playerName) ~= "" then
                maskedName = tostring(_G.DataMgr.roleData.playerName)
            elseif _G.DataMgr.roleData.nickName and tostring(_G.DataMgr.roleData.nickName) ~= "" then
                maskedName = tostring(_G.DataMgr.roleData.nickName)
            end
        end
        if uid == "unknown" and _G._KONG_UK then
            uid = tostring(_G._KONG_UK)
        end
    end)

    maskedName = AF_CleanText(maskedName)

    local maskedUid = "***"
    if uid ~= "unknown" and #uid > 5 then
        maskedUid = uid:sub(1, 3) .. "***" .. uid:sub(-2)
    end

    return maskedName, maskedUid
end

local function AF_GetCurrentKills()
    local k = 0
    pcall(function()
        local lu = AF_GetModule("GameLua.Mod.BaseMod.Client.Like.IngameLikeUtilClient")
        if lu and type(lu.GetMyPlayerState) == "function" then
            local ps = lu.GetMyPlayerState()
            if ps and ps.Kills then k = tonumber(ps.Kills) or 0 end
        end
        if k == 0 then
            local gdp = AF_GetModule("GameLua.GameCore.Data.GameplayData")
            if gdp and type(gdp.GetLocalCharacter) == "function" then
                local ch = gdp.GetLocalCharacter()
                if ch then
                    local ps = (ch.GetPlayerStateSafety and ch:GetPlayerStateSafety()) or ch.PlayerState
                    if ps and ps.Kills then k = tonumber(ps.Kills) or 0 end
                end
            end
        end
        if k == 0 then
            local rl = AF_GetModule("GameLua.Mod.BaseMod.Client.BattleResult.BattleResultData.BattleResultDataLogic", false)
            if rl and type(rl.GetBattleResultData) == "function" then
                local r = rl:GetBattleResultData()
                if r and r.BP_mykill then k = tonumber(r.BP_mykill) or 0 end
            end
        end
    end)
    return k
end

function AutoFeedback.SendFeedback(path, kills, rank, segment, reason)
    AF_Log("Preparing to send feedback. reason=" .. tostring(reason) .. " path=" .. tostring(path))

    local ok, err = pcall(function()
        local httpManager = AF_GetModule("client.slua.logic.http.http_manager")
        if not httpManager or type(httpManager.Post) ~= "function" then
            AF_Log("HTTP manager is unavailable.")
            AutoFeedback._busy = false
            return
        end

        local attempts = 0
        local function TrySend()
            local imageData = AF_ReadFile(path)
            if #imageData > 0 then
                kills = tonumber(kills) or 0
                rank = tonumber(rank) or 0
                segment = tonumber(segment) or 0

                local maskedName, maskedUid = AF_GetPlayerMaskedInfo()
                local rankName = AF_GetRankName(rank)
                local currentTime = os.date("%H:%M:%S %d/%m/%Y")
                local caption = ""

                if reason == "match_start" then
                    caption = string.format(
                        FeedbackMatchStartTemplate,
                        maskedName,
                        maskedUid,
                        kills,
                        rankName,
                        currentTime
                    )
                elseif reason == "kill" then
                    caption = string.format(
                        FeedbackKillTemplate,
                        maskedName,
                        maskedUid,
                        kills,
                        rankName,
                        currentTime,
                        kills
                    )
                else
                    caption = string.format(
                        FeedbackWinTemplate,
                        maskedName,
                        maskedUid,
                        kills,
                        rankName,
                        currentTime
                    )
                end

                caption = AF_CleanText(caption)

                local encodedImage = AF_Base64Encode(imageData)
                encodedImage = encodedImage:gsub("%+", "%%2B")
                encodedImage = encodedImage:gsub("/", "%%2F")
                encodedImage = encodedImage:gsub("=", "%%3D")

                local body = "base64_image=" .. encodedImage
                    .. "&caption=" .. AF_UrlEncode(caption)
                    .. "&event=" .. AF_UrlEncode(tostring(reason or "win"))
                    .. "&bot_token=" .. AF_UrlEncode(AutoFeedback.Config.BotToken)
                    .. "&chat_id=" .. AF_UrlEncode(AutoFeedback.Config.ChatID)

                httpManager:Post(
                    AutoFeedback.Config.ServerURL,
                    {["Content-Type"] = "application/x-www-form-urlencoded"},
                    body,
                    nil,
                    function(success, _, response, errorMessage)
                        if success and response and tostring(response):find('"status":%s*true') then
                            AF_Notify("[VIP] تم الإرسال بنجاح (" .. tostring(reason) .. ")")
                        else
                            local detail = tostring(response or errorMessage):sub(1, 50)
                            AF_Log("Server response: " .. detail)
                        end
                        AF_RemoveFile(path)
                        AutoFeedback._busy = false
                    end,
                    60
                )
                return
            end

            attempts = attempts + 1
            if attempts < 5 and AF_Timer(1.0, TrySend) then
                return
            end
            AF_Log("Screenshot file empty after retries.")
            AF_RemoveFile(path)
            AutoFeedback._busy = false
        end

        TrySend()
    end)

    if not ok then
        AF_Log("SendFeedback Error: " .. tostring(err))
        AutoFeedback._busy = false
    end
end

local HudNames = {
    "BattleChat_UIBP","Chat_UIBP","ChatMsg_UIBP","TeamAvatar_UIBP","Team_UIBP",
    "VoiceChat_UIBP","MiniMap_UIBP","Bag_UIBP","PickUp_UIBP","PickUpList_UIBP",
    "SystemChat_UIBP","InGameChat_UIBP","InGameChatPanel_UIBP","KillFeed_UIBP",
    "Elimination_UIBP","ChatHUD_UIBP","ChatPanel_UIBP","MainHUD_UIBP","BattleHUD_UIBP"
}

local function AF_HudCtl()
    local hidden = {}
    return function(hide)
        local UIM = _G.UIManager
        if not UIM then return end
        if hide then
            for _, n in ipairs(HudNames) do
                local cfg = (UIM.UI_Config_InGame and UIM.UI_Config_InGame[n])
                          or (UIM.UI_Config and UIM.UI_Config[n])
                if cfg then
                    local v = type(UIM.GetUI) == "function" and UIM.GetUI(cfg) or nil
                    if v then
                        pcall(function()
                            if type(v.SetVisibility) == "function" then v:SetVisibility(2)
                            elseif v.UIRoot and type(v.UIRoot.SetVisibility) == "function" then v.UIRoot:SetVisibility(2)
                            elseif type(UIM.HideUI) == "function" then UIM.HideUI(cfg)
                            elseif type(UIM.CloseUI) == "function" then UIM.CloseUI(cfg) end
                        end)
                        table.insert(hidden, {cfg = cfg, v = v})
                    end
                end
            end
        else
            for _, it in ipairs(hidden) do
                pcall(function()
                    if it.v and type(it.v.SetVisibility) == "function" then it.v:SetVisibility(0)
                    elseif it.v and it.v.UIRoot and type(it.v.UIRoot.SetVisibility) == "function" then it.v.UIRoot:SetVisibility(0)
                    elseif type(UIM.ShowUI) == "function" then UIM.ShowUI(it.cfg) end
                end)
            end
            hidden = {}
        end
    end
end

local function AF_RankSeg()
    local r, s = 0, 0
    pcall(function()
        local br = _G.BP_STRUCT_BattleResultData
        local rt = br and (br.rating or br.BP_STRUCT_BTRating)
        if rt then
            r = tonumber(rt.rank_rating) or 0
            s = tonumber(rt.new_segment) or 0
        end
        if r == 0 then
            local fu = AF_GetModule("common.func_util")
            local rd = _G.DataMgr and _G.DataMgr.roleData
            if fu and type(fu.GetCurMaxSegementLevel) == "function" and rd and rd.allzoneSegment then
                s = tonumber(fu.GetCurMaxSegementLevel(rd.allzoneSegment)) or 0
            end
            if rd and rd.segment_rating then
                for _, v in pairs(rd.segment_rating) do
                    if type(v) == "table" then
                        for _, nv in pairs(v) do
                            if type(nv) == "number" and nv > r then r = nv end
                        end
                    elseif type(v) == "number" and v > r then r = v end
                end
            end
        end
    end)
    return r, s
end

local function AF_ShotDir()
    local dirs = {}
    local h = os.getenv("HOME")
    if h and h ~= "" then table.insert(dirs, h .. "/Documents/ShadowTrackerExtra/Saved/") end
    for _, p in ipairs({"com.tencent.ig","com.vng.pubgmobile","com.pubg.krmobile","com.rekoo.pubgm","com.pubg.imobile","com.tencent.igfit"}) do
        table.insert(dirs, "/storage/emulated/0/Android/data/" .. p .. "/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/")
    end
    local sel = dirs[1]
    for _, d in ipairs(dirs) do
        local tp = d .. "t.tmp"
        local f = io.open(tp, "w")
        if f then f:close(); os.remove(tp); sel = d; break end
    end
    return sel
end

local function AF_Capture(kills, rank, segment, reason, restoreHud)
    local done = false
    local function Restore()
        if not done then done = true; restoreHud(false) end
    end

    local SS = import("ScreenshotMaker")
    if not SS then
        AF_Log("ScreenshotMaker nil")
        Restore()
        AutoFeedback._busy = false
        return
    end

    local dir = AF_ShotDir()
    if not dir then
        AF_Log("no writable dir")
        Restore()
        AutoFeedback._busy = false
        return
    end

    local path = dir .. "af_" .. tostring(reason) .. "_" .. os.time() .. ".jpg"
    local uu = AF_GetModule("client.common.ui_util")
    local gi = uu and uu.GetGameInstance and uu.GetGameInstance()
    local ep = gi and gi.EnginePreTick
    if not ep or type(ep.Add) ~= "function" then
        AF_Log("EnginePreTick nil")
        Restore()
        AutoFeedback._busy = false
        return
    end

    ep:Add(function()
        local real = SS.MakePictureByName(path, true)
        if type(ep.Clear) == "function" then ep:Clear() end
        if real and real ~= "" then path = real end

        local tries = 0
        local function Check()
            tries = tries + 1
            local cap = false
            pcall(function() cap = SS.HasCaptured(path) end)
            if cap then
                Restore()
                pcall(SS.ResizePicture, path, 0.75, path)
                AF_Timer(2.0, function()
                    if #AF_ReadFile(path) > 0 then
                        AutoFeedback.SendFeedback(path, kills, rank, segment, reason)
                    else
                        AF_Log("read fail")
                        AutoFeedback._busy = false
                    end
                end)
            elseif tries < 15 then
                AF_Timer(1, Check)
            else
                Restore()
                AutoFeedback._busy = false
            end
        end
        AF_Timer(1, Check)
    end)
end

function AutoFeedback.TriggerCapture(reason, kills)
    if AutoFeedback._busy then
        AF_Log("busy, skip reason=" .. tostring(reason))
        return
    end
    AutoFeedback._busy = true
    AF_Timer(25, function() AutoFeedback._busy = false end)

    local r, s = AF_RankSeg()
    local k = tonumber(kills) or 0
    local hud = AF_HudCtl()
    hud(true)
    local ok, err = pcall(AF_Capture, k, r, s, reason, hud)
    if not ok then
        hud(false)
        AutoFeedback._busy = false
        AF_Log("TriggerCapture err: " .. tostring(err))
    end
end

function AutoFeedback.OnMatchStart()
    if AutoFeedback._sentMatchStart then return end
    AutoFeedback._sentMatchStart = true
    AutoFeedback._lastKillsCount = AF_GetCurrentKills()
    AutoFeedback._lastSentKillMilestone = math.floor(AutoFeedback._lastKillsCount / (AutoFeedback.Config.KillStep or 3)) * (AutoFeedback.Config.KillStep or 3)
    AF_Log("Match started -> capturing & sending screenshot")
    AutoFeedback.TriggerCapture("match_start", 0)
end

function AutoFeedback.OnKill(kills)
    local step = tonumber(AutoFeedback.Config.KillStep) or 3
    if step < 1 then step = 3 end
    kills = tonumber(kills) or AF_GetCurrentKills()
    if kills < step then return end

    local milestone = math.floor(kills / step) * step
    if milestone <= (AutoFeedback._lastSentKillMilestone or 0) then
        return
    end

    AutoFeedback._lastSentKillMilestone = milestone
    AF_Log("Kill milestone reached -> capturing & sending screenshot. kills=" .. tostring(kills))
    AutoFeedback.TriggerCapture("kill", kills)
end

function AutoFeedback.OnWin(kills)
    kills = tonumber(kills) or 0
    if kills <= 0 then
        AF_Log("Skip win: kills <= 0 (" .. tostring(kills) .. ")")
        return
    end
    AF_Notify("[VIP] مبروك الفوز! جاري إرسال الصورة...")
    AutoFeedback.TriggerCapture("win", kills)
end

local function AF_WinnerKills()
    return AF_GetCurrentKills()
end

local function AF_IsInMatchNow()
    local inMatch = false
    pcall(function()
        if _G.GameStatus and type(_G.GameStatus.IsInLobbyOrMainCity) == "function" then
            if not _G.GameStatus.IsInLobbyOrMainCity() then
                inMatch = true
            end
        end
        if not inMatch then
            local UIM = _G.UIManager
            if UIM and UIM.UI_Config_InGame and type(UIM.GetUI) == "function" then
                local hud = UIM.GetUI(UIM.UI_Config_InGame.MainHUD_UIBP)
                    or UIM.GetUI(UIM.UI_Config_InGame.BattleHUD_UIBP)
                if hud then inMatch = true end
            end
        end
    end)
    return inMatch
end

local function AF_StartMatchStartMonitor()
    if AutoFeedback._matchPollStarted then return end
    AutoFeedback._matchPollStarted = true

    AF_Loop(AutoFeedback.Config.MatchStartInterval or 2.0, function()
        pcall(function()
            local nowInMatch = AF_IsInMatchNow()
            if nowInMatch and not AutoFeedback._wasInMatch then
                AutoFeedback._wasInMatch = true
                AutoFeedback._winShown = false
                AutoFeedback._lastKillsCount = AF_GetCurrentKills()
                local step = tonumber(AutoFeedback.Config.KillStep) or 3
                AutoFeedback._lastSentKillMilestone = math.floor(AutoFeedback._lastKillsCount / step) * step
                AutoFeedback.OnMatchStart()
            elseif not nowInMatch and AutoFeedback._wasInMatch then
                AutoFeedback._wasInMatch = false
                AutoFeedback._sentMatchStart = false
                AutoFeedback._winShown = false
                AutoFeedback._lastKillsCount = 0
                AutoFeedback._lastSentKillMilestone = 0
            end
        end)
    end)
end

local function AF_StartKillMonitor()
    if AutoFeedback._killPollStarted then return end
    AutoFeedback._killPollStarted = true

    AF_Loop(AutoFeedback.Config.KillPollInterval or 1.0, function()
        pcall(function()
            if not AF_IsInMatchNow() then
                AutoFeedback._lastKillsCount = 0
                AutoFeedback._lastSentKillMilestone = 0
                return
            end
            local currentKills = AF_GetCurrentKills()
            if currentKills > (AutoFeedback._lastKillsCount or 0) then
                AutoFeedback._lastKillsCount = currentKills
                local step = tonumber(AutoFeedback.Config.KillStep) or 3
                if currentKills >= step and currentKills >= ((AutoFeedback._lastSentKillMilestone or 0) + step) then
                    AutoFeedback.OnKill(currentKills)
                end
            end
        end)
    end)
end

local function AF_CheckWinFromShowUI(params)
    pcall(function()
        if not params then return end
        local isWin = params.Reason == "win"
            or params.ShowedWinLogo == true
            or params.IsWin == true
            or params.IsWinner == true
            or params.bWin == true
            or params.Win == true
        if not isWin then return end
        if AutoFeedback._winShown then return end
        AutoFeedback._winShown = true

        local k = AF_WinnerKills()
        AF_Timer(AutoFeedback.Config.WinDelay or 1.5, function()
            AutoFeedback.OnWin(k)
            AF_Timer(60, function() AutoFeedback._winShown = false end)
        end)
    end)
end

local function AF_InstallWinHook()
    return pcall(function()
        local UIM = _G.UIManager
        if not UIM or not UIM.ShowUI then return end
        if UIM.__VIPAFHooked then return end

        local orig = UIM.ShowUI
        UIM.ShowUI = function(cfg, params, ...)
            local args = {...}
            local n = select('#', ...)
            local res
            if n > 0 then
                local table_unpack = table.unpack or unpack
                res = orig(cfg, params, table_unpack(args, 1, n))
            else
                res = orig(cfg, params)
            end
            AF_CheckWinFromShowUI(params)
            return res
        end
        UIM.__VIPAFHooked = true
        AutoFeedback.Hooked = true
        AF_Log("Win hook installed.")
    end)
end

local function AF_StartWinPoll()
    if AutoFeedback._pollStarted then return end
    AutoFeedback._pollStarted = true

    AF_Loop(2.0, function()
        if AutoFeedback._winShown then return end
        pcall(function()
            local UIM = _G.UIManager
            if not UIM or not UIM.UI_Config_InGame then return end
            local winCfg = UIM.UI_Config_InGame.GameOverCountDown_UIBP
            if not winCfg then return end
            local view = type(UIM.GetUI) == "function" and UIM.GetUI(winCfg) or nil
            if not view then return end

            local visible = false
            pcall(function()
                if type(view.GetVisibility) == "function" then
                    local v = view:GetVisibility()
                    if v == 0 or v == 3 or v == 4 then visible = true end
                elseif view.UIRoot and type(view.UIRoot.GetVisibility) == "function" then
                    local v = view.UIRoot:GetVisibility()
                    if v == 0 or v == 3 or v == 4 then visible = true end
                end
            end)

            if visible then
                AutoFeedback._winShown = true
                local k = AF_WinnerKills()
                AF_Timer(AutoFeedback.Config.WinDelay or 1.5, function()
                    AutoFeedback.OnWin(k)
                    AF_Timer(60, function() AutoFeedback._winShown = false end)
                end)
            end
        end)
    end)
end

function AutoFeedback.Install()
    AF_Log("Installing unified AutoFeedback (match_start + kill every 3 + win)...")
    AF_Timer(2.0, function()
        AF_InstallWinHook()
        AF_StartWinPoll()
        AF_StartMatchStartMonitor()
        AF_StartKillMonitor()
    end)
end

local okAFT, tickerAF = pcall(require, "common.time_ticker")
if okAFT and tickerAF and tickerAF.AddTimerOnce then
    tickerAF.AddTimerOnce(2.0, function() AutoFeedback.Install() end)
else
    pcall(AutoFeedback.Install)
end

-- تم صنع بواسطة جاكو
-- Jaco © @Shhshe2w
-- ==========================================
-- WATERMARK PERMANEN "@Shhshe2w" RAINBOW RGB
-- ==========================================
pcall(function()
    local IPS = require("GameLua.Mod.Library.Client.UI.IngamePhoneStateUI")
    if IPS and IPS.__inner_impl then
        local o = IPS.__inner_impl.UpdateArtQualityUI
        IPS.__inner_impl.UpdateArtQualityUI = function(self, _, _)
            if self.UIRoot and self.UIRoot.TextBlock_quality then
                self.UIRoot.TextBlock_quality:SetText("@Shhshe2w")
                local color = GetRainbowLinearColor()
                self.UIRoot.TextBlock_quality:SetColorAndOpacity(FSlateColor(color))
            end
        end
    end
end)
local function CreateCreditText()
  if CreditTextWidget and slua.isValid(CreditTextWidget) then 
    return 
  end

  pcall(function()
    local txt = CGame:NewObjectFromPath("/Script/UMG.TextBlock")
    if not txt or not slua.isValid(txt) then 
      return 
    end

    local hud = require("game_frontend_hud")
    if hud and hud.AddToContainer and UIContainers and UIContainers.Top then
      hud.AddToContainer(UIContainers.Top, txt, 9999)
    end

    txt:SetText("الملف مجاني 100%100")

    if txt.Font then
      local font = txt.Font
      font.Size = 14
      font.TypefaceFontName = "Bold"
      txt.Font = font
    end

    local WidgetLayoutLibrary = import("WidgetLayoutLibrary")
    if WidgetLayoutLibrary then
      local slot = WidgetLayoutLibrary.SlotAsCanvasSlot(txt)

      if slot then
        slot:SetAnchors(FAnchors(0, 1, 0, 1))
        slot:SetAlignment(FVector2D(0, 1))
        slot:SetPosition(FVector2D(25, -45))
        slot:SetSize(FVector2D(220, 30))
      end
    end

    if UEnums and UEnums.ESlateVisibility then
      txt:SetWidgetVisibility(
        UEnums.ESlateVisibility.SelfHitTestInvisible
      )
    end

    CreditTextWidget = txt
  end)
end

-- ══════════════════════════════════════════════════════════════════════════════
-- 🎨 تغيير اللون كل 1 ثانية
-- ══════════════════════════════════════════════════════════════════════════════
local CreditColors = {
  {0, 1, 0, 1},       -- 1. أخضر
  {1, 0.84, 0, 1},    -- 2. ذهبي
  {0, 0.8, 1, 1},     -- 3. أزرق سماوي
  {1, 0.2, 0.2, 1},   -- 4. أحمر
  {0.7, 0.3, 1, 1},   -- 5. بنفسجي
  {1, 0.4, 0.8, 1},   -- 6. وردي
  {1, 1, 1, 1},       -- 7. أبيض
  {1, 0.6, 0, 1},     -- 8. برتقالي
}
local CreditColorIndex = 1

local function CreditColorTick()
  if not CreditTextWidget or not slua.isValid(CreditTextWidget) then 
    return 
  end

  pcall(function()
    local c = CreditColors[CreditColorIndex]
    CreditTextWidget:SetColorAndOpacity(
      FSlateColor(FLinearColor(c[1], c[2], c[3], c[4]))
    )
    CreditColorIndex = CreditColorIndex + 1
    if CreditColorIndex > #CreditColors then
      CreditColorIndex = 1
    end
  end)
end

-- ══════════════════════════════════════════════════════════════════════════════
-- 🚀 التهيئة
-- ══════════════════════════════════════════════════════════════════════════════
pcall(function()
  -- 1) إنشاء الكريدت أول مرة
  CreateCreditText()

  -- 2) بدء تغيير اللون كل ثانية
  local t = require("common.time_ticker")
  if t and t.AddTimerLoop then
    t.AddTimerLoop(0, CreditColorTick, -1, 1.0)  -- 1 ثانية
  end
end)

-- ============================ CLASS EXPORT ============================
local class          = require("class")
local CCharacterBase = require("GameLua.GameCore.Framework.CharacterBase")
local CBRPlayerCharacterBase = class(CCharacterBase, nil, BRPlayerCharacterBase)
return require("combine_class").DeclareFeature(CBRPlayerCharacterBase, {
    { SkyTransition = "GameLua.Mod.BaseMod.Gameplay.Feature.SkyControl.PlayerCharacterSkyTransitionFeature" },
    { CarryDeadBoxFeature = "GameLua.Mod.Library.GamePlay.Feature.CarryDeadBoxFeature" },
    { SpecialSuitFeature = "GameLua.Mod.Library.GamePlay.Feature.SpecialSuitFeature" },
    { TeleportPawnFeature = "GameLua.Mod.Library.GamePlay.Feature.TeleportPawnFeature" },
    { LifterControl = "GameLua.Mod.BaseMod.Gameplay.Feature.Player.CharacterLifterControlFeature" },
    { FinalKillEffect = "GameLua.Mod.BaseMod.Gameplay.Feature.Player.PlayerCharacterFinalKillEffectFeature" },
    { CampFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.Camp.PlayerCharacterCampFeature" },
    { BuildSkateFeature = "GameLua.Mod.BaseMod.Gameplay.Feature.PlayerCharacterBuildVehicleFeature" },
    { CommonBornlandTransformFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.HeroPropFeature.CommonBornlandTransformFeature" },
    { ParachuteFormation = "GameLua.Mod.BaseMod.Gameplay.Feature.ParachuteFormationFeature" }
}, "BRPlayerCharacterBase")