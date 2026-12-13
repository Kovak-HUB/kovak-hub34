-- Kovak HUB v19 - delta (assistente)
-- Assistente local da aba "Delta": responde por regras e pela busca de funções do hub, dá dicas,
-- mostra o estado da sessão e procura scripts na internet (só lista título e link, NUNCA executa nada).
-- Não usa IA externa: as respostas vêm de uma base de dicas e dos dados do próprio hub.

local K = shared.Kovak
local S = {}
K.mods.delta = S

local CFG = K.CFG
local HttpService = game:GetService("HttpService")
if CFG.DeltaOn == nil then CFG.DeltaOn = true end
pcall(K.loadConfig)

S.lastScripts = {}

local TIPS = {
    {{"404", "carrega", "load", "loader", "github"}, "Erro 404 no loader: o repositório precisa ser Kovak-HUB/kovak-hub, branch main, com TODOS os .lua na raiz (loader, utils, combat, movement, techs, techlib, troll, executor, sukuna, movesets, emotes, extras, power, shield, ultra, arena, swapset, autos, utech, arcade, delta, preview, ui). Se faltar um arquivo, o nome dele aparece na tela de erro."},
    {{"lag", "fps", "travando", "pesado"}, "Para lag: aba Hitbox e Farm > Anti-lag (nível 2 já ajuda muito; nível 3 deixa o mapa liso). Em Ultra também há 'Reduzir lag' e 'Remover efeitos de tela'."},
    {{"botao", "botões", "botoes", "mobile", "celular", "sumiu"}, "Se os botões do jogo sumirem: Início > Restaurar botões do jogo. No celular prefira o dash/M1 diretos (Tech Lib > Entrada direta) e os botões arrastáveis do hub."},
    {{"block", "bloq", "defesa", "defender"}, "Defesa: AutoBlock (Combate), Fugir de ult inimiga, Anti Death Counter e Travar no inimigo ao bloquear (Ultra). Calibre antes: o AutoBlock depende das animações de ataque aprendidas."},
    {{"tech", "combo", "gravar", "record"}, "Tech Lib > Criar minha tech: toque em Gravar, faça a sequência (ou use o painel de botões que aparece) e Parar. Dá para editar o programa na caixa e testar."},
    {{"hitbox", "hit box"}, "Hitbox: aba Hitbox e Farm. O botão HITBOX pega o mais próximo; 'Hitbox em todos' pega todo mundo. Depende do servidor aceitar o tamanho vindo do cliente, teste primeiro em um alvo."},
    {{"farm", "suiryu", "afk"}, "Hit Farm: fica numa plataforma alta com hitbox gigante batendo M1/skills, tenta a ult de tempos em tempos e mostra tempo e mortes. No celular, grave o slot Ult na Calibração ou digite o nome do golpe da ult."},
    {{"moveset", "gojo", "animacao", "animação"}, "Movesets: aba Movesets > Meu moveset. Instale o pacote Gojo ou crie regras (gatilho -> animação nova). Ligue o 'Modo aprender' para ver o ID de cada golpe. É visual, o dano continua o do golpe original."},
    {{"key", "chave", "senha"}, "A key é pedida ao abrir e fica salva em KovakHUB_Key.txt. Se estiver errada, apague esse arquivo e execute de novo. Suporte: " .. K.DISCORD_INVITE},
    {{"discord", "suporte"}, "Discord: " .. K.DISCORD_INVITE},
    {{"arcade", "combo", "panic", "orbital", "rastreador"}, "Aba Arcade: rastreador de skills inimigas (com aviso de ult), contador de combo, botão PANIC, botões de tech na tela para celular, Auto-GG, câmera orbital e HUD da sessão."},
    {{"dash", "m1", "shift"}, "Dash e M1 usam o remote do seu personagem direto (Tech Lib > Entrada direta). Se um golpe não sai, desligue e ligue de novo 'Entrada direta' e veja a Calibração."},
}

local function norm(s) return tostring(s or ""):lower() end

local function scriptSearch(q, cb)
    task.spawn(function()
        local url = "https://scriptblox.com/api/script/search?max=6&q=" .. HttpService:UrlEncode(q)
        local ok, res = pcall(function() return HttpService:JSONDecode(game:HttpGet(url)) end)
        local list = ok and type(res) == "table" and res.result and res.result.scripts
        if type(list) ~= "table" or #list == 0 then
            cb("Não achei scripts para '" .. q .. "' (ou a busca está fora do ar).")
            return
        end
        S.lastScripts = {}
        local lines = {"Achei estes (só links, não executo nada):"}
        for i, sc in ipairs(list) do
            local link = "https://scriptblox.com/script/" .. tostring(sc.slug or "")
            S.lastScripts[i] = link
            local gname = type(sc.game) == "table" and sc.game.name or "?"
            lines[#lines + 1] = i .. ") " .. tostring(sc.title or "?") .. "  [" .. tostring(gname) .. "]"
        end
        lines[#lines + 1] = "Diga 'copiar 1' para copiar o link. Confira o código antes de usar qualquer script de terceiros."
        cb(table.concat(lines, "\n"))
    end)
end

-- cb(texto) pode ser chamado depois (busca na web é assíncrona)
function S.ask(text, cb)
    if not CFG.DeltaOn then cb("Estou desligada. Ligue o toggle da aba para falar comigo.") return end
    local q = norm(text):gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then cb("Pode perguntar. Ex.: 'procure script tsb', 'como reduzir lag', 'buscar função hitbox'.") return end

    local n = q:match("^copiar%s+(%d+)")
    if n then
        local link = S.lastScripts[tonumber(n)]
        if not link then cb("Não tenho esse número. Faça uma busca de script primeiro.") return end
        cb(K.copyText(link) and ("Link copiado: " .. link) or ("Seu executor não tem clipboard. Link: " .. link))
        return
    end
    local sq = q:match("^procur%a*%s+script%s+(.+)") or q:match("^script%s+(.+)") or q:match("^buscar%s+script%s+(.+)")
    if sq then scriptSearch(sq, cb) return end

    local fq = q:match("^buscar%s+fun%S+%s+(.+)") or q:match("^achar%s+(.+)") or q:match("^onde%s+fica%s+(.+)") or q:match("^fun%S+%s+(.+)")
    if fq and K.uiSearch then
        local res = K.uiSearch(fq)
        if #res == 0 then cb("Não achei função com '" .. fq .. "'. Tente outra palavra.") return end
        local lines = {"Encontrei:"}
        for i = 1, math.min(#res, 8) do lines[#lines + 1] = "• " .. res[i].title .. (res[i].desc and (" - " .. res[i].desc) or "") end
        lines[#lines + 1] = "Use a aba Buscar para ligar direto."
        cb(table.concat(lines, "\n"))
        return
    end

    if q:find("diagn") or q:find("faltando") or q:find("modulo") or q:find("módulo") then
        local miss = K.failedModules or {}
        if #miss == 0 then cb("Todos os módulos carregaram.") else cb("Faltando ou com erro: " .. table.concat(miss, ", ") .. ". Suba esses arquivos no GitHub (Kovak-HUB/kovak-hub, branch main).") end
        return
    end
    if q:find("status") or q:find("como estou") or q:find("estado") then
        local ping = 0
        pcall(function() ping = math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()) end)
        cb("Classe " .. tostring(K.getUIClass()) .. " · " .. K.PLATFORM .. " · ping " .. ping .. "ms · " .. #game:GetService("Players"):GetPlayers() .. " jogadores no servidor.")
        return
    end

    for _, t in ipairs(TIPS) do
        for _, kw in ipairs(t[1]) do
            if q:find(kw, 1, true) then cb(t[2]) return end
        end
    end

    -- última chance: tenta achar como função do hub
    if K.uiSearch then
        local res = K.uiSearch(q)
        if #res > 0 then
            local lines = {"Não tenho uma dica pronta, mas isto do hub parece relacionado:"}
            for i = 1, math.min(#res, 6) do lines[#lines + 1] = "• " .. res[i].title end
            cb(table.concat(lines, "\n"))
            return
        end
    end
    cb("Não entendi. Posso: procurar scripts ('procure script X'), achar funções ('buscar função X'), dar dicas (lag, block, techs, hitbox, farm, moveset, 404) ou mostrar o status.")
end

function S.setOn(on) CFG.DeltaOn = on end
function S.stopAll() end
