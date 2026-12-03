NOX HUB 1.1.1 — Brazilian Government Simulator

Use o loader curto de loader.lua no Delta dentro do jogo.
O script integrado completo permanece legível em nox.lua.

PRINCIPAL: AUTO FAMA
Abra Auto Fama > Andar e conversar automaticamente.
Caminha normalmente até os cidadãos e inicia uma interação por vida observada.
Confirma o ganho por SupportGained; não insiste no mesmo NPC sem confirmação.
A regra usa instâncias, então NPCs de mesmo nome são tratados separadamente.
As exclusões sobrevivem a desligar/ligar e à reexecução com a NOX ainda aberta.
Encerramento completo e mudanças de instância por streaming limitam essa memória.

Se não andar/interagir, envie uma captura de Estado e Interação encontrada
na aba Auto Fama. Inspecionar NPCs mostra as dependências encontradas no cliente.
É necessário haver Humanoid e ProximityPrompt de conversa; outras interações
não são inventadas a partir de um nome de RemoteEvent.

Outros recursos: biblioteca visual, pesquisa, perfis, diagnóstico, histórico
local de apoio e marcador local de cidadão. Todos iniciam desligados.

40 testes passaram na simulação; o código foi compilado com Luau CLI.
A execução e a renderização no Delta Android ainda dependem do teste real.
NPCs já atendidos antes de ativar a NOX não podem ser reconhecidos sem
um estado replicado do jogo, ainda não confirmado. Detalhes em AUTO_FAMA.txt.

Identidade: universo 10770901530; lugar inicial 98218294109691.
Executor informado: Delta Android 2.747.1486.

Correção 1.1.1: acompanha o destino de NPCs em movimento; troca de cidadão
quando não há progresso ou quando o prazo da rota se esgota. Caminhos falhos
entram em espera temporária e são reavaliados automaticamente. A regra de
uma tentativa por vida observada continua preservada.
