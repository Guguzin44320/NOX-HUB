-- NOX HUB 1.1.1 | readable, offline bundle
-- Edit NOX_OPTIONS below before running. No loadstring or remote loader.
local NOX_OPTIONS = {}
local factories, cache, loading = {}, {}, {}
local function requireModule(name)
    if cache[name] ~= nil then return cache[name] end
    assert(factories[name], "Unknown module: " .. name)
    assert(not loading[name], "Cyclic module: " .. name)
    loading[name] = true
    local value = factories[name]()
    loading[name] = nil
    cache[name] = value
    return value
end
factories["App"] = function()
local Scope = requireModule("core/Scope")
local Config = requireModule("core/Config")
local Diagnostics = requireModule("core/Diagnostics")
local Campaign = requireModule("game/Campaign")
local Citizens = requireModule("game/Citizens")
local Library = requireModule("ui/Library")
local FileStorage = requireModule("adapters/FileStorage")
local Identity = requireModule("game/Identity")
local AutoFame = requireModule("game/AutoFame")
local App = {}

local function start(options, onScope)
    options=options or {}
    local expectedUniverse = options.ExpectedUniverseId or Identity.UniverseId
    assert(game.GameId==expectedUniverse,"NOX: experiência incompatível; esperado Brazilian Government Simulator")
    local players=game:GetService("Players")
    local player=players.LocalPlayer
    assert(player,"NOX requires a client execution context and LocalPlayer")
    local playerGui=player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui",15)
    assert(playerGui,"PlayerGui unavailable after 15 seconds; retry after loading")
    if options.ExpectedPlaceId then assert(options.ExpectedPlaceId==game.PlaceId,"Unexpected PlaceId") end

    -- A synchronous, client-local shutdown channel also works with deferred signal behavior.
    local previous=playerGui:FindFirstChild("NOXHubSession")
    local inheritedLives
    if previous then
        assert(previous:IsA("BindableFunction") and previous:GetAttribute("NOXProtocol")==1,"NOX session name collision")
        local snapshot=previous:Invoke("ExportLifeLedger")
        if type(snapshot)=="table" then inheritedLives=snapshot end
        assert(previous:Invoke("Destroy")==true,"Previous NOX session did not acknowledge shutdown")
        if previous.Parent then previous:Destroy() end
    end
    local diagnostics=Diagnostics.new()
    local function onError(source,message) diagnostics:Log(source,message) end
    local scope=Scope.new(onError)
    onScope(scope)
    scope:Give(diagnostics)
    local keyNames={}
    for _,key in ipairs(Enum.KeyCode:GetEnumItems()) do keyNames[key.Name]=true end
    local storage=options.Storage
    if options.FileAPI then
        assert(not storage,"Choose Storage or FileAPI, not both")
        storage=FileStorage.new(options.FileAPI,game:GetService("HttpService"))
    end
    local config=Config.new(storage,function(key,value)
        return key~="reopenKey" or (keyNames[value] and value~="Unknown") == true
    end)
    scope:Give(config)
    local session=Instance.new("BindableFunction");session.Name="NOXHubSession";session:SetAttribute("NOXProtocol",1)
    local autoFame
    session.OnInvoke=function(command)
        if command=="Destroy" then scope:Destroy();return true end
        if command=="ExportLifeLedger" and autoFame then return autoFame.ledger:Export() end
        return false
    end
    scope:Give(session);scope:Give(function() session.OnInvoke=nil end);session.Parent=playerGui
    local services={Players=players,PlayerGui=playerGui,Workspace=game:GetService("Workspace"),ReplicatedStorage=game:GetService("ReplicatedStorage"),PathfindingService=game:GetService("PathfindingService")}
    local campaign=Campaign.new(services,config,onError);scope:Give(campaign)
    local citizens=Citizens.new(services,config,onError);scope:Give(citizens)
    autoFame=AutoFame.new(services,config,onError);scope:Give(autoFame)
    autoFame.ledger:Import(inheritedLives);inheritedLives=nil
    local self={scope=scope,config=config,diagnostics=diagnostics,campaign=campaign,citizens=citizens,autoFame=autoFame,Version="1.1.1"}
    function self:Destroy()
        if not scope.alive then return end
        scope:Destroy()
    end
    local window=Library.Create({Parent=playerGui,GameName=options.GameName or Identity.Name,LogoImage=options.LogoImage,
        OnClose=function() self:Destroy() end,OnError=onError,Notifications=config:Get("notifications"),Scale=config:Get("uiScale"),Compact=config:Get("compact")})
    self.window=window;scope:Give(window)
    scope:Connect(playerGui.AncestryChanged,function(_,parent) if not parent then self:Destroy() end end)
    scope:Connect(window.gui.Destroying,function() self:Destroy() end)

    local function bindConfig(control,key)
        local connection=config.Changed:Connect(function(changed,value) if changed==key then control:Set(value,true) end end)
        control.scope:Give(connection,function(c) c:Disconnect() end)
        return control
    end
    local function configCallback(key)
        return function(value)
            local ok,reason=config:Set(key,value)
            if not ok then window:Notify(reason) end
        end
    end
    local function bindFeature(control,feature)
        control.scope:Connect(feature.Changed,function(state,reason)
            control:Set(state=="on",true)
            if reason then window:Notify(reason) end
        end)
    end
    local function setFeature(feature,value)
        local ok,reason=feature:SetEnabled(value)
        if not ok then window:Notify(reason or "Falha ao iniciar recurso") end
    end
    local function track(scopeOwner,signal,callback)
        scopeOwner:Connect(signal,callback)
    end
    window:RegisterPage("home","Home","home",function(page)
        page:Section("Built for Performance.",Identity.Name.." · "..Identity.Creator..". Recursos locais para acompanhar sua sessão.")
        page:Status("home.place","Experiência atual","PlaceId: "..tostring(game.PlaceId).." · versão "..tostring(game.PlaceVersion))
        page:Status("home.input","Dispositivo",game:GetService("UserInputService").TouchEnabled and "Touchscreen disponível · toque em NOX para reabrir" or "Mouse e teclado · RightShift para reabrir")
        local support=page:Status("home.support","Apoio observado nesta sessão","0 em 0 eventos")
        local function refresh()
            local snapshot=campaign:Snapshot()
            support:Set(tostring(snapshot.total).." em "..snapshot.count.." eventos · "..snapshot.unique.." nomes distintos",true)
        end
        track(page.scope,campaign.Changed,refresh);refresh()
        page:Button("home.auto","Percorrer cidadãos automaticamente","Abrir Auto Fama",function() window:Navigate("auto") end)
        page:Button("home.campaign","Acompanhar campanha","Abrir campanha",function() window:Navigate("campaign") end)
        page:Button("home.help","Reabertura","Minimizar janela",function() window:Minimize(true) end)
    end)
    window:RegisterPage("auto","Auto Fama","citizens",function(page)
        page:Section("Um NPC por vez","Caminha até os cidadãos e tenta conversar uma vez por vida observada. Só contabiliza fama confirmada pelo jogo. Não repete a tentativa sem confirmação.")
        local toggle=page:Toggle("auto.enable","Andar e conversar automaticamente",autoFame.feature.state=="on",function(value)
            if value and window.controls["auto.inspection"] then window.controls["auto.inspection"]:Set(autoFame:Inspect(),true) end
            setFeature(autoFame.feature,value)
        end)
        bindFeature(toggle,autoFame.feature)
        local status=page:Status("auto.status","Estado",autoFame.state)
        local totals=page:Status("auto.totals","Interações nesta sessão","")
        local last=page:Status("auto.last","Último resultado",autoFame.last)
        local inspection=page:Status("auto.inspection","Interação encontrada","Use Inspecionar NPCs para verificar Humanoids e prompts de conversa.")
        page:Button("auto.inspect","Compatibilidade do jogo","Inspecionar NPCs",function() inspection:Set(autoFame:Inspect(),true) end)
        bindConfig(page:Slider("auto.radius","Raio de busca em studs",50,2000,50,config:Get("autoRadius"),configCallback("autoRadius")),"autoRadius")
        bindConfig(page:Slider("auto.interval","Pausa entre cidadãos em segundos",0.3,3,0.1,config:Get("autoInterval"),configCallback("autoInterval")),"autoInterval")
        page:Button("auto.retry","Recalcular caminhos bloqueados","Atualizar rota",function()
            if autoFame.feature.state~="on" then window:Notify("Ative Auto Fama para atualizar a rota");return end
            autoFame:RetryPaths();window:Notify("Rotas liberadas para novo cálculo; NPCs já atendidos continuam excluídos")
        end)
        page:Status("auto.identity","Regra de repetição","NPCs com o mesmo nome são tratados separadamente. Reexecutar com a NOX aberta preserva as exclusões. Encerrar totalmente ou trocar a instância por streaming pode perder essa identificação.")
        local function refresh()
            status:Set(autoFame.state,true)
            totals:Set(autoFame.attempts.." tentativas · "..autoFame.confirmed.." confirmadas · "..autoFame.fame.." fama · "..autoFame.unconfirmed.." sem confirmação",true)
            last:Set(autoFame.last,true)
        end
        track(page.scope,autoFame.Changed,refresh);refresh()
    end)
    window:RegisterPage("campaign","Campanha","campaign",function(page)
        page:Section("Apoio e conversas","Observa apenas SupportGained recebido pelo cliente. A contagem começa ao ativar; não representa o total oficial ou a missão do servidor.")
        local toggle=page:Toggle("campaign.observe","Registrar apoio recebido",campaign.feature.state=="on",function(value) setFeature(campaign.feature,value) end)
        bindFeature(toggle,campaign.feature)
        local status=page:Status("campaign.status","Conexão",campaign.dependency)
        local total=page:Status("campaign.total","Resumo da sessão","Aguardando eventos")
        local last=page:Status("campaign.last","Último apoio","Nenhum evento observado")
        page:Button("campaign.clear","Histórico","Limpar contadores locais",function()
            window:Confirm("Limpar histórico?","Somente os dados coletados pela NOX nesta sessão serão apagados.",function() campaign:Reset() end)
        end)
        local limit=page:Slider("campaign.limit","Limite do histórico",10,100,1,config:Get("logLimit"),configCallback("logLimit"));bindConfig(limit,"logLimit")
        local function refresh()
            local snapshot=campaign:Snapshot();status:Set(campaign.feature.state=="off" and "Desligado" or snapshot.dependency,true)
            total:Set(snapshot.total.." apoio · "..snapshot.count.." eventos · "..snapshot.unique.." nomes",true)
            local entry=campaign.entries[#campaign.entries]
            last:Set(entry and (entry.npc.." +"..entry.amount.." · "..entry.at.."s") or "Nenhum evento observado",true)
        end
        track(page.scope,campaign.Changed,refresh);track(page.scope,campaign.feature.Changed,refresh);refresh()
    end)
    window:RegisterPage("citizens","Cidadãos","citizens",function(page)
        page:Section("Localizador de cidadãos","Usa Models presentes em Workspace.NPCs. O marcador respeita a oclusão e não aciona conversas, interações ou movimentação.")
        local toggle=page:Toggle("citizens.enable","Ativar seleção local",citizens.feature.state=="on",function(value) setFeature(citizens.feature,value) end)
        bindFeature(toggle,citizens.feature)
        local state=page:Status("citizens.status","Disponibilidade",citizens.status)
        local dropdown=page:Dropdown("citizens.target","Cidadão selecionado",citizens.names,citizens.selected,function(name) citizens:Select(name) end)
        local pending=false
        local function refresh()
            if pending then return end
            pending=true
            page.scope:Delay(0.05,function()
                pending=false;state:Set(citizens.status.." · "..#citizens.names.." nomes",true)
                dropdown:SetOptions(citizens.names);dropdown:Set(citizens.selected,true)
                dropdown:SetEnabled(citizens.feature.state=="on")
            end)
        end
        track(page.scope,citizens.Changed,refresh);track(page.scope,citizens.feature.Changed,refresh);refresh()
        local distance=page:Slider("citizens.distance","Alcance do marcador",20,500,10,config:Get("markerDistance"),configCallback("markerDistance"));bindConfig(distance,"markerDistance")
        page:Button("citizens.clear","Seleção","Remover marcador",function() citizens:Select(nil) end)
    end)
    window:RegisterPage("records","Registros","diagnostic",function(page)
        page:Section("Histórico local","Os valores vêm de eventos recebidos após ativar o observador. Este painel guarda até o limite configurado; não persiste identificadores de jogadores.")
        local listScope
        local filters={"Apoio"}
        local function render()
            if listScope then listScope:Destroy() end
            listScope=page.scope:Child()
            if not table.find(filters,"Apoio") then return end
            local entries=campaign.entries
            if #entries==0 then
                local empty=page:Status("records.empty","Sem registros","Ative Registrar apoio recebido em Campanha.");listScope:Give(empty);return
            end
            for index=#entries,math.max(1,#entries-19),-1 do
                local entry=entries[index]
                local c=page:Status("records."..index,entry.npc,"+"..entry.amount.." apoio · "..entry.at.."s de sessão")
                listScope:Give(c)
            end
        end
        page:MultiSelect("records.filters","Tipos visíveis",{"Apoio"},filters,function(value) filters=value;render() end)
        page:Button("records.refresh","Últimos 20 registros","Atualizar lista",render)
        -- Rebuild on explicit demand rather than reallocating the list for every incoming event.
        render()
    end)
    window:RegisterPage("settings","Configurações","settings",function(page)
        page:Section("Sua NOX","Perfis usam memória de sessão por padrão. Persistência só é habilitada com um adaptador explícito e validado pelo responsável pelo ambiente.")
        bindConfig(page:Toggle("settings.notify","Notificações",config:Get("notifications"),configCallback("notifications")),"notifications")
        bindConfig(page:Toggle("settings.compact","Barra lateral compacta",config:Get("compact"),configCallback("compact")),"compact")
        bindConfig(page:Slider("settings.scale","Escala da interface",0.8,1.2,0.05,config:Get("uiScale"),configCallback("uiScale")),"uiScale")
        bindConfig(page:Keybind("settings.key","Tecla para abrir e minimizar",config:Get("reopenKey"),configCallback("reopenKey")),"reopenKey")
        local profile="padrao"
        page:TextInput("settings.profile","Nome do perfil",profile,function(value) profile=value end)
        page:Button("settings.save","Salvar configurações","Salvar perfil",function()
            local ok,message=config:Save(profile);window:Notify(message or (ok and "Perfil salvo" or "Falha ao salvar"))
        end)
        page:Button("settings.load","Carregar configurações","Carregar perfil",function()
            local ok,message=config:Load(profile);window:Notify(ok and "Perfil carregado" or message)
        end)
        page:Button("settings.reset","Restaurar valores padrão","Restaurar",function()
            window:Confirm("Restaurar configurações?","Os valores padrão serão aplicados à interface e ao marcador.",function() config:Reset();window:Notify("Configurações restauradas") end)
        end)
        page:Status("settings.storage","Armazenamento",storage and "Adaptador explícito ativo" or "Memória de sessão · sem acesso a arquivos do executor")
    end)
    window:RegisterPage("diagnostics","Diagnóstico","diagnostic",function(page)
        page:Section("Estado verificável","Compatibilidade no executor, renderização no Roblox e sessões prolongadas precisam de teste no cliente de destino.")
        page:Status("diagnostics.executor","Ambiente informado",Identity.ExecutorTarget..". Compatibilidade no aparelho ainda não validada.")
        local resources=page:Status("diagnostics.resources","Recursos gerenciados","")
        local dependency=page:Status("diagnostics.dependencies","Dependências","")
        local errors=page:Status("diagnostics.errors","Último erro","Nenhum erro registrado")
        local function refresh()
            local stats=Scope.Stats()
            resources:Set(stats.scopes.." escopos · "..stats.resources.." recursos · "..math.floor(os.clock()-diagnostics.started).."s",true)
            dependency:Set("Auto Fama: "..autoFame.feature.state.." · Campanha: "..campaign.feature.state.." · Cidadãos: "..citizens.feature.state,true)
            local entry=diagnostics.entries[#diagnostics.entries]
            errors:Set(entry and (entry.source..": "..entry.message:sub(1,170)) or "Nenhum erro registrado",true)
        end
        page:Button("diagnostics.refresh","Diagnóstico sob demanda","Atualizar diagnóstico",refresh)
        page:Progress("diagnostics.bounds","Capacidade do histórico",#campaign.entries/config:Get("logLimit"))
        page:Status("diagnostics.network","Rede","Sem chamadas para o servidor ou execução de código remoto")
        track(page.scope,diagnostics.Changed,refresh);refresh()
        page:Button("diagnostics.stop","Encerramento seguro","Encerrar NOX HUB",function()
            window:Confirm("Encerrar NOX HUB?","Conexões, tarefas, UI e marcadores serão destruídos.",function() self:Destroy() end)
        end)
    end)
    local searchIndex={
        {"auto","auto.enable","Andar e conversar automaticamente","auto fama farm npc cidadãos"},
        {"auto","auto.status","Estado da automação","rota fama"},
        {"auto","auto.inspect","Inspecionar NPCs","diagnóstico chat prompt humanoid"},
        {"auto","auto.radius","Raio de busca","distância alcance"},
        {"auto","auto.interval","Pausa entre cidadãos","intervalo"},
        {"auto","auto.retry","Atualizar rota","caminho bloqueado"},
        {"home","home.place","Experiência atual","placeid versão jogo"},
        {"home","home.support","Resumo de apoio","sessão"},
        {"campaign","campaign.observe","Registrar apoio recebido","campanha supportgained monitorar"},
        {"campaign","campaign.total","Resumo da sessão","apoio conversas cidadão"},
        {"campaign","campaign.clear","Limpar histórico","reset contadores"},
        {"campaign","campaign.limit","Limite do histórico","memória registros"},
        {"citizens","citizens.enable","Ativar seleção local","npc localizador"},
        {"citizens","citizens.target","Cidadão selecionado","npc alvo marcador"},
        {"citizens","citizens.distance","Alcance do marcador","distância"},
        {"citizens","citizens.clear","Remover marcador","limpar seleção"},
        {"records","records.filters","Tipos visíveis","histórico filtro apoio"},
        {"records","records.refresh","Atualizar lista","registros histórico"},
        {"settings","settings.notify","Notificações","avisos toast"},
        {"settings","settings.compact","Barra lateral compacta","android mobile"},
        {"settings","settings.scale","Escala da interface","tamanho resize"},
        {"settings","settings.key","Tecla para abrir e minimizar","keybind atalho"},
        {"settings","settings.profile","Nome do perfil","configuração"},
        {"settings","settings.save","Salvar perfil","configurações"},
        {"settings","settings.load","Carregar perfil","configurações"},
        {"settings","settings.reset","Restaurar padrões","reset configurações"},
        {"diagnostics","diagnostics.refresh","Atualizar diagnóstico","recursos memória erros"},
        {"diagnostics","diagnostics.stop","Encerrar NOX HUB","fechar destruir limpar"},
    }
    for _,entry in ipairs(searchIndex) do window:Index(table.unpack(entry)) end
    scope:Connect(config.Changed,function(key,value)
        if key=="notifications" then window.options.Notifications=value;if not value then window.toast.Visible=false end
        elseif key=="uiScale" then window.options.Scale=value;window:Layout(false)
        elseif key=="compact" then window.options.Compact=value;window:Layout(false) end
    end)
    local input=game:GetService("UserInputService")
    scope:Connect(input.InputBegan,function(event,processed)
        if processed or input:GetFocusedTextBox() or window.modal then return end
        local binding=window.controls["settings.key"]
        if binding and binding.capturing then return end
        if event.UserInputType==Enum.UserInputType.Keyboard and event.KeyCode.Name==config:Get("reopenKey") then window:Minimize(not window.minimized) end
    end)
    window:Navigate("home")
    window:Notify("NOX pronta · recursos do jogo iniciam desligados")
    return self
end
function App.Start(options)
    local pending
    local ok,result=xpcall(start,debug.traceback,options,function(scope) pending=scope end)
    if not ok then
        if pending then pending:Destroy() end
        error(result,2)
    end
    return result
end
return App

end

factories["adapters/FileStorage"] = function()
-- Optional executor file API, injected explicitly. Never probes hidden globals.
local FileStorage = {}
local function profilePath(name)
    assert(type(name)=="string" and #name>0 and #name<=32 and name:match("^[%w_%-]+$"),"Invalid profile name")
    return "NOXHub/"..name..".json"
end
function FileStorage.new(api,httpService)
    for _,name in ipairs({"readfile","writefile","isfile","isfolder","makefolder"}) do
        assert(type(api[name])=="function","File API unavailable: "..name)
    end
    return {
        write=function(name,data)
            local path=profilePath(name)
            local encoded=httpService:JSONEncode(data)
            assert(#encoded<=65536,"Profile too large")
            if not api.isfolder("NOXHub") then api.makefolder("NOXHub") end
            api.writefile(path,encoded)
        end,
        read=function(name)
            local path=profilePath(name)
            assert(api.isfile(path),"Profile not found")
            local encoded=api.readfile(path)
            assert(type(encoded)=="string" and #encoded<=65536,"Invalid profile size")
            return httpService:JSONDecode(encoded)
        end,
    }
end
return FileStorage

end

factories["core/Config"] = function()
local Signal = requireModule("core/Signal")
local Config = {}
Config.__index = Config
local schema = {
    notifications = { default = true, kind = "boolean" },
    compact = { default = false, kind = "boolean" },
    uiScale = { default = 1, kind = "number", min = 0.8, max = 1.2 },
    markerDistance = { default = 150, kind = "number", min = 20, max = 500 },
    reopenKey = { default = "RightShift", kind = "string", maxLength = 40 },
    logLimit = { default = 60, kind = "number", min = 10, max = 100 },
    autoRadius = { default = 750, kind = "number", min = 50, max = 2000 },
    autoInterval = { default = 0.7, kind = "number", min = 0.3, max = 3 },
}
local function valid(key, value, validator)
    local rule = schema[key]
    if not rule or type(value) ~= rule.kind then return false end
    if validator and not validator(key, value) then return false end
    if rule.kind == "number" then
        return value == value and value > -math.huge and value < math.huge and value >= rule.min and value <= rule.max
    end
    if rule.kind == "string" then return #value > 0 and #value <= rule.maxLength end
    return true
end
function Config.new(storage, validator)
    if storage then assert(type(storage.read) == "function" and type(storage.write) == "function", "Invalid storage adapter") end
    local self = setmetatable({ values = {}, profiles = {}, storage = storage, validator = validator, Changed = Signal.new() }, Config)
    for key, rule in pairs(schema) do self.values[key] = rule.default end
    return self
end
function Config:Get(key) return self.values[key] end
function Config:Set(key, value)
    if not valid(key, value, self.validator) then return false, "Valor inválido: " .. tostring(key) end
    if self.values[key] == value then return true end
    self.values[key] = value
    self.Changed:Fire(key, value)
    return true
end
function Config:Snapshot() return table.clone(self.values) end
function Config:Apply(values)
    if type(values) ~= "table" then return false, "Configuração precisa ser uma tabela" end
    -- Validate the entire transaction before publishing changes.
    for key, value in pairs(values) do
        if not valid(key, value, self.validator) then return false, "Valor inválido: " .. tostring(key) end
    end
    for key, value in pairs(values) do self:Set(key, value) end
    return true
end
function Config:Reset()
    local defaults = {}
    for key, rule in pairs(schema) do defaults[key] = rule.default end
    return self:Apply(defaults)
end
local function validName(name)
    return type(name) == "string" and #name > 0 and #name <= 32 and name:match("^[%w_%-]+$") ~= nil
end
function Config:Save(name)
    if not validName(name) then return false, "Use 1–32 letras, números, _ ou -" end
    local snapshot = self:Snapshot()
    if self.storage then
        local ok, err = pcall(self.storage.write, name, { version = 1, values = snapshot })
        if not ok then return false, "Falha ao salvar: " .. tostring(err) end
    end
    self.profiles[name] = snapshot
    return true, self.storage and "Perfil persistido" or "Perfil salvo nesta sessão"
end
function Config:Load(name)
    if not validName(name) then return false, "Nome de perfil inválido" end
    local values = self.profiles[name]
    if self.storage then
        local ok, data = pcall(self.storage.read, name)
        if not ok then return false, "Falha ao ler: " .. tostring(data) end
        if type(data) ~= "table" or data.version ~= 1 then return false, "Perfil ausente ou versão incompatível" end
        values = data.values
    end
    if not values then return false, "Perfil não encontrado" end
    return self:Apply(values)
end
function Config:Destroy() self.Changed:Destroy(); table.clear(self.profiles) end
return Config

end

factories["core/Diagnostics"] = function()
local Signal = requireModule("core/Signal")
local Diagnostics = {}
Diagnostics.__index = Diagnostics
function Diagnostics.new()
    return setmetatable({ entries = {}, Changed = Signal.new(), started = os.clock() }, Diagnostics)
end
function Diagnostics:Log(source, message)
    local entry = { at = math.floor(os.clock() - self.started), source = source, message = tostring(message):sub(1, 600) }
    table.insert(self.entries, entry)
    if #self.entries > 60 then table.remove(self.entries, 1) end
    warn("[NOX/" .. source .. "] " .. entry.message)
    self.Changed:Fire(entry)
end
function Diagnostics:Destroy() self.Changed:Destroy(); table.clear(self.entries) end
return Diagnostics

end

factories["core/Feature"] = function()
local Scope = requireModule("core/Scope")
local Signal = requireModule("core/Signal")
local Feature = {}
Feature.__index = Feature
function Feature.new(name, start, onError)
    return setmetatable({ name = name, start = start, onError = onError, state = "off", Changed = Signal.new() }, Feature)
end
function Feature:SetEnabled(enabled)
    if self.destroyed then return false, "Recurso encerrado" end
    if not enabled then
        if self.scope then self.scope:Destroy(); self.scope = nil end
        self.state = "off"; self.Changed:Fire(self.state)
        return true
    end
    if self.state == "on" then return true end
    if self.state == "starting" then return false, "Inicialização em andamento" end
    self.state = "starting"
    self.scope = Scope.new(self.onError)
    local scope = self.scope
    local function fail(err)
        if not scope.alive then return end
        scope:Destroy(); self.scope = nil; self.state = "error"
        self.Changed:Fire(self.state, tostring(err))
        if self.onError then self.onError(self.name, tostring(err)) end
    end
    local function guard(fn)
        return function(...)
            if not scope.alive then return end
            local ok, err = xpcall(fn, debug.traceback, ...)
            if not ok then fail(err) end
        end
    end
    local ok, result, reason = xpcall(self.start, debug.traceback, scope, guard)
    if not ok or result == false then
        fail(ok and (reason or "Dependência indisponível") or result)
        return false, ok and reason or result
    end
    if not scope.alive then return false, "Inicialização cancelada" end
    self.state = "on"; self.Changed:Fire(self.state)
    return true
end
function Feature:Destroy()
    if self.destroyed then return end
    self:SetEnabled(false); self.destroyed = true; self.Changed:Destroy()
end
return Feature

end

factories["core/Resolver"] = function()
-- Only exact, evidence-backed paths. No recursive discovery or indexed NPC paths.
local Resolver = {}
function Resolver.Find(root, path, className)
    local current = root
    for _, name in ipairs(path) do
        current = current:FindFirstChild(name)
        if not current then return nil end
    end
    if className and not current:IsA(className) then return nil end
    return current
end
function Resolver.Watch(scope, root, path, className, callback)
    local generation, last = nil, false
    local rebuilding = false
    local function rebuild()
        if rebuilding or not scope.alive then return end
        rebuilding = true
        if generation then generation:Destroy() end
        generation = scope:Child()
        local current = root
        for _, name in ipairs(path) do
            local parent = current
            local watchers = {}
            local function watchName(child)
                local childScope = generation:Child()
                watchers[child] = childScope
                local previousName = child.Name
                childScope:Connect(child:GetPropertyChangedSignal("Name"), function()
                    local relevant = previousName == name or child.Name == name
                    previousName = child.Name
                    if relevant then rebuild() end
                end)
            end
            for _,child in ipairs(parent:GetChildren()) do watchName(child) end
            generation:Connect(parent.ChildAdded, function(child)
                if child.Name == name then rebuild() else watchName(child) end
            end)
            generation:Connect(parent.ChildRemoved, function(child)
                if child.Name == name then rebuild()
                elseif watchers[child] then watchers[child]:Destroy(); watchers[child] = nil end
            end)
            current = current:FindFirstChild(name)
            if not current then break end
        end
        if current and className and not current:IsA(className) then current = nil end
        rebuilding = false
        if last ~= current then last = current; callback(current) end
    end
    rebuild()
end
return Resolver

end

factories["core/Scope"] = function()
-- Owns connections, instances, child scopes and cancellable work.
local Scope = {}
Scope.__index = Scope
local stats = { scopes = 0, resources = 0 }

function Scope.new(onError)
    stats.scopes += 1
    return setmetatable({ alive = true, items = {}, nextId = 0, onError = onError }, Scope)
end

function Scope:Give(resource, dispose)
    if not dispose then
        local kind = typeof(resource)
        if kind == "RBXScriptConnection" then dispose = function(v) v:Disconnect() end
        elseif kind == "Instance" then dispose = function(v) v:Destroy() end
        elseif type(resource) == "function" then dispose = function(v) v() end
        elseif type(resource) == "table" and resource.Destroy then dispose = function(v) v:Destroy() end
        else error("Resource needs an explicit disposer", 2) end
    end
    if not self.alive then dispose(resource); return function() end end
    self.nextId += 1
    local id = self.nextId
    self.items[id] = { resource, dispose }
    stats.resources += 1
    local released = false
    return function(clean)
        if released then return end
        released = true
        local entry = self.items[id]
        if not entry then return end
        self.items[id] = nil
        stats.resources -= 1
        if clean ~= false then entry[2](entry[1]) end
    end
end

function Scope:Child()
    local child = Scope.new(self.onError)
    local release = self:Give(child)
    child.detach = release
    return child
end

function Scope:Connect(signal, callback)
    local connection = signal:Connect(function(...)
        if self.alive then callback(...) end
    end)
    self:Give(connection, function(value) value:Disconnect() end)
    return connection
end

function Scope:Delay(seconds, callback)
    if not self.alive then return end
    local thread, release
    thread = task.delay(seconds, function()
        if release then release(false) end
        if self.alive then callback() end
    end)
    release = self:Give(thread, function(t)
        if coroutine.status(t) ~= "dead" then task.cancel(t) end
    end)
    return function() release() end
end

function Scope:Spawn(callback)
    if not self.alive then return end
    local thread, release
    thread = task.defer(function()
        if self.alive then callback() end
        if release then release(false) end
    end)
    release = self:Give(thread, function(value)
        if value ~= coroutine.running() and coroutine.status(value) ~= "dead" then task.cancel(value) end
    end)
    return function() release() end
end

function Scope:Destroy()
    if not self.alive then return end
    self.alive = false
    stats.scopes -= 1
    local items = self.items
    self.items = {}
    -- Reverse allocation order releases listeners before their owning instances.
    for id = self.nextId, 1, -1 do
        local entry = items[id]
        if entry then
            stats.resources -= 1
            local ok, err = pcall(entry[2], entry[1])
            if not ok then
                if self.onError then self.onError("cleanup", tostring(err)) else warn(err) end
            end
        end
    end
    if self.detach then self.detach(false); self.detach = nil end
end

function Scope.Stats()
    return { scopes = stats.scopes, resources = stats.resources }
end
return Scope

end

factories["core/Signal"] = function()
local Signal = {}
Signal.__index = Signal
function Signal.new()
    return setmetatable({ listeners = {}, nextId = 0, alive = true }, Signal)
end
function Signal:Connect(fn)
    assert(self.alive, "Signal destroyed")
    self.nextId += 1
    local id = self.nextId
    self.listeners[id] = fn
    local owner = self
    return { Disconnect = function() owner.listeners[id] = nil end }
end
function Signal:Fire(...)
    local ids = {}
    for id in pairs(self.listeners) do table.insert(ids, id) end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local fn = self.listeners[id]
        if fn then fn(...) end
    end
end
function Signal:Destroy()
    self.alive = false
    table.clear(self.listeners)
end
return Signal

end

factories["game/AutoFame"] = function()
local Feature = requireModule("core/Feature")
local Signal = requireModule("core/Signal")
local Resolver = requireModule("core/Resolver")
local LifeLedger = requireModule("game/LifeLedger")
local AutoFame = {}
AutoFame.__index = AutoFame

local function isConversation(prompt)
    local action = string.lower(prompt.ActionText):match("^%s*(.-)%s*$")
    return action == "chat" or action == "talk" or action == "conversar"
        or action == "converse" or action:match("^conversar com ") ~= nil
end
local function promptPosition(prompt)
    local parent = prompt.Parent
    if not parent then return nil end
    if parent:IsA("Attachment") then return parent.WorldPosition end
    if parent:IsA("BasePart") then return parent.Position end
    if parent:IsA("Model") and parent.PrimaryPart then return parent.PrimaryPart.Position end
    return nil
end
local function scan(root, callback)
    -- One initial traversal per NPC; later additions/removals use engine events.
    local stack = { root }
    while #stack > 0 do
        local node = table.remove(stack)
        callback(node)
        for _, child in ipairs(node:GetChildren()) do table.insert(stack, child) end
    end
end
function AutoFame.new(services, config, onError)
    local self = setmetatable({ services = services, config = config, ledger = LifeLedger.new(),
        Changed = Signal.new(), records = {}, state = "Desligado", last = "Nenhuma interação",
        attempts = 0, confirmed = 0, fame = 0, unconfirmed = 0, activeScope = nil, wake = nil }, AutoFame)
    function self:Publish(message)
        if message then self.state = message end
        self.Changed:Fire()
    end
    self.feature = Feature.new("auto-fame", function(scope, guard)
        local folder = Resolver.Find(services.Workspace, {"NPCs"})
        local remote = Resolver.Find(services.ReplicatedStorage, {"Remotes","SupportGained"}, "RemoteEvent")
        if not folder then return false, "Workspace.NPCs indisponível. Aguarde o mapa carregar." end
        if not remote then return false, "SupportGained indisponível: falta confirmação real do apoio." end
        self.activeScope = scope
        local player = services.Players.LocalPlayer
        local route, scheduled, scheduledAt, characterScope, choose, schedule
        local function characterParts()
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then return character, humanoid, root end
            return nil
        end
        local function cancelRoute()
            if route then local old = route; route = nil; old.scope:Destroy() end
        end
        scope:Give(function()
            cancelRoute(); self.activeScope = nil; self.wake = nil
            table.clear(self.records); self:Publish("Desligado · operações interrompidas")
        end)
        local function getPrompt(entry)
            for prompt in pairs(entry.prompts) do
                if prompt.Parent and prompt.Enabled and isConversation(prompt) and prompt.MaxActivationDistance > 0
                    and promptPosition(prompt) then return prompt end
            end
            return nil
        end
        local function valid(entry)
            return entry.model.Parent == folder and entry.humanoid and entry.humanoid.Parent == entry.model
                and entry.humanoid.Health > 0
        end
        local function finish(current, outcome, blocked)
            if route ~= current then return end
            if blocked then
                current.entry.failedRoutes=(current.entry.failedRoutes or 0)+1
                current.entry.retryAt=os.clock()+math.min(30,4+current.entry.failedRoutes*2)
            end
            self.last = outcome; route = nil; current.scope:Destroy()
            self:Publish(outcome); schedule(config:Get("autoInterval"))
        end
        local function inRange(entry, prompt, character, root)
            if not valid(entry) or not prompt.Parent or not prompt:IsDescendantOf(entry.model) or not prompt.Enabled then return false end
            local destination = promptPosition(prompt)
            if not destination or (root.Position - destination).Magnitude > math.max(0.25,prompt.MaxActivationDistance - 0.75) then return false end
            if prompt.RequiresLineOfSight then
                local camera = services.Workspace.CurrentCamera
                if not camera then return false end
                local params = RaycastParams.new()
                params.FilterType = Enum.RaycastFilterType.Exclude; params.FilterDescendantsInstances = { character }
                local origin = camera.CFrame.Position
                local hit = services.Workspace:Raycast(origin, destination - origin, params)
                if hit and hit.Instance and not hit.Instance:IsDescendantOf(entry.model) then return false end
            end
            return true
        end
        local function activate(current, character, humanoid, root)
            if route ~= current or current.phase ~= "walking" then return end
            if not inRange(current.entry,current.prompt,character,root) then return end
            local life = self.ledger:Claim(current.entry.model)
            if not life then finish(current,"NPC já atendido nesta vida",false); return end
            current.life = life; current.phase = "holding"; self.attempts += 1
            humanoid:Move(Vector3.new(0,0,0),false)
            self:Publish("Interagindo uma vez: "..current.entry.model.Name)
            local holding = true
            local function release()
                if not holding then return end
                holding = false
                if current.prompt.Parent then current.prompt:InputHoldEnd() end
            end
            current.scope:Give(release)
            -- Native input, respecting the real HoldDuration. No forced prompt firing.
            current.prompt:InputHoldBegin()
            current.scope:Delay(math.max(0.1,current.prompt.HoldDuration + 0.1),guard(function()
                release()
                if route ~= current then return end
                current.phase = "waiting"
                self:Publish("Aguardando fama: "..current.entry.model.Name)
                current.scope:Delay(4,guard(function()
                    self.unconfirmed += 1
                    finish(current,"Sem confirmação: "..current.entry.model.Name.." · não será repetido nesta vida",false)
                end))
            end))
        end
        local function startRoute(entry, prompt, character, humanoid, root)
            local current = { entry = entry, prompt = prompt, phase = "walking", scope = scope:Child(),
                failures = 0, lastPlanAt = -math.huge, progressAt = os.clock(), progressPosition = root.Position }
            route = current
            current.scope:Give(function()
                if humanoid.Parent then humanoid:Move(Vector3.new(0,0,0),false) end
            end)
            local plan, planScope, waypointIndex, requestPlan = nil, nil, 1, nil
            local function atWaypoint(position)
                local delta=root.Position-position
                local height=math.max(4,(humanoid.HipHeight or 2)+root.Size.Y*0.5+1)
                return delta.X*delta.X+delta.Z*delta.Z<=6.25 and math.abs(delta.Y)<=height
            end
            local initialDistance=(root.Position-promptPosition(prompt)).Magnitude
            local budget=math.clamp(initialDistance/math.max(1,humanoid.WalkSpeed or 16)*2+8,12,60)
            current.scope:Delay(budget,guard(function()
                if route==current and current.phase=="walking" then finish(current,"Alvo demorou a ser alcançado; seguindo para outro cidadão",true) end
            end))
            requestPlan=function(reason, movingTarget)
                if route~=current or current.phase~="walking" or current.queuedPlan then return end
                if not movingTarget then
                    current.failures+=1
                    if current.failures>2 then finish(current,reason.."; seguindo para outro cidadão",true);return end
                end
                -- Motion invalidates a destination, not the NPC's eligibility. Rate-limit
                -- replanning so moving citizens cannot create concurrent path computations.
                local delay=math.max(0.05,0.8-(os.clock()-current.lastPlanAt))
                current.queuedPlan=current.scope:Delay(delay,guard(function()
                    current.queuedPlan=nil
                    if route==current and current.phase=="walking" then plan() end
                end))
            end
            plan = function()
                if route ~= current or current.phase~="walking" then return end
                if planScope then planScope:Destroy() end
                planScope = current.scope:Child()
                if not valid(entry) or player.Character ~= character then finish(current,"Alvo ou personagem indisponível",false); return end
                if inRange(entry,prompt,character,root) then activate(current,character,humanoid,root); return end
                local position = promptPosition(prompt)
                if not position then finish(current,"Interação removida",false); return end
                current.goal = position
                current.lastPlanAt=os.clock();current.computing=true;current.advance=nil;current.waypoint=nil
                self:Publish("Andando até "..entry.model.Name)
                local thisPlan = planScope
                local computeTimeout=thisPlan:Delay(5,guard(function()
                    if route==current and current.computing then finish(current,"Cálculo de caminho sem resposta; seguindo para outro cidadão",true) end
                end))
                thisPlan:Spawn(guard(function()
                    local path = services.PathfindingService:CreatePath({AgentCanJump=true,WaypointSpacing=4})
                    thisPlan:Give(path)
                    -- Stop a little before the NPC, at the character's walking height.
                    local delta = Vector3.new(root.Position.X-position.X,0,root.Position.Z-position.Z)
                    local standOff = math.min(3,prompt.MaxActivationDistance * 0.45)
                    local npcRoot=entry.humanoid.RootPart or entry.model.PrimaryPart
                    local walkingHeight=(npcRoot and npcRoot:IsA("BasePart")) and npcRoot.Position.Y or position.Y
                    local goal = Vector3.new(position.X,walkingHeight,position.Z)
                    if delta.Magnitude > 0.05 then goal += delta.Unit * standOff end
                    local ok,err = pcall(path.ComputeAsync,path,root.Position,goal)
                    if not thisPlan.alive or route ~= current then return end
                    computeTimeout();current.computing=false
                    if not ok then finish(current,"Falha de rota: "..tostring(err):sub(1,100),true); return end
                    if path.Status ~= Enum.PathStatus.Success then finish(current,"Sem caminho até "..entry.model.Name,true); return end
                    local points = path:GetWaypoints()
                    if #points == 0 then finish(current,"Rota vazia: "..entry.model.Name,true); return end
                    local timeoutCancel, step
                    step = function()
                        if not thisPlan.alive or route ~= current or current.phase ~= "walking" then return end
                        if timeoutCancel then timeoutCancel(); timeoutCancel = nil end
                        if inRange(entry,prompt,character,root) then activate(current,character,humanoid,root); return end
                        -- The first waypoint is usually under the player. Do not wait
                        -- for a MoveToFinished event for a point already reached.
                        while waypointIndex<=#points and atWaypoint(points[waypointIndex].Position) do waypointIndex+=1 end
                        if waypointIndex > #points then
                            current.waypoint=nil
                            local latest=promptPosition(prompt)
                            requestPlan("NPC fora de alcance após caminhar",latest and (latest-current.goal).Magnitude>2)
                            return
                        end
                        local point = points[waypointIndex]
                        current.waypoint=point.Position;current.issuedAt=os.clock()
                        if point.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end
                        -- Timeout is bounded and each MoveTo has one listener, owned by this plan.
                        timeoutCancel = thisPlan:Delay(6,guard(function() requestPlan("Caminhada bloqueada",false) end))
                        humanoid:MoveTo(point.Position)
                    end
                    waypointIndex = 1
                    current.advance=step
                    thisPlan:Connect(humanoid.MoveToFinished,guard(function(reached)
                        if current.phase ~= "walking" or not thisPlan.alive or not current.waypoint then return end
                        -- A completion from a cancelled MoveTo may arrive after replanning.
                        -- Check position before advancing; false notifications use the watchdog.
                        if reached and atWaypoint(current.waypoint) then waypointIndex += 1;step() end
                    end))
                    thisPlan:Connect(path.Blocked,guard(function(index)
                        if index >= waypointIndex then requestPlan("Rota obstruída",false) end
                    end))
                    step()
                end))
            end
            plan()
            local function monitor()
                if route ~= current then return end
                local state = self.ledger.entries[entry.model]
                if not valid(entry) or player.Character ~= character or humanoid.Health <= 0 then finish(current,"Caminhada cancelada: personagem ou NPC indisponível",false); return end
                if current.phase == "walking" then
                    if state and state.attempted then finish(current,"NPC já recebeu interação nesta vida",false); return end
                    if not prompt.Parent or not prompt.Enabled then finish(current,"Interação indisponível",false); return end
                    if inRange(entry,prompt,character,root) then activate(current,character,humanoid,root)
                    else
                        if (root.Position-current.progressPosition).Magnitude>=0.75 then
                            current.progressPosition=root.Position;current.progressAt=os.clock()
                        end
                        local nextPosition = promptPosition(prompt)
                        if not current.computing then
                            if nextPosition and current.goal and (nextPosition-current.goal).Magnitude>2.5 then
                                requestPlan("Atualizando destino do cidadão",true)
                            elseif current.waypoint and atWaypoint(current.waypoint) and current.advance then
                                current.advance()
                            elseif os.clock()-current.progressAt>=2.4 then
                                current.progressAt=os.clock()
                                requestPlan("Personagem sem progresso na rota",false)
                            end
                        end
                    end
                elseif current.phase == "holding" and not inRange(entry,prompt,character,root) then
                    finish(current,"Interação interrompida · sem repetir nesta vida",false); return
                end
                if route == current and current.phase ~= "waiting" then current.scope:Delay(0.3,guard(monitor)) end
            end
            if route == current then current.scope:Delay(0.3,guard(monitor)) end
        end
        choose = function()
            scheduled = nil;scheduledAt=nil
            if not scope.alive or route then return end
            local character,humanoid,root = characterParts()
            if not character then self:Publish("Aguardando personagem vivo"); return end
            local nearest,chosen,distance = nil,nil,config:Get("autoRadius")
            local alive,interactions,pending,cooling = 0,0,0,0
            local nextRetry=math.huge
            for _,entry in pairs(self.records) do
                if valid(entry) then
                    alive += 1
                    local state = self.ledger:Observe(entry.model,true)
                    local prompt = getPrompt(entry)
                    if prompt then
                        interactions += 1
                        if not state.attempted and entry.retryAt and entry.retryAt>os.clock() then
                            cooling+=1;nextRetry=math.min(nextRetry,entry.retryAt-os.clock())
                        elseif not state.attempted then
                            pending += 1
                            local range = (root.Position-promptPosition(prompt)).Magnitude
                            if range <= distance then nearest=entry; chosen=prompt; distance=range end
                        end
                    end
                end
            end
            if nearest then startRoute(nearest,chosen,character,humanoid,root)
            elseif interactions == 0 then self:Publish("Sem ProximityPrompt de conversa utilizável · use Inspecionar NPCs")
            elseif pending > 0 then
                self:Publish("Aguardando cidadão entrar no raio · busca retoma automaticamente")
                schedule(math.min(1.5,nextRetry))
            elseif cooling > 0 then
                self:Publish("Rotas em espera temporária · tentando outros cidadãos assim que disponíveis")
                schedule(math.max(0.1,nextRetry))
            else self:Publish("Sem NPCs pendentes · aguardando novos NPCs ou nova vida observada") end
        end
        schedule = function(delay)
            if not scope.alive or route then return end
            local due=os.clock()+(delay or 0.1)
            if scheduled and scheduledAt and scheduledAt<=due then return end
            if scheduled then scheduled() end
            scheduledAt=due;scheduled=scope:Delay(delay or 0.1,guard(choose))
        end
        self.wake = function(retryPaths)
            if retryPaths then for _,entry in pairs(self.records) do entry.retryAt=nil;entry.failedRoutes=0 end end
            schedule(0.1)
        end
        local function remove(model)
            local entry = self.records[model]
            if not entry then return end
            if route and route.entry == entry then finish(route,"NPC removido do mapa",false) end
            self.records[model] = nil; entry.scope:Destroy(); schedule(0.1)
        end
        local function add(model)
            if not model:IsA("Model") or self.records[model] then return end
            local entry = { model=model,scope=scope:Child(),prompts={},promptScopes={},failedRoutes=0 }
            self.records[model] = entry
            local humanoidScope
            local function bindHumanoid()
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                if humanoid == entry.humanoid then return end
                if humanoidScope then humanoidScope:Destroy() end
                entry.humanoid = humanoid; humanoidScope = entry.scope:Child()
                if humanoid then
                    local function health()
                        local previous=self.ledger.entries[model]
                        local wasAlive=previous and previous.alive
                        self.ledger:Observe(model,humanoid.Health>0)
                        if humanoid.Health<=0 and route and route.entry==entry then finish(route,"NPC morreu",false) end
                        if humanoid.Health>0 then
                            if not wasAlive then entry.retryAt=nil;entry.failedRoutes=0 end
                            schedule(0.1)
                        end
                    end
                    humanoidScope:Connect(humanoid.HealthChanged,guard(health)); health()
                end
            end
            local function addObject(object)
                if not object:IsA("ProximityPrompt") or entry.prompts[object] then return end
                entry.prompts[object] = true
                local listenerScope = entry.scope:Child(); entry.promptScopes[object] = listenerScope
                for _,property in ipairs({"Enabled","ActionText","MaxActivationDistance"}) do
                    listenerScope:Connect(object:GetPropertyChangedSignal(property),guard(function() schedule(0.1) end))
                end
                schedule(0.1)
            end
            entry.scope:Connect(model.DescendantAdded,guard(addObject))
            entry.scope:Connect(model.DescendantRemoving,guard(function(object)
                entry.prompts[object] = nil
                if entry.promptScopes[object] then entry.promptScopes[object]:Destroy();entry.promptScopes[object]=nil end
                schedule(0.1)
            end))
            entry.scope:Connect(model.ChildAdded,guard(bindHumanoid))
            entry.scope:Connect(model.ChildRemoved,guard(bindHumanoid))
            scan(model,addObject); bindHumanoid(); schedule(0.1)
        end
        scope:Connect(folder.ChildAdded,guard(add)); scope:Connect(folder.ChildRemoved,guard(remove))
        for _,model in ipairs(folder:GetChildren()) do add(model) end
        scope:Connect(folder.AncestryChanged,guard(function() if not folder:IsDescendantOf(services.Workspace) then self.feature:SetEnabled(false) end end))
        scope:Connect(remote.AncestryChanged,guard(function() if not remote:IsDescendantOf(services.ReplicatedStorage) then self.feature:SetEnabled(false) end end))
        scope:Connect(remote.OnClientEvent,guard(function(amount,npc)
            if type(amount)~="number" or amount~=amount or amount<=0 or amount>1000000 or typeof(npc)~="Instance" then return end
            local model=npc
            while model and model.Parent~=folder do model=model.Parent end
            local entry=model and self.records[model]
            if not entry or not valid(entry) then return end
            self.ledger:Observe(model,true)
            if route and route.entry==entry and route.life and self.ledger:Confirm(model,route.life) then
                self.confirmed += 1; self.fame += amount
                finish(route,"Fama confirmada: "..model.Name.." +"..amount,false)
            else
                -- Normal manual interactions also exclude that living NPC from the route.
                self.ledger:MarkReceived(model)
                if route and route.entry==entry then finish(route,"NPC já atendido manualmente",false) end
            end
        end))
        local function watchCharacter(character)
            cancelRoute()
            if characterScope then characterScope:Destroy() end
            characterScope=scope:Child()
            if character then
                local bound
                local function bind()
                    local humanoid=character:FindFirstChildOfClass("Humanoid")
                    if humanoid and humanoid~=bound then
                        bound=humanoid
                        characterScope:Connect(humanoid.Died,guard(function() cancelRoute();self:Publish("Aguardando respawn") end))
                    end
                    schedule(0.1)
                end
                characterScope:Connect(character.ChildAdded,guard(bind));bind()
            end
            schedule(0.1)
        end
        scope:Connect(player.CharacterAdded,guard(watchCharacter))
        scope:Connect(player.CharacterRemoving,guard(function() cancelRoute();self:Publish("Aguardando respawn") end))
        scope:Connect(config.Changed,guard(function(key) if key=="autoRadius" then schedule(0.1) end end))
        watchCharacter(player.Character); self:Publish("Preparando percurso"); schedule(0.1)
        return true
    end,onError)
    return self
end

function AutoFame:Inspect()
    local folder=Resolver.Find(self.services.Workspace,{"NPCs"})
    if not folder then return "NPCs indisponíveis" end
    local models,humanoids,prompts,conversations=0,0,0,0
    local actions={}
    for _,model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") then
            models+=1
            if model:FindFirstChildOfClass("Humanoid") then humanoids+=1 end
            scan(model,function(object)
                if object:IsA("ProximityPrompt") then
                    prompts+=1
                    if isConversation(object) then conversations+=1 end
                    if #actions<4 then table.insert(actions,object.ActionText:sub(1,40)) end
                end
            end)
        end
    end
    return models.." NPCs · "..humanoids.." Humanoids · "..prompts.." prompts · "..conversations.." de conversa. Ações: "..table.concat(actions,", ")
end
function AutoFame:RetryPaths() if self.wake then self.wake(true) end end
function AutoFame:Destroy()
    self.feature:Destroy();self.ledger:Destroy();self.Changed:Destroy();table.clear(self.records)
end
return AutoFame

end

factories["game/Campaign"] = function()
local Feature = requireModule("core/Feature")
local Signal = requireModule("core/Signal")
local Resolver = requireModule("core/Resolver")
local Campaign = {}
Campaign.__index = Campaign
function Campaign.new(services, config, onError)
    local self = setmetatable({ Changed = Signal.new(), entries = {}, total = 0, count = 0, unique = {},
        invalid = 0, dependency = "Desligado", started = os.clock(), services = services, config = config }, Campaign)
    self.feature = Feature.new("campaign", function(scope, guard)
        self.dependency = "Aguardando ReplicatedStorage.Remotes.SupportGained"
        local bound
        Resolver.Watch(scope, services.ReplicatedStorage, {"Remotes", "SupportGained"}, "RemoteEvent", guard(function(remote)
            if bound then bound:Destroy(); bound = nil end
            self.dependency = remote and "Recebendo eventos locais" or "Evento indisponível; aguardando carregamento"
            self.Changed:Fire()
            if not remote then return end
            bound = scope:Child()
            bound:Connect(remote.OnClientEvent, guard(function(amount, npc)
                local folder = Resolver.Find(services.Workspace, {"NPCs"})
                if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount > 1000000
                    or typeof(npc) ~= "Instance" or not folder or not npc:IsDescendantOf(folder) then
                    self.invalid += 1
                    return
                end
                -- Names are session labels, not guaranteed persistent identifiers.
                local name = npc.Name:sub(1, 80)
                self.total += amount; self.count += 1; self.unique[name] = true
                table.insert(self.entries, { amount = amount, npc = name, at = math.floor(os.clock() - self.started) })
                while #self.entries > config:Get("logLimit") do table.remove(self.entries, 1) end
                self.Changed:Fire()
            end))
        end))
        return true
    end, onError)
    return self
end
function Campaign:Reset()
    table.clear(self.entries); table.clear(self.unique)
    self.total = 0; self.count = 0; self.invalid = 0; self.started = os.clock(); self.Changed:Fire()
end
function Campaign:Snapshot()
    local unique = 0
    for _ in pairs(self.unique) do unique += 1 end
    return { total = self.total, count = self.count, unique = unique, dependency = self.dependency, invalid = self.invalid }
end
function Campaign:Destroy() self.feature:Destroy(); self.Changed:Destroy(); table.clear(self.entries); table.clear(self.unique) end
return Campaign

end

factories["game/Citizens"] = function()
local Feature = requireModule("core/Feature")
local Signal = requireModule("core/Signal")
local Resolver = requireModule("core/Resolver")
local Citizens = {}
Citizens.__index = Citizens
function Citizens.new(services, config, onError)
    local self = setmetatable({ Changed = Signal.new(), names = {}, selected = nil, models = {},
        services = services, config = config, status = "Desligado" }, Citizens)
    self.feature = Feature.new("citizens", function(scope, guard)
        local marker, folderScope, modelScopes = nil, nil, {}
        local function removeMarker()
            if marker then marker:Destroy(); marker = nil end
        end
        scope:Give(removeMarker)
        scope:Give(function()
            table.clear(self.models); table.clear(self.names); self.selected = nil; self.status = "Desligado"
            self.Changed:Fire()
        end)
        local batching = false
        local function publish()
            if batching then return end
            self.names = {}
            for name in pairs(self.models) do table.insert(self.names, name) end
            table.sort(self.names)
            self.Changed:Fire()
        end
        Resolver.Watch(scope, services.Workspace, {"NPCs"}, nil, guard(function(folder)
            if folderScope then folderScope:Destroy() end
            folderScope = scope:Child(); table.clear(modelScopes); table.clear(self.models); removeMarker()
            self.status = folder and "Pasta NPCs encontrada" or "NPCs indisponíveis; aguardando carregamento"
            if folder then
                local function add(model)
                    if not model:IsA("Model") then return end
                    local childScope = folderScope:Child(); modelScopes[model] = childScope
                    local previousName = model.Name
                    local function update()
                        if self.models[previousName] == model then self.models[previousName] = nil end
                        previousName = model.Name
                        -- Duplicate names remain one selectable entry; no unstable GetChildren indices.
                        self.models[model.Name] = model; publish()
                    end
                    childScope:Connect(model:GetPropertyChangedSignal("Name"), guard(update)); update()
                end
                batching=true
                for _, model in ipairs(folder:GetChildren()) do add(model) end
                batching=false
                folderScope:Connect(folder.ChildAdded, guard(add))
                folderScope:Connect(folder.ChildRemoved, guard(function(model)
                    if modelScopes[model] then modelScopes[model]:Destroy(); modelScopes[model] = nil end
                    if self.models[model.Name] == model then self.models[model.Name] = nil end
                    publish()
                end))
            end
            publish()
        end))
        -- Two updates per second only while enabled. No rendering-frame listeners.
        local function tick()
            local model = self.selected and self.models[self.selected]
            local target = model and (model.PrimaryPart or model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart"))
            local player = services.Players.LocalPlayer
            local character = player and player.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not target or not target:IsA("BasePart") or not root then removeMarker()
            else
                if marker and marker.Adornee ~= target then removeMarker() end
                if not marker then
                    marker = Instance.new("BillboardGui")
                    marker.Name = "NOXCitizenMarker"; marker.Size = UDim2.fromOffset(190, 42)
                    marker.StudsOffset = Vector3.new(0, 3, 0); marker.AlwaysOnTop = false
                    marker.Adornee = target; marker.Parent = services.PlayerGui
                    local label = Instance.new("TextLabel")
                    label.Name = "Label"; label.Size = UDim2.fromScale(1,1); label.BackgroundColor3 = Color3.fromRGB(18,12,28)
                    label.BackgroundTransparency = 0.15; label.TextColor3 = Color3.fromRGB(167,139,250)
                    label.Font = Enum.Font.Gotham; label.TextSize = 14; label.Parent = marker
                end
                local distance = (root.Position - target.Position).Magnitude
                local enabled = distance <= config:Get("markerDistance")
                if marker.Enabled ~= enabled then marker.Enabled=enabled end
                local label = model.Name .. " · " .. math.floor(distance) .. " studs"
                if marker.Label.Text ~= label then marker.Label.Text=label end
            end
            scope:Delay(0.5, guard(tick))
        end
        tick()
        return true
    end, onError)
    return self
end
function Citizens:Select(name)
    if name ~= nil and not self.models[name] then return false end
    self.selected = name; self.Changed:Fire(); return true
end
function Citizens:Destroy() self.feature:Destroy(); self.Changed:Destroy() end
return Citizens

end

factories["game/Identity"] = function()
-- Verified from the user's Roblox share link and public Roblox APIs.
-- Executor version is user-reported, not automatically detected or certified.
return {
    Name = "Brazilian Government Simulator",
    RootPlaceId = 98218294109691,
    UniverseId = 10770901530,
    Creator = "Guanabara Studio",
    ExecutorTarget = "Delta Android 2.747.1486 · informado pelo usuário",
    Page = "https://www.roblox.com/games/98218294109691",
}

end

factories["game/LifeLedger"] = function()
-- Session-local, weak-key identity. Names are never used to deduplicate entities.
local LifeLedger = {}
LifeLedger.__index = LifeLedger
function LifeLedger.new()
    return setmetatable({ entries = setmetatable({}, { __mode = "k" }) }, LifeLedger)
end
function LifeLedger:Observe(entity, alive)
    local state = self.entries[entity]
    if not state then
        state = { life = 1, alive = alive, attempted = false, confirmed = false }
        self.entries[entity] = state
    elseif not state.alive and alive then
        state.life += 1
        state.attempted = false; state.confirmed = false
    end
    state.alive = alive
    return state
end
function LifeLedger:Claim(entity)
    local state = self.entries[entity]
    if not state or not state.alive or state.attempted then return nil end
    state.attempted = true
    return state.life
end
function LifeLedger:Confirm(entity, life)
    local state = self.entries[entity]
    if not state or not state.alive or state.life ~= life or not state.attempted or state.confirmed then return false end
    state.confirmed = true
    return true
end
function LifeLedger:MarkReceived(entity)
    local state = self.entries[entity]
    if state and state.alive then state.attempted = true; state.confirmed = true end
end
function LifeLedger:Export()
    local result={}
    for entity,state in pairs(self.entries) do
        if typeof(entity)=="Instance" and entity.Parent then
            table.insert(result,{entity=entity,life=state.life,alive=state.alive,attempted=state.attempted,confirmed=state.confirmed})
        end
    end
    return result
end
function LifeLedger:Import(snapshot)
    if type(snapshot)~="table" then return end
    for _,item in ipairs(snapshot) do
        if type(item)=="table" and typeof(item.entity)=="Instance" and item.entity:IsA("Model") and item.entity.Parent
            and type(item.life)=="number" and item.life==item.life and item.life>=1 and item.life<=1000000000
            and item.life%1==0 and type(item.alive)=="boolean" and type(item.attempted)=="boolean" and type(item.confirmed)=="boolean" then
            self.entries[item.entity]={life=item.life,alive=item.alive,attempted=item.attempted,confirmed=item.confirmed}
        end
    end
end
function LifeLedger:Destroy() table.clear(self.entries) end
return LifeLedger

end

factories["ui/Icons"] = function()
-- Small native vector icons; no HTTP assets, icon fonts or third-party library.
local Icons = {}
function Icons.Logo(parent)
    -- Native approximation of the mark in the screenshot. LogoImage accepts the official asset.
    local frame=Instance.new("Frame");frame.Size=UDim2.fromOffset(22,22)
    frame.BackgroundColor3=Color3.fromRGB(8,4,15);frame.BorderSizePixel=0;frame.Parent=parent
    local stroke=Instance.new("UIStroke");stroke.Color=Color3.fromRGB(54,25,77);stroke.Thickness=1;stroke.Parent=frame
    for _,p in ipairs({{6,5,6,16},{6,5,15,17},{15,5,15,17},{10,5,17,13}}) do
        local dx,dy=p[3]-p[1],p[4]-p[2]
        local line=Instance.new("Frame");line.BorderSizePixel=0;line.BackgroundColor3=Color3.fromRGB(186,139,250)
        line.AnchorPoint=Vector2.new(0.5,0.5);line.Position=UDim2.fromOffset((p[1]+p[3])/2,(p[2]+p[4])/2)
        line.Size=UDim2.fromOffset(math.sqrt(dx*dx+dy*dy),1.5);line.Rotation=math.deg(math.atan2(dy,dx));line.Parent=frame
    end
    return frame
end
local paths = {
    home = {{3,9,10,3},{10,3,17,9},{4,8,4,18},{4,18,16,18},{16,18,16,8},{8,18,8,12},{8,12,12,12},{12,12,12,18}},
    citizens = {{5,11,2,17},{2,17,12,17},{12,17,10,11},{14,10,18,16},{18,16,15,16}},
    campaign = {{3,18,3,13},{8,18,8,9},{13,18,13,5},{18,18,18,2}},
    settings = {{3,5,17,5},{3,10,17,10},{3,15,17,15},{7,2,7,8},{13,7,13,13},{6,12,6,18}},
    diagnostic = {{2,11,6,11},{6,11,9,3},{9,3,12,17},{12,17,15,9},{15,9,19,9}},
    search = {{12,12,18,18}},
    key = {{9,11,3,17},{3,17,3,19},{3,19,6,19},{6,16,8,16}},
    close = {{4,4,16,16},{4,16,16,4}},
    resize = {{8,18,18,8},{13,18,18,13}},
}
function Icons.Draw(parent, name, color)
    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(20,20); frame.BackgroundTransparency = 1; frame.Parent = parent
    local function line(x1,y1,x2,y2)
        local dx,dy=x2-x1,y2-y1
        local part=Instance.new("Frame"); part.BorderSizePixel=0; part.BackgroundColor3=color
        part.AnchorPoint=Vector2.new(0.5,0.5); part.Position=UDim2.fromOffset((x1+x2)/2,(y1+y2)/2)
        part.Size=UDim2.fromOffset(math.sqrt(dx*dx+dy*dy),1.5); part.Rotation=math.deg(math.atan2(dy,dx)); part.Parent=frame
    end
    for _,p in ipairs(paths[name] or paths.diagnostic) do line(table.unpack(p)) end
    local function circle(x,y,size)
        local c=Instance.new("Frame"); c.Size=UDim2.fromOffset(size,size); c.Position=UDim2.fromOffset(x,y)
        c.BackgroundTransparency=1; c.Parent=frame
        local r=Instance.new("UICorner"); r.CornerRadius=UDim.new(1,0); r.Parent=c
        local s=Instance.new("UIStroke"); s.Color=color; s.Thickness=1.5; s.Parent=c
    end
    if name=="search" then circle(2,2,12)
    elseif name=="key" then circle(9,2,9)
    elseif name=="citizens" then circle(4,3,6); circle(13,4,4) end
    return frame
end
return Icons

end

factories["ui/Library"] = function()
local Scope = requireModule("core/Scope")
local Theme = requireModule("ui/Theme")
local Icons = requireModule("ui/Icons")
local Library = { Version = "1.1.1" }
local Window = {}; Window.__index = Window
local Page = {}; Page.__index = Page
local Control = {}; Control.__index = Control
local keyNames = {}
for _,key in ipairs(Enum.KeyCode:GetEnumItems()) do keyNames[key.Name]=true end

local function new(class, props, parent)
    local object = Instance.new(class)
    for key,value in pairs(props or {}) do object[key]=value end
    object.Parent=parent
    return object
end
local function round(object, radius)
    new("UICorner",{CornerRadius=UDim.new(0,radius or 9)},object)
end
local function text(parent, value, size, color, props)
    local p = {Text=tostring(value),Font=Enum.Font.Gotham,TextSize=size or 14,TextColor3=color or Theme.Text,
        BackgroundTransparency=1,BorderSizePixel=0,TextXAlignment=Enum.TextXAlignment.Left,
        TextYAlignment=Enum.TextYAlignment.Center,TextWrapped=true,Size=UDim2.fromScale(1,1)}
    for key,v in pairs(props or {}) do p[key]=v end
    return new("TextLabel",p,parent)
end
local function button(parent,value,props)
    local p={Text=value,Font=Enum.Font.Gotham,TextSize=14,TextColor3=Theme.Text,BackgroundColor3=Theme.Component,
        BorderSizePixel=0,AutoButtonColor=false,TextWrapped=true,Size=UDim2.fromOffset(100,44)}
    for key,v in pairs(props or {}) do p[key]=v end
    local b=new("TextButton",p,parent);round(b,8);return b
end
local function scroll(parent,props)
    local p={BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=3,ScrollBarImageColor3=Theme.Border,
        CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollingDirection=Enum.ScrollingDirection.Y,
        Size=UDim2.fromScale(1,1)}
    for k,v in pairs(props or {}) do p[k]=v end
    local object=new("ScrollingFrame",p,parent)
    new("UIListLayout",{Padding=UDim.new(0,10),SortOrder=Enum.SortOrder.LayoutOrder},object)
    new("UIPadding",{PaddingTop=UDim.new(0,12),PaddingBottom=UDim.new(0,16),PaddingLeft=UDim.new(0,12),PaddingRight=UDim.new(0,12)},object)
    return object
end
function Window:Call(fn,...)
    if not fn or not self.scope.alive then return true end
    local ok,err=xpcall(fn,debug.traceback,...)
    if not ok then
        if self.options.OnError then self.options.OnError("ui-callback",tostring(err)) end
        self:Notify("Falha na ação. Consulte Diagnóstico.")
    end
    return ok
end
local function createWindow(options, initialized)
    options=options or {}
    assert(typeof(options.Parent)=="Instance","Provide a writable PlayerGui parent")
    local self=setmetatable({options=options,pages={},pageOrder={},index={},controls={},width=800,height=550,
        minimized=false,scope=Scope.new(options.OnError),active=nil,query="",modal=nil},Window)
    initialized(self)
    self.gui=new("ScreenGui",{Name="NOXHub",ResetOnSpawn=false,IgnoreGuiInset=false,DisplayOrder=80,ZIndexBehavior=Enum.ZIndexBehavior.Sibling},options.Parent)
    self.scope:Give(self.gui)
    self.root=new("Frame",{Name="SafeBounds",BackgroundTransparency=1,Size=UDim2.fromScale(1,1)},self.gui)
    self.tooltip=text(self.root,"",12,Theme.Text,{Visible=false,BackgroundColor3=Theme.Component,BackgroundTransparency=0,Size=UDim2.fromOffset(210,44),ZIndex=25});round(self.tooltip,6)
    self.frame=new("Frame",{Name="Window",BackgroundColor3=Theme.Background,BorderSizePixel=0,Size=UDim2.fromOffset(800,550)},self.root);round(self.frame,18)
    self.scale=new("UIScale",{Scale=1},self.frame)
    self.top=new("Frame",{BackgroundTransparency=1,Size=UDim2.new(1,0,0,44),Active=true},self.frame)
    for i,color in ipairs({Theme.Red,Theme.Yellow,Theme.Green}) do
        local hit=button(self.top,"",{BackgroundTransparency=1,Size=UDim2.fromOffset(24,44),Position=UDim2.fromOffset(12+(i-1)*24,0)})
        local dot=new("Frame",{BackgroundColor3=color,BorderSizePixel=0,Size=UDim2.fromOffset(14,14),Position=UDim2.fromOffset(5,15)},hit);round(dot,7)
        local tips={"Encerrar NOX HUB","Minimizar","Ajustar à tela"};self:Tooltip(hit,tips[i],self.scope)
        self.scope:Connect(hit.Activated,function()
            if i==1 then self:Confirm("Encerrar NOX HUB?","Os observadores e recursos locais serão desligados.",function() self:Call(options.OnClose) end)
            elseif i==2 then self:Minimize(true)
            else self.width=800;self.height=550;self:Layout(true) end
        end)
    end
    if options.LogoImage then
        new("ImageLabel",{Image=options.LogoImage,BackgroundTransparency=1,Size=UDim2.fromOffset(22,22),Position=UDim2.fromOffset(98,11)},self.top)
    else
        local logo=Icons.Logo(self.top);logo.Position=UDim2.fromOffset(98,11)
    end
    text(self.top,"NOX HUB",14,Theme.Text,{Position=UDim2.fromOffset(138,7),Size=UDim2.new(1,-150,0,18)})
    self.subtitle=text(self.top,options.GameName or "Campanha eleitoral",12,Theme.Muted,{Position=UDim2.fromOffset(138,24),Size=UDim2.new(1,-150,0,16),TextWrapped=false,TextTruncate=Enum.TextTruncate.AtEnd})
    self:Tooltip(self.subtitle,options.GameName or "Campanha eleitoral",self.scope)
    self.sidebar=new("Frame",{BackgroundColor3=Theme.Sidebar,BorderSizePixel=0,Position=UDim2.fromOffset(0,44),Size=UDim2.new(0,207,1,-44)},self.frame);round(self.sidebar,10)
    self.search=new("TextBox",{Name="Search",Text="",PlaceholderText="Search",PlaceholderColor3=Theme.Muted,Font=Enum.Font.Gotham,
        TextSize=14,TextColor3=Theme.Text,ClearTextOnFocus=false,TextXAlignment=Enum.TextXAlignment.Left,
        BackgroundColor3=Theme.Background,BorderSizePixel=0,Position=UDim2.fromOffset(8,0),Size=UDim2.new(1,-16,0,40)},self.sidebar);round(self.search,12)
    new("UIPadding",{PaddingLeft=UDim.new(0,38),PaddingRight=UDim.new(0,8)},self.search)
    self.searchIcon=Icons.Draw(self.sidebar,"search",Theme.Purple);self.searchIcon.Position=UDim2.fromOffset(20,10)
    self.searchCompact=button(self.sidebar,"",{Position=UDim2.fromOffset(4,0),Size=UDim2.fromOffset(44,44),BackgroundTransparency=1,Visible=false})
    local si=Icons.Draw(self.searchCompact,"search",Theme.Purple);si.Position=UDim2.fromOffset(12,12)
    self.scope:Connect(self.searchCompact.Activated,function() self.searchOverlay.Visible=true;self.overlayInput:CaptureFocus() end)
    self.nav=scroll(self.sidebar,{Position=UDim2.fromOffset(0,46),Size=UDim2.new(1,0,1,-46)})
    self.content=new("Frame",{BackgroundColor3=Theme.Main,BorderSizePixel=0,Position=UDim2.fromOffset(207,44),Size=UDim2.new(1,-215,1,-44)},self.frame);round(self.content,10)
    self.searchResults=scroll(self.content,{Visible=false})
    self.searchOverlay=new("Frame",{Visible=false,BackgroundColor3=Theme.Main,BorderSizePixel=0,Size=UDim2.new(1,0,0,52),ZIndex=7},self.content)
    self.overlayInput=new("TextBox",{Text="",PlaceholderText="Buscar recursos…",ClearTextOnFocus=false,Font=Enum.Font.Gotham,
        TextSize=14,TextColor3=Theme.Text,BackgroundColor3=Theme.Component,BorderSizePixel=0,
        Position=UDim2.fromOffset(8,4),Size=UDim2.new(1,-56,0,44),ZIndex=8},self.searchOverlay);round(self.overlayInput,8)
    local done=button(self.searchOverlay,"×",{Position=UDim2.new(1,-44,0,4),Size=UDim2.fromOffset(40,44),ZIndex=8})
    self.scope:Connect(done.Activated,function() self.overlayInput.Text="";self.searchOverlay.Visible=false end)
    self.scope:Connect(self.search:GetPropertyChangedSignal("Text"),function() self:Search(self.search.Text) end)
    self.scope:Connect(self.overlayInput:GetPropertyChangedSignal("Text"),function() self:Search(self.overlayInput.Text) end)
    self.reopen=button(self.root,"NOX",{Visible=false,Size=UDim2.fromOffset(56,48),Position=UDim2.fromOffset(12,70),TextColor3=Theme.Purple})
    self.scope:Connect(self.reopen.Activated,function() self:Minimize(false) end)
    self.resize=button(self.frame,"",{BackgroundTransparency=1,Size=UDim2.fromOffset(44,44),Position=UDim2.new(1,-44,1,-44),ZIndex=4})
    local ri=Icons.Draw(self.resize,"resize",Theme.Purple);ri.Position=UDim2.fromOffset(20,20)
    self.toast=button(self.root,"",{Visible=false,BackgroundColor3=Theme.Component,Size=UDim2.fromOffset(320,68),AnchorPoint=Vector2.new(1,1),Position=UDim2.new(1,-12,1,-12),TextWrapped=true,ZIndex=20})
    self.scope:Connect(self.toast.Activated,function() self.toast.Visible=false end)
    self:BindPointer(self.top,"move"); self:BindPointer(self.resize,"resize")
    self.scope:Connect(self.root:GetPropertyChangedSignal("AbsoluteSize"),function() self:Layout(false) end)
    self:Layout(true)
    return self
end
function Library.Create(options)
    local pending
    local ok,result=xpcall(createWindow,debug.traceback,options,function(window) pending=window end)
    if not ok then
        if pending then pending.scope:Destroy() end
        error(result,2)
    end
    return result
end
function Window:Tooltip(object,message,scope)
    if not self.tooltip then return end
    scope=scope or self.scope
    scope:Connect(object.MouseEnter,function()
        self.tooltip.Text=message
        local p=object.AbsolutePosition-self.root.AbsolutePosition
        self.tooltip.Position=UDim2.fromOffset(math.clamp(p.X,0,math.max(0,self.root.AbsoluteSize.X-210)),math.max(0,p.Y-46))
        self.tooltip.Visible=true
    end)
    scope:Connect(object.MouseLeave,function() self.tooltip.Visible=false end)
end
function Window:BindPointer(object,mode)
    local inputService=game:GetService("UserInputService")
    local active,start,origin,size
    self.scope:Connect(object.InputBegan,function(input)
        if input.UserInputType~=Enum.UserInputType.MouseButton1 and input.UserInputType~=Enum.UserInputType.Touch then return end
        active=input;start=input.Position;origin=self.frame.Position;size=Vector2.new(self.width,self.height)
    end)
    self.scope:Connect(inputService.InputChanged,function(input)
        if not active then return end
        if input~=active and input.UserInputType~=Enum.UserInputType.MouseMovement then return end
        local delta=input.Position-start
        if mode=="move" then
            self.frame.Position=UDim2.fromOffset(origin.X.Offset+delta.X,origin.Y.Offset+delta.Y)
            self:ClampPosition()
        else
            self.width=math.max(320,size.X+delta.X/self.scale.Scale)
            self.height=math.max(300,size.Y+delta.Y/self.scale.Scale); self:Layout(false)
        end
    end)
    self.scope:Connect(inputService.InputEnded,function(input)
        if input==active or (active and input.UserInputType==Enum.UserInputType.MouseButton1) then active=nil end
    end)
end
function Window:ClampPosition()
    local bounds=self.root.AbsoluteSize
    local size=Vector2.new(self.width*self.scale.Scale,self.height*self.scale.Scale)
    self.frame.Position=UDim2.fromOffset(math.clamp(self.frame.Position.X.Offset,0,math.max(0,bounds.X-size.X)),math.clamp(self.frame.Position.Y.Offset,0,math.max(0,bounds.Y-size.Y)))
end
function Window:Layout(center)
    if not self.scope.alive then return end
    local bounds=self.root.AbsoluteSize
    if bounds.X<1 or bounds.Y<1 then return end
    local preferred=self.options.Scale or 1
    -- Keep a 320x300 logical minimum; only tiny viewports shrink below intended touch size.
    local s=math.min(preferred,bounds.X/320,bounds.Y/300)
    self.scale.Scale=s
    self.width=math.min(self.width,math.max(320,(bounds.X-8)/s))
    self.height=math.min(self.height,math.max(300,(bounds.Y-8)/s))
    self.frame.Size=UDim2.fromOffset(self.width,self.height)
    local compact=self.options.Compact or self.width<600
    local sidebar=compact and 52 or 207
    local navPadding=self.nav:FindFirstChildOfClass("UIPadding")
    navPadding.PaddingLeft=UDim.new(0,compact and 4 or 12);navPadding.PaddingRight=UDim.new(0,compact and 4 or 12)
    self.sidebar.Size=UDim2.new(0,sidebar,1,-44)
    self.content.Position=UDim2.fromOffset(sidebar,44);self.content.Size=UDim2.new(1,-sidebar-8,1,-44)
    self.search.Visible=not compact;self.searchIcon.Visible=not compact;self.searchCompact.Visible=compact
    for _,id in ipairs(self.pageOrder) do
        local page=self.pages[id];page.navLabel.Visible=not compact
        page.navIcon.Position=UDim2.fromOffset(compact and 4 or 6,12)
    end
    if center then self.frame.Position=UDim2.fromOffset(math.max(0,(bounds.X-self.width*s)/2),math.max(0,(bounds.Y-self.height*s)/2)) end
    self:ClampPosition()
    self.toast.Size=UDim2.fromOffset(math.min(320,bounds.X-16),68)
end
function Window:Minimize(value)
    self.minimized=value;self.frame.Visible=not value;self.reopen.Visible=value;self.tooltip.Visible=false
end
function Window:Notify(message)
    if self.options.Notifications==false then return end
    self.toast.Text=tostring(message):sub(1,240);self.toast.Visible=true
    if self.toastCancel then self.toastCancel() end
    self.toastCancel=self.scope:Delay(5,function() self.toast.Visible=false;self.toastCancel=nil end)
end
function Window:Confirm(title,message,callback)
    if self.modal then self.modal:Destroy() end
    local modal=self.scope:Child();self.modal=modal
    local shade=new("TextButton",{Text="",AutoButtonColor=false,BackgroundColor3=Theme.Background,BackgroundTransparency=0.15,BorderSizePixel=0,Size=UDim2.fromScale(1,1),ZIndex=30},self.root);modal:Give(shade)
    local box=new("Frame",{BackgroundColor3=Theme.Main,BorderSizePixel=0,Size=UDim2.new(0.9,0,0,220),Position=UDim2.fromScale(0.5,0.5),AnchorPoint=Vector2.new(0.5,0.5),ZIndex=31},shade);round(box,12)
    new("UISizeConstraint",{MaxSize=Vector2.new(410,240)},box)
    text(box,title,18,Theme.Text,{Position=UDim2.fromOffset(16,12),Size=UDim2.new(1,-32,0,48),ZIndex=32})
    text(box,message,14,Theme.Muted,{Position=UDim2.fromOffset(16,64),Size=UDim2.new(1,-32,0,80),ZIndex=32})
    local cancel=button(box,"Cancelar",{Position=UDim2.new(0,12,1,-58),Size=UDim2.new(0.5,-18,0,44),ZIndex=32})
    local accept=button(box,"Confirmar",{Position=UDim2.new(0.5,6,1,-58),Size=UDim2.new(0.5,-18,0,44),BackgroundColor3=Theme.Accent,ZIndex=32})
    local function close() modal:Destroy();if self.modal==modal then self.modal=nil end end
    modal:Connect(cancel.Activated,close)
    modal:Connect(accept.Activated,function() close();self:Call(callback) end)
end
function Window:RegisterPage(id,label,icon,factory)
    assert(not self.pages[id],"Duplicate page id")
    local page=setmetatable({window=self,id=id,title=label,factory=factory,scope=self.scope:Child(),built=false},Page)
    local nav=button(self.nav,"",{Size=UDim2.new(1,0,0,44),BackgroundTransparency=1,LayoutOrder=#self.pageOrder})
    page.nav=nav;page.navIcon=Icons.Draw(nav,icon,Theme.Purple);page.navIcon.Position=UDim2.fromOffset(6,12)
    page.navLabel=text(nav,label,13,Theme.Muted,{Position=UDim2.fromOffset(34,0),Size=UDim2.new(1,-38,1,0)})
    page.scope:Give(nav);page.scope:Connect(nav.Activated,function() self:Navigate(id) end);self:Tooltip(nav,label,page.scope)
    self.pages[id]=page;table.insert(self.pageOrder,id);self:Layout(false)
    return page
end
function Window:Index(pageId,id,title,keywords)
    table.insert(self.index,{page=pageId,id=id,title=title,search=string.lower(title.." "..(keywords or ""))})
end
function Window:Navigate(id,controlId)
    local page=self.pages[id];if not page then return false end
    self.searchOverlay.Visible=false
    if not page.built then
        page.frame=scroll(self.content,{Visible=false});page.scope:Give(page.frame)
        page.built=true
        page.heading=text(page.frame,page.title,20,Theme.Text,{Size=UDim2.new(1,0,0,40),LayoutOrder=-100})
        self:Call(page.factory,page)
    end
    self.query="";self.searchResults.Visible=false;self.search.Text="";self.overlayInput.Text=""
    for _,pid in ipairs(self.pageOrder) do
        local p=self.pages[pid]
        if p.frame then p.frame.Visible=pid==id end
        p.nav.BackgroundTransparency=pid==id and 0 or 1;p.navLabel.TextColor3=pid==id and Theme.Text or Theme.Muted
    end
    self.active=id
    self:Call(page.OnSelected,page)
    if controlId then
        local control=self.controls[controlId]
        if control then
            local target=control.frame.AbsolutePosition.Y-page.frame.AbsolutePosition.Y+page.frame.CanvasPosition.Y-12
            page.frame.CanvasPosition=Vector2.new(0,math.max(0,target));control:Flash()
        end
    end
    return true
end
function Page:Update(options)
    if options.title then
        self.title=options.title;self.navLabel.Text=options.title
        if self.heading then self.heading.Text=options.title end
    end
    if options.callback then self.OnSelected=options.callback end
end
function Page:SetActive() return self.window:Navigate(self.id) end
function Page:Get() return self.window.active==self.id end
function Page:Destroy()
    local window=self.window
    if not window.pages[self.id] then return end
    self.scope:Destroy();window.pages[self.id]=nil
    local at=table.find(window.pageOrder,self.id);if at then table.remove(window.pageOrder,at) end
    for index=#window.index,1,-1 do if window.index[index].page==self.id then table.remove(window.index,index) end end
    if window.active==self.id then window.active=nil;if window.pageOrder[1] then window:Navigate(window.pageOrder[1]) end end
end
function Window:Search(query)
    query=string.lower(query:sub(1,80)):match("^%s*(.-)%s*$")
    if query==self.query then return end
    self.query=query
    if self.resultScope then self.resultScope:Destroy() end
    self.resultScope=self.scope:Child()
    local searching=#query>0
    for _,p in pairs(self.pages) do if p.frame then p.frame.Visible=not searching and p.id==self.active end end
    self.searchResults.Visible=searching
    self.searchResults.Position=UDim2.fromOffset(0,self.searchOverlay.Visible and 54 or 0)
    self.searchResults.Size=UDim2.new(1,0,1,self.searchOverlay.Visible and -54 or 0)
    if not searching then return end
    local count=0
    for _,entry in ipairs(self.index) do
        if string.find(entry.search,query,1,true) then
            count+=1
            local result=button(self.searchResults,self.pages[entry.page].title.." · "..entry.title,{Size=UDim2.new(1,0,0,54),TextWrapped=true})
            self.resultScope:Give(result);self.resultScope:Connect(result.Activated,function() self:Navigate(entry.page,entry.id) end)
            if count>=30 then break end
        end
    end
    if count==0 then
        local empty=text(self.searchResults,"Nenhum recurso encontrado.",14,Theme.Muted,{Size=UDim2.new(1,0,0,60)})
        self.resultScope:Give(empty)
    end
end
function Window:Destroy()
    if not self.scope.alive then return end
    self.scope:Destroy();table.clear(self.controls);table.clear(self.index);table.clear(self.pages);table.clear(self.pageOrder)
end

function Page:Section(title,description,callback)
    local frame=new("Frame",{BackgroundTransparency=1,AutomaticSize=Enum.AutomaticSize.Y,Size=UDim2.new(1,0,0,42)},self.frame)
    text(frame,title,15,Theme.Purple,{Size=UDim2.new(1,0,0,32)})
    if description then text(frame,description,12,Theme.Muted,{Position=UDim2.fromOffset(0,34),Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y}) end
    local section={frame=frame,scope=self.scope:Child(),value=title};section.scope:Give(frame)
    local window=self.window
    function section:Set(value,silent)
        self.value=tostring(value);self.frame:FindFirstChildOfClass("TextLabel").Text=self.value
        if not silent then window:Call(callback,self.value,self) end
    end
    function section:Get() return self.value end
    function section:Update(options) self:Set(type(options)=="table" and options.title or options,true) end
    function section:Destroy() self.scope:Destroy() end
    return section
end
function Page:Row(id,title,height,callback)
    assert(not self.window.controls[id],"Duplicate control id: "..id)
    local control=setmetatable({window=self.window,page=self,id=id,value=nil,callback=callback,enabled=true,scope=self.scope:Child()},Control)
    control.frame=new("Frame",{Name=id,BackgroundColor3=Theme.Component,BorderSizePixel=0,Size=UDim2.new(1,0,0,height or 76)},self.frame);round(control.frame,8)
    control.scope:Give(control.frame)
    control.label=text(control.frame,title,14,Theme.Text,{Position=UDim2.fromOffset(12,4),Size=UDim2.new(1,-24,0,34)})
    control.title=title;self.window.controls[id]=control
    control.scope:Give(function() self.window.controls[id]=nil end)
    return control
end
function Control:Emit(value)
    if self.enabled and self.scope.alive then self.window:Call(self.callback,value,self) end
end
function Control:SetEnabled(value)
    self.enabled=value==true
    self.label.TextColor3=self.enabled and Theme.Text or Theme.Muted
    if self.input and self.input:IsA("GuiButton") then self.input.Active=self.enabled;self.input.Selectable=self.enabled end
end
function Control:Update(options)
    if options.title then self.title=options.title;self.label.Text=options.title end
    if options.enabled~=nil then self:SetEnabled(options.enabled) end
    if options.value~=nil and self.Set then self:Set(options.value,true) end
end
function Control:Flash()
    self.frame.BackgroundColor3=Theme.Border
    if self.flashCancel then self.flashCancel() end
    self.flashCancel=self.scope:Delay(1,function() self.frame.BackgroundColor3=Theme.Component end)
end
function Control:Destroy() self.scope:Destroy() end
function Control:Get() return self.value end

function Page:Button(id,title,caption,callback)
    local c=self:Row(id,title,94,callback)
    c.input=button(c.frame,caption or "Executar",{Position=UDim2.fromOffset(10,40),Size=UDim2.new(1,-20,0,44)})
    c.scope:Connect(c.input.Activated,function() c:Emit() end)
    function c:Set(value,silent) self.value=value;self.input.Text=tostring(value);if not silent then self:Emit(value) end end
    return c
end
function Page:Toggle(id,title,initial,callback)
    local c=self:Row(id,title,70,callback)
    c.label.Size=UDim2.new(1,-102,1,-8)
    c.input=button(c.frame,"",{Position=UDim2.new(1,-86,0.5,-22),Size=UDim2.fromOffset(76,44)})
    local track=new("Frame",{BorderSizePixel=0,Position=UDim2.fromOffset(10,9),Size=UDim2.fromOffset(56,26)},c.input);round(track,13)
    local dot=new("Frame",{BorderSizePixel=0,BackgroundColor3=Theme.Text,Size=UDim2.fromOffset(20,20)},track);round(dot,10)
    function c:Set(value,silent)
        assert(type(value)=="boolean","Toggle requires boolean")
        local changed=self.value~=value;self.value=value
        track.BackgroundColor3=value and Theme.Accent or Theme.Border;dot.Position=UDim2.fromOffset(value and 33 or 3,3)
        if changed and not silent then self:Emit(value) end
    end
    c.scope:Connect(c.input.Activated,function() if c.enabled then c:Set(not c.value) end end);c:Set(initial==true,true);return c
end
function Page:Slider(id,title,min,max,step,initial,callback)
    assert(max>min and step>0,"Invalid slider range")
    local c=self:Row(id,title,102,callback)
    c.label.Size=UDim2.new(1,-90,0,34)
    local valueLabel=text(c.frame,"",13,Theme.Purple,{Position=UDim2.new(1,-80,0,4),Size=UDim2.fromOffset(68,34),TextXAlignment=Enum.TextXAlignment.Right})
    local bar=button(c.frame,"",{Position=UDim2.fromOffset(12,42),Size=UDim2.new(1,-24,0,44),BackgroundTransparency=1})
    c.input=bar
    local track=new("Frame",{Position=UDim2.new(0,0,0.5,-3),Size=UDim2.new(1,0,0,6),BackgroundColor3=Theme.Border,BorderSizePixel=0},bar);round(track,3)
    local fill=new("Frame",{Size=UDim2.fromScale(0,1),BackgroundColor3=Theme.Accent,BorderSizePixel=0},track);round(fill,3)
    local thumb=new("Frame",{AnchorPoint=Vector2.new(0.5,0.5),Size=UDim2.fromOffset(18,18),BackgroundColor3=Theme.Purple,BorderSizePixel=0,Position=UDim2.fromScale(0,0.5)},track);round(thumb,9)
    function c:Set(value,silent)
        assert(type(value)=="number" and value==value,"Invalid slider value")
        value=math.clamp(min+math.floor((value-min)/step+0.5)*step,min,max)
        local changed=self.value~=value;self.value=value
        local ratio=(value-min)/(max-min);fill.Size=UDim2.fromScale(ratio,1);thumb.Position=UDim2.fromScale(ratio,0.5)
        valueLabel.Text=string.format("%.2f",value):gsub("%.?0+$","")
        if changed and not silent then self:Emit(value) end
    end
    local service=game:GetService("UserInputService");local active
    local function move(input)
        if c.enabled and bar.AbsoluteSize.X>0 then c:Set(min+math.clamp((input.Position.X-bar.AbsolutePosition.X)/bar.AbsoluteSize.X,0,1)*(max-min)) end
    end
    c.scope:Connect(bar.InputBegan,function(input)
        if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then active=input;move(input) end
    end)
    c.scope:Connect(service.InputChanged,function(input) if active and (input==active or input.UserInputType==Enum.UserInputType.MouseMovement) then move(input) end end)
    c.scope:Connect(service.InputEnded,function(input) if input==active or input.UserInputType==Enum.UserInputType.MouseButton1 then active=nil end end)
    c.scope:Connect(bar.SelectionGained,function() bar.BackgroundTransparency=0.6 end)
    c.scope:Connect(bar.SelectionLost,function() bar.BackgroundTransparency=1 end)
    c.scope:Connect(bar.InputBegan,function(input)
        if input.KeyCode==Enum.KeyCode.Left then c:Set(c.value-step) elseif input.KeyCode==Enum.KeyCode.Right then c:Set(c.value+step) end
    end)
    c:Set(initial,true);return c
end
function Page:TextInput(id,title,initial,callback)
    local c=self:Row(id,title,98,callback)
    c.input=new("TextBox",{Text=tostring(initial or ""),Font=Enum.Font.Gotham,TextSize=14,TextColor3=Theme.Text,
        BackgroundColor3=Theme.Background,BorderSizePixel=0,ClearTextOnFocus=false,Position=UDim2.fromOffset(10,42),Size=UDim2.new(1,-20,0,44)},c.frame);round(c.input,7)
    function c:Set(value,silent)
        value=tostring(value):sub(1,256);local changed=self.value~=value;self.value=value;self.input.Text=value
        if changed and not silent then self:Emit(value) end
    end
    c.scope:Connect(c.input.FocusLost,function() if c.enabled then c:Set(c.input.Text) else c.input.Text=c.value end end)
    c:Set(initial or "",true);return c
end
function Page:Dropdown(id,title,options,initial,callback,multiple)
    local c=self:Row(id,title,98,callback);c.options={};c.open=false
    c.input=button(c.frame,"",{Position=UDim2.fromOffset(10,42),Size=UDim2.new(1,-20,0,44),TextTruncate=Enum.TextTruncate.AtEnd,TextWrapped=false})
    local list=scroll(c.frame,{Position=UDim2.fromOffset(10,92),Size=UDim2.new(1,-20,0,192),Visible=false,BackgroundColor3=Theme.Background,BackgroundTransparency=0});round(list,7)
    local function summary()
        c.input.Text=multiple and (#c.value>0 and table.concat(c.value,", ") or "Selecionar…") or (c.value or "Selecionar…")
    end
    function c:Set(value,silent)
        local allowed={};for _,v in ipairs(self.options) do allowed[v]=true end
        if multiple then
            assert(type(value)=="table","Multi-select requires array")
            local out,seen={},{}
            for _,v in ipairs(value) do if allowed[v] and not seen[v] then seen[v]=true;table.insert(out,v) end end
            self.value=out
        else
            if value~=nil and not allowed[value] then return false end
            self.value=value
        end
        summary()
        if self.optionButtons then
            for name,b in pairs(self.optionButtons) do
                local selected=multiple and table.find(self.value,name) or self.value==name
                b.TextColor3=selected and Theme.Purple or Theme.Text
            end
        end
        if not silent then self:Emit(multiple and table.clone(self.value) or self.value) end
        return true
    end
    function c:SetOptions(values)
        local nextOptions,seen={},{}
        for _,v in ipairs(values) do if type(v)=="string" and not seen[v] then seen[v]=true;table.insert(nextOptions,v) end end
        self.options=nextOptions
        if self.listScope then self.listScope:Destroy() end
        self.listScope=self.scope:Child();self.optionButtons={}
        for _,value in ipairs(self.options) do
            local b=button(list,value,{Size=UDim2.new(1,0,0,44),TextTruncate=Enum.TextTruncate.AtEnd,TextWrapped=false})
            self.listScope:Give(b);self.optionButtons[value]=b
            self.listScope:Connect(b.Activated,function()
                if not self.enabled then return end
                if multiple then
                    local nextValue=table.clone(self.value);local index=table.find(nextValue,value)
                    if index then table.remove(nextValue,index) else table.insert(nextValue,value) end
                    self:Set(nextValue)
                else self:Set(value);self.open=false;list.Visible=false;self.frame.Size=UDim2.new(1,0,0,98) end
            end)
        end
        if multiple then self:Set(self.value or {},true)
        else if self.value and not seen[self.value] then self.value=nil end;summary() end
    end
    c.scope:Connect(c.input.Activated,function()
        if not c.enabled then return end
        c.open=not c.open;list.Visible=c.open;c.frame.Size=UDim2.new(1,0,0,c.open and 296 or 98)
    end)
    c.value=multiple and {} or nil;c:SetOptions(options);c:Set(initial,true);return c
end
function Page:MultiSelect(id,title,options,initial,callback) return self:Dropdown(id,title,options,initial or {},callback,true) end
function Page:Keybind(id,title,initial,callback)
    local c=self:Row(id,title,94,callback)
    c.input=button(c.frame,initial,{Position=UDim2.fromOffset(10,40),Size=UDim2.new(1,-20,0,44)})
    c.capturing=false;c.value=initial
    local service=game:GetService("UserInputService")
    c.scope:Connect(c.input.Activated,function()
        if c.enabled then c.capturing=true;c.input.Text="Pressione uma tecla · Esc cancela" end
    end)
    function c:Set(value,silent)
        assert(type(value)=="string" and keyNames[value] and value~="Unknown","Invalid key code")
        self.value=value;self.input.Text=value;self.capturing=false
        if not silent then self:Emit(value) end
    end
    c.scope:Connect(service.InputBegan,function(input,processed)
        if not c.capturing or input.UserInputType~=Enum.UserInputType.Keyboard then return end
        if input.KeyCode==Enum.KeyCode.Escape then c.capturing=false;c.input.Text=c.value;return end
        if processed and service:GetFocusedTextBox() then return end
        c:Set(input.KeyCode.Name)
    end)
    return c
end
function Page:Status(id,title,value,callback)
    local c=self:Row(id,title,98,callback)
    c.frame.AutomaticSize=Enum.AutomaticSize.Y
    c.detail=text(c.frame,value,13,Theme.Muted,{Position=UDim2.fromOffset(12,40),Size=UDim2.new(1,-24,0,0),AutomaticSize=Enum.AutomaticSize.Y})
    function c:Set(nextValue,silent)
        self.value=tostring(nextValue);self.detail.Text=self.value
        if not silent then self:Emit(self.value) end
    end
    c:Set(value,true);return c
end
function Page:Progress(id,title,value,callback)
    local c=self:Row(id,title,86,callback)
    local track=new("Frame",{BorderSizePixel=0,BackgroundColor3=Theme.Border,Position=UDim2.fromOffset(12,54),Size=UDim2.new(1,-24,0,8)},c.frame);round(track,4)
    local fill=new("Frame",{BorderSizePixel=0,BackgroundColor3=Theme.Purple,Size=UDim2.fromScale(0,1)},track);round(fill,4)
    function c:Set(nextValue,silent)
        assert(type(nextValue)=="number" and nextValue==nextValue,"Invalid progress")
        self.value=math.clamp(nextValue,0,1);fill.Size=UDim2.fromScale(self.value,1)
        self.label.Text=self.title.." · "..math.floor(self.value*100).."%"
        if not silent then self:Emit(self.value) end
    end
    c:Set(value or 0,true);return c
end
return Library

end

factories["ui/Theme"] = function()
return {
    Background = Color3.fromRGB(5,5,5), Sidebar = Color3.fromRGB(8,7,9), Main = Color3.fromRGB(18,12,28),
    Component = Color3.fromRGB(27,19,39), Purple = Color3.fromRGB(167,139,250), Accent = Color3.fromRGB(124,58,237),
    Text = Color3.fromRGB(245,245,245), Muted = Color3.fromRGB(150,147,157), Border = Color3.fromRGB(37,27,50),
    Red = Color3.fromRGB(255,95,87), Yellow = Color3.fromRGB(254,188,46), Green = Color3.fromRGB(40,200,64),
}

end

return requireModule("App").Start(NOX_OPTIONS)
