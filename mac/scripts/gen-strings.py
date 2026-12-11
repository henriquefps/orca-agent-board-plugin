#!/usr/bin/env python3
"""Writes resources/{en,pt-BR}.lproj/Localizable.strings from the table below, and fails when a string used in the
Swift sources through L("...") has no pt-BR translation. Keys are the English texts."""
import re, glob, sys, os
os.chdir(os.path.join(os.path.dirname(__file__), ".."))
PT = {
"Orca CLI not found: the board cannot read Orca. Set its path in Settings.": "CLI do Orca não encontrada: o quadro não consegue ler o Orca. Defina o caminho em Ajustes.",
"blocked: needs you": "bloqueado: precisa de você",
"needs you": "precisa de você",
"interrupted": "interrompido",
"failed": "falhou",
"running": "em execução",
"unread": "não lido",
"done": "concluído",
"List": "Lista", "Projects": "Projetos", "Tree": "Árvore",
"Needs you": "Precisa de você", "Running": "Em execução", "Unread": "Não lidos",
"Floating workspace": "Workspace flutuante",
"%@ on %@": "%@ em %@",
"child of %@": "filho de %@",
"Project / workspace": "Projeto / workspace", "Machine": "Máquina", "Parent": "Pai", "Last reply": "Última resposta",
"Status label": "Rótulo de estado", "Children summary": "Resumo dos filhos", "Agent kind": "Tipo de agente", "Time": "Hora",
"Subagents": "Subagentes", "Terminal tag": "Marca de terminal",
"Card elements": "Elementos do cartão",
"Card elements (%d hidden)": "Elementos do cartão (%d ocultos)",
"This agent has no Orca session id yet": "Este agente ainda não tem id de sessão do Orca",
"now": "agora", "%dm": "%d min", "%dh": "%d h", "%dd": "%d d",
"no answer": "sem resposta",
"Nothing needs you": "Nada precisa de você",
"Show Agent Board": "Mostrar o Agent Board",
"Always on Top": "Sempre no topo",
"Settings…": "Ajustes…",
"Quit Agent Board": "Sair do Agent Board",
"Appearance": "Aparência", "Board": "Quadro", "Window": "Janela",
"How Agent Board looks: light, dark, or the same as macOS.": "Como o Agent Board aparece: claro, escuro ou igual ao macOS.",
"What the board reads and how often it refreshes.": "O que o quadro lê e com que frequência atualiza.",
"The window's width, where it sits, and how a tiling window manager treats it.": "A largura da janela, onde ela fica e como um gerenciador de janelas em mosaico a trata.",
"Where Agent Board finds Orca's command line, which it reads the agents from.": "Onde o Agent Board encontra a linha de comando do Orca, de onde ele lê os agentes.",
"Preferences": "Preferências", "App": "App",
"Theme": "Tema",
"System follows the macOS appearance and changes with it. Light and Dark keep Agent Board that way whatever macOS does. Applies at once.": "Sistema segue a aparência do macOS e muda junto com ela. Claro e Escuro mantêm o Agent Board assim, não importa o que o macOS faça. Vale na hora.",
"Default view": "Visualização padrão",
"The view the board opens on at launch. You can still switch at any time with the List, Projects and Tree control.": "A visualização com que o quadro abre. Você pode trocar a qualquer momento no controle Lista, Projetos e Árvore.",
"Refresh every": "Atualizar a cada",
"How often the board asks Orca for the agents of every machine. Shorter is fresher and asks Orca more often.": "Com que frequência o quadro pede ao Orca os agentes de cada máquina. Menos tempo deixa os dados mais frescos e consulta o Orca mais vezes.",
"Floating workspace chats": "Chats de workspace flutuante",
"Shows chats that Orca keeps outside any worktree. Off hides them from every view and from the menu bar count.": "Mostra os chats que o Orca mantém fora de qualquer worktree. Desligado, eles somem de todas as visualizações e da contagem na barra de menus.",
"Bring Orca to the front after opening": "Trazer o Orca para a frente ao abrir",
"When you press a card, Orca's window comes forward as well as selecting the agent. Off selects the agent and leaves Orca where it is.": "Ao clicar em um cartão, a janela do Orca vem para a frente e o agente é selecionado. Desligado, só seleciona o agente e deixa o Orca onde está.",
"Minimum width": "Largura mínima",
"The window cannot be made narrower than this.": "A janela não pode ficar mais estreita que isso.",
"Maximum width": "Largura máxima",
"Dragging the window edge stops here. It is not a hard limit: full screen and tiling managers can go wider. Height is free.": "Arrastar a borda da janela para aqui. Não é um limite rígido: tela cheia e gerenciadores em mosaico podem ir além. A altura é livre.",
"Always on top": "Sempre no topo",
"Keeps the board above other windows. It becomes a floating window, which tiling managers such as AeroSpace leave floating: keep it off to have the window tiled.": "Mantém o quadro acima das outras janelas. Ele vira uma janela flutuante, que gerenciadores em mosaico como o AeroSpace deixam flutuando: mantenha desligado para a janela ficar em mosaico.",
"Width in AeroSpace": "Largura no AeroSpace",
"AeroSpace was not found, so the window is a regular window and nothing else happens.": "O AeroSpace não foi encontrado, então a janela é uma janela comum e nada mais acontece.",
"When AeroSpace tiles the window, Agent Board asks it for a width between the minimum and the maximum (aerospace resize) at launch and when you change them. Using %@.": "Quando o AeroSpace organiza a janela em mosaico, o Agent Board pede a ele uma largura entre o mínimo e o máximo (aerospace resize) ao abrir e quando você os altera. Usando %@.",
"AeroSpace path": "Caminho do AeroSpace",
"Empty looks in /opt/homebrew/bin and /usr/local/bin. Fill it in only if aerospace lives somewhere else.": "Vazio procura em /opt/homebrew/bin e /usr/local/bin. Preencha só se o aerospace estiver em outro lugar.",
"Orca CLI path": "Caminho da CLI do Orca",
"Using %@. Empty uses the command line inside Orca.app; fill it in to use another copy.": "Usando %@. Vazio usa a linha de comando de dentro do Orca.app; preencha para usar outra cópia.",
"Orca CLI not found: the board stays empty until this points at the orca command.": "CLI do Orca não encontrada: o quadro fica vazio até este caminho apontar para o comando orca.",
"(untitled)": "(sem título)",
"Open in Orca": "Abrir no Orca",
"agent": "agente", "terminal": "terminal",
"%d subagent": "%d subagente", "%d subagents": "%d subagentes",
"%d child": "%d filho", "%d children": "%d filhos",
"%d needs you": "%d precisa de você", "%d need you": "%d precisam de você",
"%d failed": "%d falhou", "%d running": "%d em execução", "%d unread": "%d não lido",
"%d child workspaces: %d running, %d waiting, %d failed, %d unread": "%d workspaces filhos: %d em execução, %d esperando, %d com falha, %d não lidos",
"Copy Orca session id": "Copiar id da sessão do Orca",
"Mark workspace as read": "Marcar workspace como lido",
"Copy workspace path": "Copiar caminho do workspace",
"workspace path": "caminho do workspace",
"Actions": "Ações",
"Could not list paired servers: %@": "Não foi possível listar os servidores pareados: %@",
"Demo data: nothing to open in Orca": "Dados de demonstração: nada para abrir no Orca",
"Opened in Orca: %@": "Aberto no Orca: %@",
"floating workspace": "workspace flutuante",
"Could not open %@ agent in this window: %@": "Não foi possível abrir o agente de %@ nesta janela: %@",
"Orca could not open this workspace.": "O Orca não conseguiu abrir este workspace.",
"%@ workspace: open one of its agents to show it here.": "Workspace de %@: abra um dos agentes dele para mostrá-lo aqui.",
"Copied %@": "Copiado: %@",
"Could not mark %@ read: %@": "Não foi possível marcar %@ como lido: %@",
"Marked %@ read": "%@ marcado como lido",
"Refresh": "Atualizar",
"Recent · %dd": "Recentes · %dd", "1 day": "1 dia", "%d days": "%d dias", "Recent period": "Período dos recentes",
"Click to hide workspaces with no activity in the last %@. Right-click to change the period. Anything that needs you or runs always shows.": "Clique para ocultar workspaces sem atividade nos últimos %@. Clique com o botão direito para mudar o período. O que precisa de você ou está em execução sempre aparece.",
"How far back the Recent filter looks: it hides workspaces whose last activity is older. Workspaces that need you or run always show. The Recent pill on the board turns the filter on; right-click it to change the period there too.": "Até onde o filtro Recentes olha para trás: oculta workspaces com a última atividade mais antiga. Workspaces que precisam de você ou estão em execução sempre aparecem. O botão Recentes no quadro liga o filtro; clique com o botão direito nele para mudar o período ali também.",
"Hide children": "Ocultar filhos", "Hide idle": "Ocultar inativos",
"All hosts": "Todas as máquinas",
"Filter by host: all hosts": "Filtrar por máquina: todas",
"Filter by host: %@": "Filtrar por máquina: %@",
"Search agents, projects or messages": "Buscar agentes, projetos ou mensagens",
"Card elements · %d hidden": "Elementos do cartão · %d ocultos",
"Show all": "Mostrar todos", "%d finished": "%d concluídos",
"Collapse all": "Recolher tudo", "Expand all": "Expandir tudo", "Done": "Concluir",
"The status icon and the title always show.": "O ícone de estado e o título sempre aparecem.",
"%d agents · %d workspaces": "%d agentes · %d workspaces",
"Nothing to show yet.": "Nada para mostrar ainda.",
"Nothing matches these filters.": "Nada corresponde a estes filtros.",
"loading…": "carregando…",
"updated %@": "atualizado: %@",
"%d ws · %@": "%d ws · %@",
"Open workspace in Orca": "Abrir workspace no Orca",
"no open agent": "nenhum agente aberto",
"System": "Sistema", "Light": "Claro", "Dark": "Escuro",
"Home Chat": "Chat principal",
"Show %d more": "Mostrar mais %d", "Show less": "Mostrar menos",
"Show bots board": "Mostrar painel de bots",
"Pins one Bots group, with the chats of every bot on every machine, at the top of List, Projects and Tree, and takes those chats out of the rest of the board. Off shows Bots as a regular project.": "Fixa um grupo Bots, com os chats de todos os bots de todas as máquinas, no topo da Lista, de Projetos e da Árvore, e tira esses chats do resto do quadro. Desligado, Bots aparece como um projeto comum.",
}
used = set()
for f in glob.glob("Sources/**/*.swift", recursive=True):
    src = open(f).read()
    for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', src):
        pass
    for m in re.finditer(r'\bL\(([^()]*(?:\([^()]*\)[^()]*)*)\)', src):
        for k in re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1).split(", ")[0] if '?' not in m.group(1) else m.group(1)):
            used.add(k.replace("\\'", "'"))
missing = sorted(k for k in used if k not in PT and not k.startswith("%") or (k.startswith("%") and k not in PT))
missing = [k for k in missing if k not in ("", " · ") and "\\(" not in k]
if missing:
    print("missing pt-BR:", *missing, sep="\n  "); sys.exit(1)
def q(s): return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
for lang, table in (("en", {k: k for k in PT}), ("pt-BR", PT)):
    os.makedirs(f"resources/{lang}.lproj", exist_ok=True)
    with open(f"resources/{lang}.lproj/Localizable.strings", "w", encoding="utf-8") as fh:
        fh.write("/* generated by scripts/gen-strings.py */\n")
        for k, v in table.items(): fh.write(f"{q(k)} = {q(v)};\n")
print(len(PT), "strings, used", len(used))
