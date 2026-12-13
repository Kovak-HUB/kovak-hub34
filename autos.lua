-- Kovak HUB v19 - autos
-- Automatismos de golpe que reagem à SUA animação: DashClip, Hunter Surf, Lethal Dunk, M1 Catch, Upper Grasp.
-- Todos usam o Humanoid do seu personagem; nada foi testado dentro do Roblox.

local K = shared.Kovak
local S = {}
K.mods.autos = S

local CFG = K.CFG
local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local LP = Players.LocalPlayer

local DEFAULTS = {
    AU_DashClip = false, AU_ClipTime = 0.55,
    AU_Surf = false, AU_SurfDist = 50,
    AU_Dunk = false, AU_DunkUp = 70, AU_DunkDelay = 1,
    AU_M1Catch = false, AU_CatchRange = 8,
    AU_Grasp = false, AU_GraspRange = 28, AU_GraspUp = 5, AU_GraspTool = "Hunterzzzzz's Grasp",
}
for k, v in pairs(DEFAULTS) do if CFG[k] == nil then CFG[k] = v end end
pcall(K.loadConfig)

local conns = {}
local function bind(name, signal, fn)
    if conns[name] then conns[name]:Disconnect() end
    conns[name] = signal:Connect(fn)
end
local function unbind(name)
    if conns[name] then conns[name]:Disconnect() conns[name] = nil end
end

-- escuta animações do próprio personagem (reata ao respawn)
local function ownAnim(name, ids, fn)
    unbind(name) unbind(name .. "_c")
    local function hook(c)
        local h = c:WaitForChild("Humanoid", 5)
        if not h then return end
        bind(name, h.AnimationPlayed, function(track)
            local id = K.animIdOf(track)
            if id and ids[id] then fn(id, track) end
        end)
    end
    if LP.Character then task.spawn(hook, LP.Character) end
    bind(name .. "_c", LP.CharacterAdded, function(c) task.wait(0.5) hook(c) end)
end

local function nearest(range)
    local me = K.getRoot()
    if not me then return nil end
    local best, bd
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local r = p.Character:FindFirstChild("HumanoidRootPart")
            local h = p.Character:FindFirstChildOfClass("Humanoid")
            if r and h and h.Health > 0 then
                local d = (r.Position - me.Position).Magnitude
                if d <= range and (not bd or d < bd) then best, bd = r, d end
            end
        end
    end
    return best, bd
end

-- ===== DashClip: depois do dash especial, atravessa os personagens por alguns instantes =====
local clipOrig = setmetatable({}, {__mode = "k"})
local clipToken = 0
local function clipOn()
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then
            for _, d in ipairs(p.Character:GetDescendants()) do
                if d:IsA("BasePart") then
                    if clipOrig[d] == nil then clipOrig[d] = d.CanCollide end
                    d.CanCollide = false
                end
            end
        end
    end
end
local function clipOff()
    for part, was in pairs(clipOrig) do
        if part and part.Parent then pcall(function() part.CanCollide = was end) end
        clipOrig[part] = nil
    end
end
function S.setDashClip(on)
    CFG.AU_DashClip = on
    unbind("clip") unbind("clip_c") unbind("clip_hb")
    clipToken = clipToken + 1
    clipOff()
    if not on then return end
    ownAnim("clip", {["10479335397"] = true}, function()
        clipToken = clipToken + 1
        local t = clipToken
        bind("clip_hb", RS.Stepped, clipOn)
        task.delay(CFG.AU_ClipTime, function()
            if t ~= clipToken then return end
            unbind("clip_hb")
            clipOff()
        end)
    end)
end

-- ===== Hunter Surf: na animação do surf, espera um pouco e desliza para frente =====
local surfBusy = false
function S.setSurf(on)
    CFG.AU_Surf = on
    unbind("surf") unbind("surf_c")
    if not on then return end
    ownAnim("surf", {["12309835105"] = true}, function()
        if surfBusy then return end
        surfBusy = true
        task.delay(0.6, function()
            local r = K.getRoot()
            if r then
                local tw = game:GetService("TweenService"):Create(r, TweenInfo.new(0.78), {CFrame = r.CFrame + r.CFrame.LookVector * CFG.AU_SurfDist})
                tw:Play()
                tw.Completed:Wait()
            end
            task.wait(1.5)
            surfBusy = false
        end)
    end)
end

-- ===== Lethal Dunk: no golpe de queda do Lethal Whirlwind, sobe antes de cair =====
function S.setDunk(on)
    CFG.AU_Dunk = on
    unbind("dunk") unbind("dunk_c")
    if not on then return end
    ownAnim("dunk", {["12296113986"] = true}, function()
        task.delay(CFG.AU_DunkDelay, function()
            local r = K.getRoot()
            if r then r.CFrame = r.CFrame + Vector3.new(0, CFG.AU_DunkUp, 0) end
        end)
    end)
end

-- ===== M1 Catch: quando alguém entra na sua frente, bate sozinho uma vez =====
function S.setM1Catch(on)
    CFG.AU_M1Catch = on
    unbind("catch")
    if not on then return end
    local had, acc = false, 0
    bind("catch", RS.Heartbeat, function(dt)
        acc = acc + dt
        if acc < 0.05 then return end
        acc = 0
        local me = K.getRoot()
        if not me then return end
        local er, d = nearest(CFG.AU_CatchRange)
        local front = false
        if er then
            local dir = (er.Position - me.Position)
            front = dir.Magnitude > 0.1 and me.CFrame.LookVector:Dot(dir.Unit) > 0.5
        end
        if front and not had then
            had = true
            K.m1()
        elseif not front then
            had = false
        end
    end)
end

-- ===== Upper Grasp: ao dar o dash, vai para cima do alvo e usa a ferramenta de agarrar =====
local graspLast = 0
function S.setGrasp(on)
    CFG.AU_Grasp = on
    unbind("grasp") unbind("grasp_c")
    if not on then return end
    ownAnim("grasp", {["10480796021"] = true, ["10480793962"] = true, ["10491993682"] = true}, function()
        if tick() - graspLast < 1.2 then return end
        local er = nearest(CFG.AU_GraspRange)
        if not er then return end
        graspLast = tick()
        task.delay(0.08, function()
            local me = K.getRoot()
            if not me or not er.Parent then return end
            me.CFrame = CFrame.new(er.Position + Vector3.new(0, CFG.AU_GraspUp, 0))
            if not K.useTool(CFG.AU_GraspTool) then K.notify("Upper Grasp", "Ferramenta não encontrada: " .. CFG.AU_GraspTool, 3) end
        end)
    end)
end

S.FEATURES = {
    {"AU_DashClip", "DashClip (atravessar após o dash)", "DashClip (pass through after dash)", S.setDashClip, "Depois da animação do dash especial, ignora a colisão com personagens por alguns instantes."},
    {"AU_Surf", "Hunter Surf automático", "Auto Hunter Surf", S.setSurf, "Na animação do surf, espera 0,6 s e desliza para frente."},
    {"AU_Dunk", "Lethal Dunk automático", "Auto Lethal Dunk", S.setDunk, "Na animação do Lethal Whirlwind, sobe antes de cair."},
    {"AU_M1Catch", "M1 Catch", "M1 Catch", S.setM1Catch, "Quando alguém entra na sua frente, dá um M1 sozinho."},
    {"AU_Grasp", "Upper Grasp", "Upper Grasp", S.setGrasp, "Ao dar o dash, vai para cima do alvo mais próximo e usa a ferramenta de agarrar."},
}
S.SLIDERS = {
    {"AU_ClipTime", "DashClip: duração (s)", "DashClip: time (s)", 0.2, 1.5, 0.05},
    {"AU_SurfDist", "Surf: distância", "Surf: distance", 20, 100, 1},
    {"AU_DunkUp", "Dunk: altura", "Dunk: height", 20, 150, 1},
    {"AU_DunkDelay", "Dunk: espera (s)", "Dunk: delay (s)", 0.2, 2.5, 0.05},
    {"AU_CatchRange", "M1 Catch: alcance", "M1 Catch: range", 4, 20, 1},
    {"AU_GraspRange", "Grasp: alcance", "Grasp: range", 10, 60, 1},
    {"AU_GraspUp", "Grasp: altura sobre o alvo", "Grasp: height over target", 2, 12, 0.5},
}

function S.reapply()
    for _, f in ipairs(S.FEATURES) do if CFG[f[2]] then pcall(f[5], true) end end
end
function S.stopAll()
    for _, f in ipairs(S.FEATURES) do pcall(f[5], false) end
    for n in pairs(conns) do unbind(n) end
    clipOff()
end
