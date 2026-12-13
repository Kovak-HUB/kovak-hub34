-- Kovak HUB v19 - utech (techs de uppercut / lethal / twisted, motor parametrizado)
-- Todas seguem a mesma ideia: sua animação de gatilho toca -> espera -> dash -> pulo (velocidade Y) -> câmera
-- gira/segue o alvo -> opcionalmente cola no inimigo. Cada tech é uma combinação desses passos com tempos editáveis.
-- Nada foi testado dentro do Roblox; os tempos iniciais vêm de testes de outros jogadores e podem precisar de ajuste.

local K = shared.Kovak
local S = {}
K.mods.utech = S

local CFG = K.CFG
local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local WS = game:GetService("Workspace")
local LP = Players.LocalPlayer

local LETHAL_ANIM = "12296113986"
local M4_ANIM = "13294471966"

S.PRESETS = {
    meow = {label = "Meow (grudar no alvo)", en = "Meow (stick to target)", trig = "upper", start = 0.3, dash = true, attach = 1, attachDur = 0.3},
    meow2 = {label = "Meow v2 (grudar por cima)", en = "Meow v2 (stick above)", trig = "upper", start = 0.3, dash = true, attach = 3, attachDur = 0.3},
    king = {label = "King (pula e vira a câmera)", en = "King (jump and flip cam)", trig = "upper", start = 0.3, dash = true, jump = 50, flip = 0.2},
    oreo = {label = "Oreo (pulo + câmera segue)", en = "Oreo (jump + cam follow)", trig = "upper", start = 0.3, dash = true, jump = 54, camAfter = 0.5, camSpeed = 1, camDur = 0.2},
    kakyo = {label = "Kakyo (pulo + câmera rápida)", en = "Kakyo (jump + fast cam)", trig = "upper", start = 0.3, dash = false, jump = 40, camAfter = 0, camSpeed = 4, camDur = 0.3},
    kitty = {label = "Kitty (pulo cedo + flip)", en = "Kitty (early jump + flip)", trig = "upper", start = 0.3, jumpAt = 0.1, dash = true, jump = 60, flip = 0, camAfter = 0.1, camSpeed = 1, camDur = 0.2},
    boomy = {label = "Boomy (lethal: dash, flip e pulo)", en = "Boomy (lethal: dash, flip, jump)", trig = "lethal", start = 1.7, dash = true, jump = 65, flip = 0, camAfter = 0.1, camSpeed = 3, camDur = 0.3},
    lee = {label = "Lee (twisted: câmera gira)", en = "Lee (twisted: cam turns)", trig = "m4", start = 0.2, dash = true, turn = -90, turnWait = 0.2, turn2 = 115, turn2Wait = 0.05},
}
S.ORDER = {"meow", "meow2", "king", "oreo", "kakyo", "kitty", "boomy", "lee"}
S.FIELDS = {"start", "jumpAt", "jump", "flip", "camAfter", "camSpeed", "camDur", "attach", "attachDur", "turn", "turnWait", "turn2", "turn2Wait"}

local DEFAULTS = {UT_Data = "", UT_Range = 10}
for _, k in ipairs(S.ORDER) do DEFAULTS["UT_" .. k] = false end
for k, v in pairs(DEFAULTS) do if CFG[k] == nil then CFG[k] = v end end
pcall(K.loadConfig)

-- valores editados pelo usuário (sobrepõem os modelos)
local over = {}
do
    local ok, t = pcall(function() return HttpService:JSONDecode(CFG.UT_Data) end)
    if ok and type(t) == "table" then over = t end
end
local function P(key, field)
    local o = over[key]
    if o and o[field] ~= nil then return o[field] end
    return S.PRESETS[key][field]
end
function S.get(key, field) return P(key, field) end
function S.set(key, field, v)
    if not S.PRESETS[key] then return false end
    over[key] = over[key] or {}
    over[key][field] = tonumber(v)
    local ok, js = pcall(function() return HttpService:JSONEncode(over) end)
    if ok then CFG.UT_Data = js pcall(K.saveConfig) end
    return true
end
function S.describe(key)
    local t = {}
    for _, f in ipairs(S.FIELDS) do
        local v = P(key, f)
        if v ~= nil and type(v) ~= "boolean" then t[#t + 1] = f .. "=" .. tostring(v) end
    end
    return table.concat(t, ", ")
end

-- ===================== passos =====================
local function root() return K.getRoot() end

local function jump(h)
    local r = root()
    if r then
        local v = r.AssemblyLinearVelocity
        r.AssemblyLinearVelocity = Vector3.new(v.X, h, v.Z)
    end
end

local function flipCam()
    local cam = WS.CurrentCamera
    if not cam then return end
    local cf = cam.CFrame
    local l = cf.LookVector
    cam.CFrame = CFrame.new(cf.Position, cf.Position + Vector3.new(-l.X, l.Y, -l.Z))
end

local function camFollow(targetRoot, speed, dur)
    local cam = WS.CurrentCamera
    if not cam or not targetRoot then return end
    local part = targetRoot.Parent and targetRoot.Parent:FindFirstChild("Right Arm") or targetRoot
    local t0 = tick()
    local c
    c = RS.RenderStepped:Connect(function()
        if not part or not part.Parent or tick() - t0 >= dur then c:Disconnect() return end
        local cf = cam.CFrame
        local d = Vector3.new(part.Position.X - cf.Position.X, 0, part.Position.Z - cf.Position.Z)
        if d.Magnitude < 0.01 then return end
        d = d.Unit
        local ty = math.atan2(d.Z, d.X)
        local cy = math.atan2(cf.LookVector.Z, cf.LookVector.X)
        local diff = math.atan2(math.sin(ty - cy), math.cos(ty - cy)) -- menor caminho
        local ny = cy + diff * math.min(1, speed)
        local pitch = math.asin(math.clamp(cf.LookVector.Y, -1, 1))
        cam.CFrame = CFrame.new(cf.Position, cf.Position + Vector3.new(math.cos(ny) * math.cos(pitch), math.sin(pitch), math.sin(ny) * math.cos(pitch)))
    end)
end

local function attach(targetRoot, up, dur)
    local t0 = tick()
    local c
    c = RS.Heartbeat:Connect(function()
        local r = root()
        if not r or not targetRoot or not targetRoot.Parent or tick() - t0 >= dur then c:Disconnect() return end
        r.CFrame = CFrame.new(targetRoot.Position + Vector3.new(0, up, 0)) * CFrame.Angles(math.rad(90), 0, 0)
    end)
end

local lastRun = 0
local function run(key)
    if tick() - lastRun < 1.2 then return end
    local e = K.closestEnemy(CFG.UT_Range or 10)
    if not e or not e.root then return end
    lastRun = tick()
    local er = e.root
    local function after(t, fn) task.delay(math.max(0, t), fn) end
    local start = P(key, "start") or 0
    if P(key, "jumpAt") then after(P(key, "jumpAt"), function() jump(P(key, "jump") or 50) end) end
    after(start, function()
        if P(key, "dash") then K.dash("fwd") end
        if P(key, "jump") and not P(key, "jumpAt") then jump(P(key, "jump")) end
        if P(key, "flip") ~= nil then
            after(P(key, "flip"), flipCam)
        end
        if P(key, "camSpeed") then
            after(P(key, "camAfter") or 0, function() camFollow(er, P(key, "camSpeed"), P(key, "camDur") or 0.2) end)
        end
        if P(key, "attach") then attach(er, P(key, "attach"), P(key, "attachDur") or 0.3) end
        if P(key, "turn") then
            task.spawn(function()
                task.wait(P(key, "turnWait") or 0.2)
                local cam = WS.CurrentCamera
                if not cam then return end
                cam.CFrame = cam.CFrame * CFrame.Angles(0, math.rad(P(key, "turn")), 0)
                task.wait(P(key, "turn2Wait") or 0.05)
                cam.CFrame = cam.CFrame * CFrame.Angles(0, math.rad(P(key, "turn2") or 0), 0)
            end)
        end
    end)
end

-- ===================== gatilhos =====================
local conns = {}
local function unbind(n) if conns[n] then conns[n]:Disconnect() conns[n] = nil end end

local function anyOn()
    for _, k in ipairs(S.ORDER) do if CFG["UT_" .. k] then return true end end
    return false
end

local function hook(c)
    local h = c:WaitForChild("Humanoid", 5)
    if not h then return end
    unbind("anim")
    conns.anim = h.AnimationPlayed:Connect(function(track)
        local id = K.animIdOf(track)
        if not id then return end
        local kind
        if K.UPPERCUT_ANIMS[id] then kind = "upper"
        elseif id == LETHAL_ANIM then kind = "lethal"
        elseif id == M4_ANIM then kind = "m4" end
        if not kind then return end
        for _, k in ipairs(S.ORDER) do
            if CFG["UT_" .. k] and S.PRESETS[k].trig == kind then
                task.spawn(run, k)
                break -- uma tech por golpe, a primeira ligada
            end
        end
    end)
end

local function refresh()
    unbind("anim") unbind("char")
    if not anyOn() then return end
    if LP.Character then task.spawn(hook, LP.Character) end
    conns.char = LP.CharacterAdded:Connect(function(c) task.wait(0.5) hook(c) end)
end

S.FEATURES = {}
for _, k in ipairs(S.ORDER) do
    local p = S.PRESETS[k]
    S.FEATURES[#S.FEATURES + 1] = {"UT_" .. k, p.label, p.en, function(on) CFG["UT_" .. k] = on refresh() end,
        "Gatilho: " .. (p.trig == "upper" and "uppercut calibrado" or (p.trig == "lethal" and "Lethal Whirlwind" or "Twisted/M4")) .. ". Tempos editáveis abaixo."}
end

function S.reapply() refresh() end
function S.stopAll()
    for _, k in ipairs(S.ORDER) do CFG["UT_" .. k] = false end
    refresh()
end
