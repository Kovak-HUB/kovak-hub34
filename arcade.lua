-- Kovak HUB v19 - arcade
-- Extras de leitura de luta e conforto: rastreador de skills inimigas (com aviso de ULT), contador de combo,
-- botões de tech na tela (celular), botão PANIC, auto-GG, câmera orbital e HUD da sessão.
-- Tudo é cliente e só observa/usa o que o seu personagem já pode fazer. Não testado no Roblox.

local K = shared.Kovak
local S = {}
K.mods.arcade = S

local CFG = K.CFG
local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local WS = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local LP = Players.LocalPlayer

local DEFAULTS = {
    AR_Track = false, AR_TrackRange = 90, AR_UltAlert = true,
    AR_Combo = false,
    AR_TechBtns = "", AR_Panic = false, AR_PanicTime = 8,
    AR_GG = false, AR_GGText = "gg",
    AR_Orbit = false, AR_OrbitDist = 14, AR_OrbitSpeed = 1.2, AR_OrbitHeight = 6,
    AR_HUD = false,
    AR_AntiFling = false, AR_FlingMax = 350,
    AR_AntiVoid = false, AR_VoidY = -150,
}
for k, v in pairs(DEFAULTS) do if CFG[k] == nil then CFG[k] = v end end
pcall(K.loadConfig)

local conns = {}
local function bind(n, sig, fn)
    if conns[n] then conns[n]:Disconnect() end
    conns[n] = sig:Connect(fn)
end
local function unbind(n) if conns[n] then conns[n]:Disconnect() conns[n] = nil end end

local hudGui
local function ensureHud()
    if hudGui and hudGui.Parent then return hudGui end
    hudGui = Instance.new("ScreenGui")
    hudGui.Name = "KovakArcadeHUD"
    hudGui.ResetOnSpawn = false
    hudGui.DisplayOrder = 22
    hudGui.Parent = K.getGuiParent()
    return hudGui
end
local function root() return K.getRoot() end

-- ===================== Rastreador de skills inimigas =====================
local ULT = {["12447707844"] = true, ["12342141464"] = true, ["12772543293"] = true}
local DC = {["11343250001"] = true}
local seen = {}      -- [player] = {list = {{id=, t=}}, conn=}
local tagGui = {}    -- [player] = BillboardGui
local lastAlert = 0

local function tagFor(id)
    if ULT[id] then return "ULT" end
    if DC[id] then return "DC" end
    if K.UPPERCUT_ANIMS[id] then return "UPPER" end
    for w in tostring(CFG.A_UltIds or ""):gmatch("%d+") do if w == id then return "ULT" end end
    return "…" .. id:sub(-4)
end

local function hookPlayer(p)
    if p == LP then return end
    local function hookChar(c)
        local h = c:WaitForChild("Humanoid", 5)
        if not h then return end
        seen[p] = seen[p] or {list = {}}
        if seen[p].conn then seen[p].conn:Disconnect() end
        seen[p].conn = h.AnimationPlayed:Connect(function(track)
            local okLoop, looped = pcall(function() return track.Looped end)
            local okLen, len = pcall(function() return track.Length end)
            if not okLoop or looped or not okLen or len < 0.6 then return end
            if track.Priority.Value < 2 then return end
            local id = K.animIdOf(track)
            if not id then return end
            local list = seen[p].list
            table.insert(list, 1, {id = id, t = tick()})
            while #list > 6 do table.remove(list) end
            if ULT[id] and CFG.AR_UltAlert and tick() - lastAlert > 3 then
                local r, er = root(), c:FindFirstChild("HumanoidRootPart")
                if r and er and (r.Position - er.Position).Magnitude < 120 then
                    lastAlert = tick()
                    K.notify("ULT!", p.DisplayName .. " usou ultimate", 3)
                end
            end
        end)
    end
    if p.Character then task.spawn(hookChar, p.Character) end
    p.CharacterAdded:Connect(function(c) task.wait(0.4) hookChar(c) end)
end

local function drawTags()
    local me = root()
    for p, d in pairs(seen) do
        local c = p.Character
        local head = c and c:FindFirstChild("Head")
        local er = c and c:FindFirstChild("HumanoidRootPart")
        local show = me and head and er and (er.Position - me.Position).Magnitude <= CFG.AR_TrackRange and #d.list > 0
        local g = tagGui[p]
        if not show then
            if g then g.Enabled = false end
        else
            if not g or not g.Parent then
                g = Instance.new("BillboardGui")
                g.Size = UDim2.fromOffset(150, 80)
                g.StudsOffset = Vector3.new(0, 4.2, 0)
                g.AlwaysOnTop = true
                local l = Instance.new("TextLabel")
                l.Name = "L"
                l.Size = UDim2.fromScale(1, 1)
                l.BackgroundTransparency = 1
                l.Font = Enum.Font.GothamBold
                l.TextSize = 12
                l.TextColor3 = Color3.new(1, 1, 1)
                l.TextStrokeTransparency = 0.3
                l.TextYAlignment = Enum.TextYAlignment.Bottom
                l.Parent = g
                tagGui[p] = g
            end
            g.Adornee = head
            g.Parent = head
            g.Enabled = true
            local lines = {}
            for i = 1, math.min(4, #d.list) do
                lines[#lines + 1] = string.format("%s  %.1fs", tagFor(d.list[i].id), tick() - d.list[i].t)
            end
            g.L.Text = table.concat(lines, "\n")
        end
    end
end

function S.setTrack(on)
    CFG.AR_Track = on
    unbind("track") unbind("track_a")
    for p, g in pairs(tagGui) do pcall(function() g:Destroy() end) tagGui[p] = nil end
    if not on then
        for p, d in pairs(seen) do if d.conn then d.conn:Disconnect() end seen[p] = nil end
        return
    end
    for _, p in ipairs(Players:GetPlayers()) do hookPlayer(p) end
    bind("track_a", Players.PlayerAdded, hookPlayer)
    local acc = 0
    bind("track", RS.Heartbeat, function(dt)
        acc = acc + dt
        if acc < 0.2 then return end
        acc = 0
        drawTags()
    end)
end

-- ===================== Contador de combo =====================
local comboLbl
local combo = {n = 0, dmg = 0, last = 0, best = 0}
local hpCache = {}
function S.setCombo(on)
    CFG.AR_Combo = on
    unbind("combo")
    if comboLbl then comboLbl:Destroy() comboLbl = nil end
    hpCache = {}
    if not on then return end
    comboLbl = Instance.new("TextLabel")
    comboLbl.Size = UDim2.fromOffset(260, 40)
    comboLbl.Position = UDim2.new(0.5, -130, 0, 70)
    comboLbl.BackgroundTransparency = 1
    comboLbl.Font = Enum.Font.GothamBlack
    comboLbl.TextSize = 26
    comboLbl.TextColor3 = Color3.fromRGB(255, 205, 70)
    comboLbl.TextStrokeTransparency = 0.2
    comboLbl.Text = ""
    comboLbl.Parent = ensureHud()
    local acc = 0
    bind("combo", RS.Heartbeat, function(dt)
        acc = acc + dt
        if acc < 0.08 then return end
        acc = 0
        local me = root()
        if not me then return end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP and p.Character then
                local h = p.Character:FindFirstChildOfClass("Humanoid")
                local er = p.Character:FindFirstChild("HumanoidRootPart")
                if h and er and (er.Position - me.Position).Magnitude < 18 then
                    local prev = hpCache[h]
                    if prev and h.Health < prev - 0.5 then
                        combo.n = combo.n + 1
                        combo.dmg = combo.dmg + (prev - h.Health)
                        combo.last = tick()
                        combo.best = math.max(combo.best, combo.n)
                    end
                    hpCache[h] = h.Health
                end
            end
        end
        if combo.n > 0 and tick() - combo.last > 2.2 then combo.n, combo.dmg = 0, 0 end
        comboLbl.Text = combo.n > 0 and string.format("x%d  ·  %d dmg", combo.n, math.floor(combo.dmg)) or ""
    end)
end
function S.comboBest() return combo.best end

-- ===================== Botões de tech na tela =====================
local function techList()
    local ok, t = pcall(function() return HttpService:JSONDecode(CFG.AR_TechBtns) end)
    return (ok and type(t) == "table") and t or {}
end
local function saveTechList(l)
    local ok, js = pcall(function() return HttpService:JSONEncode(l) end)
    if ok then CFG.AR_TechBtns = js pcall(K.saveConfig) end
end
local function buildTechBtn(name, i)
    local ar = K.mods.arena
    local tl = K.mods.techlib
    if not ar or not ar.mkBtn or not tl then return end
    local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
    ar.mkBtn("KovakTB_" .. name, name, UDim2.new(0, 10 + col * 86, 0.28 + row * 0.11, 0), 80, 52, function()
        pcall(tl.run, name)
    end)
end
function S.rebuildTechBtns()
    local g = K.getGuiParent():FindFirstChild("KovakArenaHUD")
    if g then
        for _, c in ipairs(g:GetChildren()) do
            if c.Name:sub(1, 9) == "KovakTB_" then c:Destroy() end
        end
    end
    for i, n in ipairs(techList()) do buildTechBtn(n, i) end
end
function S.addTechBtn(name)
    local l = techList()
    for _, n in ipairs(l) do if n == name then return false end end
    l[#l + 1] = name
    saveTechList(l)
    S.rebuildTechBtns()
    return true
end
function S.removeTechBtn(name)
    local l = techList()
    for i, n in ipairs(l) do
        if n == name then table.remove(l, i) saveTechList(l) S.rebuildTechBtns() return true end
    end
    return false
end
function S.listTechBtns() return techList() end

-- ===================== PANIC =====================
local panicBusy = false
function S.panic()
    if panicBusy then return end
    panicBusy = true
    local r = root()
    local home = r and r.CFrame
    pcall(function() if K.stopEverything then K.stopEverything() end end)
    pcall(K.block, false)
    local plat
    if r then
        plat = Instance.new("Part")
        plat.Anchored, plat.Size, plat.Transparency = true, Vector3.new(40, 2, 40), 0.6
        plat.Position = r.Position + Vector3.new(0, 400, 0)
        plat.Parent = WS
        r.CFrame = CFrame.new(plat.Position + Vector3.new(0, 4, 0))
    end
    K.notify("PANIC", "Tudo parado; voltando em " .. CFG.AR_PanicTime .. "s.", 3)
    task.delay(CFG.AR_PanicTime, function()
        local nr = root()
        if nr and home then nr.CFrame = home end
        if plat then plat:Destroy() end
        pcall(K.restoreTouchUI)
        panicBusy = false
    end)
end
function S.setPanic(on)
    CFG.AR_Panic = on
    local g = K.getGuiParent():FindFirstChild("KovakArenaHUD")
    local old = g and g:FindFirstChild("KovakPanicBtn")
    if old then old:Destroy() end
    if not on then return end
    local ar = K.mods.arena
    if ar and ar.mkBtn then
        local b = ar.mkBtn("KovakPanicBtn", "PANIC", UDim2.new(1, -100, 0.5, 80), 82, 50, function() S.panic() end)
        b.BackgroundColor3 = Color3.fromRGB(120, 24, 40)
    end
end

-- ===================== Auto-GG =====================
local function sendChat(text)
    pcall(function()
        local TCS = game:GetService("TextChatService")
        local ch = TCS:FindFirstChild("TextChannels") and TCS.TextChannels:FindFirstChild("RBXGeneral")
        if ch then ch:SendAsync(text) return end
        local ev = game:GetService("ReplicatedStorage"):FindFirstChild("DefaultChatSystemChatEvents")
        ev = ev and ev:FindFirstChild("SayMessageRequest")
        if ev then ev:FireServer(text, "All") end
    end)
end
function S.setGG(on)
    CFG.AR_GG = on
    unbind("gg")
    if not on then return end
    local ls = LP:FindFirstChild("leaderstats")
    local val
    if ls then
        for _, v in ipairs(ls:GetChildren()) do
            if v:IsA("ValueBase") and v.Name:lower():find("kill") then val = v break end
        end
    end
    if not val then K.notify("Auto-GG", "Não achei contador de kills no leaderstats.", 4) return end
    local last, lastSend = val.Value, 0
    bind("gg", val.Changed, function(v)
        if type(v) == "number" and v > last and tick() - lastSend > 3 then
            lastSend = tick()
            task.delay(0.6, function() sendChat(CFG.AR_GGText ~= "" and CFG.AR_GGText or "gg") end)
        end
        last = v
    end)
end

-- ===================== Câmera orbital =====================
function S.setOrbit(on)
    CFG.AR_Orbit = on
    unbind("orbit")
    local cam = WS.CurrentCamera
    if not on then
        if cam and cam.CameraType == Enum.CameraType.Scriptable then cam.CameraType = Enum.CameraType.Custom end
        pcall(K.restoreTouchUI)
        return
    end
    local ang = 0
    bind("orbit", RS.RenderStepped, function(dt)
        local c = WS.CurrentCamera
        local e = K.closestEnemy(120)
        if not c or not e or not e.root then
            if c and c.CameraType == Enum.CameraType.Scriptable then c.CameraType = Enum.CameraType.Custom end
            return
        end
        ang = ang + dt * CFG.AR_OrbitSpeed
        local p = e.root.Position
        local pos = p + Vector3.new(math.cos(ang) * CFG.AR_OrbitDist, CFG.AR_OrbitHeight, math.sin(ang) * CFG.AR_OrbitDist)
        c.CameraType = Enum.CameraType.Scriptable
        c.CFrame = CFrame.lookAt(pos, p + Vector3.new(0, 1.5, 0))
    end)
end

-- ===================== HUD da sessão =====================
local sessGui
function S.setHUD(on)
    CFG.AR_HUD = on
    unbind("sess")
    if sessGui then sessGui:Destroy() sessGui = nil end
    if not on then return end
    local box = Instance.new("Frame")
    box.Size = UDim2.fromOffset(170, 96)
    box.Position = UDim2.new(1, -184, 0, 120)
    box.BackgroundColor3 = Color3.fromRGB(16, 12, 28)
    box.BackgroundTransparency = 0.15
    box.Active = true
    box.Draggable = true
    box.Parent = ensureHud()
    local cr = Instance.new("UICorner") cr.CornerRadius = UDim.new(0, 10) cr.Parent = box
    local lb = Instance.new("TextLabel")
    lb.Size = UDim2.new(1, -12, 1, -8)
    lb.Position = UDim2.fromOffset(6, 4)
    lb.BackgroundTransparency = 1
    lb.Font = Enum.Font.GothamBold
    lb.TextSize = 12
    lb.TextXAlignment = Enum.TextXAlignment.Left
    lb.TextYAlignment = Enum.TextYAlignment.Top
    lb.TextColor3 = Color3.fromRGB(235, 232, 255)
    lb.Parent = box
    sessGui = box
    local t0, frames, fps, acc = os.clock(), 0, 0, 0
    local kills0
    local deaths = 0
    local function ksrc()
        local ls = LP:FindFirstChild("leaderstats")
        if ls then
            for _, v in ipairs(ls:GetChildren()) do
                if v:IsA("ValueBase") and v.Name:lower():find("kill") then return v end
            end
        end
    end
    local kv = ksrc()
    kills0 = kv and kv.Value
    local function hookDeath(c)
        local h = c:WaitForChild("Humanoid", 5)
        if h then h.Died:Connect(function() deaths = deaths + 1 end) end
    end
    if LP.Character then task.spawn(hookDeath, LP.Character) end
    bind("sess_c", LP.CharacterAdded, hookDeath)
    bind("sess", RS.Heartbeat, function(dt)
        frames = frames + 1
        acc = acc + dt
        if acc < 0.5 then return end
        fps = math.floor(frames / acc + 0.5)
        frames, acc = 0, 0
        local ping = 0
        pcall(function() ping = math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()) end)
        local up = math.floor(os.clock() - t0)
        kv = kv or ksrc()
        local k = (kv and kills0) and (kv.Value - kills0) or 0
        lb.Text = string.format("FPS %d · Ping %dms\nTempo %02d:%02d\nKills %d · Mortes %d\nCombo máx x%d", fps, ping, math.floor(up / 60), up % 60, k, deaths, combo.best)
    end)
end

-- ===================== Anti-fling =====================
function S.setAntiFling(on)
    CFG.AR_AntiFling = on
    unbind("afl")
    if not on then return end
    bind("afl", RS.Heartbeat, function()
        local r = root()
        if not r then return end
        if r.AssemblyLinearVelocity.Magnitude > CFG.AR_FlingMax then
            r.AssemblyLinearVelocity = Vector3.zero
            r.AssemblyAngularVelocity = Vector3.zero
        elseif r.AssemblyAngularVelocity.Magnitude > 120 then
            r.AssemblyAngularVelocity = Vector3.zero
        end
    end)
end

-- ===================== Anti-void =====================
local safePos
function S.setAntiVoid(on)
    CFG.AR_AntiVoid = on
    unbind("avd")
    pcall(function() WS.FallenPartsDestroyHeight = on and -5e4 or -500 end)
    if not on then return end
    local acc = 0
    bind("avd", RS.Heartbeat, function(dt)
        acc = acc + dt
        if acc < 0.3 then return end
        acc = 0
        local r = root()
        local c = LP.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if not r or not h then return end
        if r.Position.Y < CFG.AR_VoidY then
            if safePos then
                r.AssemblyLinearVelocity = Vector3.zero
                r.CFrame = CFrame.new(safePos)
            end
        elseif h.FloorMaterial ~= Enum.Material.Air and r.Position.Y > CFG.AR_VoidY + 60 then
            safePos = r.Position + Vector3.new(0, 3, 0)
        end
    end)
end

-- ===================== Registro para a UI =====================
S.FEATURES = {
    {"AR_Track", "Rastreador de skills inimigas", "Enemy skill tracker", S.setTrack, "Mostra sobre a cabeça de cada inimigo as últimas skills (ULT, DC, UPPER ou fim do ID) e há quanto tempo; avisa quando alguém usa ult."},
    {"AR_Combo", "Contador de combo e dano", "Combo and damage counter", S.setCombo, "Conta cada vez que a vida de um inimigo perto cai e soma o dano; zera após 2 s sem acertar."},
    {"AR_Panic", "Botão PANIC", "PANIC button", S.setPanic, "Para tudo, sobe numa plataforma alta por alguns segundos e volta."},
    {"AR_GG", "Auto-GG ao matar", "Auto-GG on kill", S.setGG, "Manda uma mensagem no chat quando seu contador de kills sobe."},
    {"AR_Orbit", "Câmera orbital no inimigo", "Orbit camera on enemy", S.setOrbit, "Câmera cinematográfica girando em volta do inimigo mais próximo. Desligue para voltar."},
    {"AR_AntiFling", "Anti-fling", "Anti-fling", S.setAntiFling, "Zera a velocidade se alguém tentar te arremessar (acima do limite do slider)."},
    {"AR_AntiVoid", "Anti-void", "Anti-void", S.setAntiVoid, "Se você cair abaixo da altura do slider, volta para o último chão seguro."},
    {"AR_HUD", "HUD da sessão", "Session HUD", S.setHUD, "FPS, ping, tempo, kills, mortes e maior combo."},
}
S.SLIDERS = {
    {"AR_TrackRange", "Rastreador: alcance", "Tracker: range", 20, 300, 5},
    {"AR_PanicTime", "PANIC: segundos fora", "PANIC: seconds away", 3, 30, 1},
    {"AR_OrbitDist", "Órbita: distância", "Orbit: distance", 6, 40, 1},
    {"AR_OrbitSpeed", "Órbita: velocidade", "Orbit: speed", 0.2, 4, 0.1},
    {"AR_FlingMax", "Anti-fling: velocidade máxima", "Anti-fling: max speed", 150, 1000, 10},
    {"AR_VoidY", "Anti-void: altura do vazio", "Anti-void: void height", -500, 50, 10},
    {"AR_OrbitHeight", "Órbita: altura", "Orbit: height", 0, 20, 0.5},
}

function S.reapply()
    for _, f in ipairs(S.FEATURES) do
        if CFG[f[1]] then pcall(f[4], true) end
    end
    task.delay(1, function() pcall(S.rebuildTechBtns) end)
end
function S.stopAll()
    for _, f in ipairs(S.FEATURES) do pcall(f[4], false) end
    for n in pairs(conns) do unbind(n) end
end
