# gestor-de-projetos

## 1. Problema

Equipas pequenas organizam os projetos em folhas de cálculo e listas soltas. Quando o trabalho cresce, deixa de ser possível ver ao mesmo tempo o estado das tarefas, a prioridade de cada uma, o que está bloqueado à espera de outra tarefa e quanto já avançou o projeto.

O **gestor-de-projetos** é uma aplicação de linha de comandos, escrita em Haskell, que junta essa informação num sítio só. Guarda projetos, tarefas e membros e aplica as regras que a equipa define sobre eles: em que estado pode entrar uma tarefa, que prioridade tem, de que outras tarefas depende. A partir daí, mostra o estado do trabalho num relatório de projeto.

## 2. Objetivos

- Modelar o domínio de gestão de projetos com tipos algébricos próprios e records claros.
- Implementar um núcleo funcional puro que concentre toda a lógica de domínio (criação, transição de estados, filtragem, agregação, deteção de bloqueios).
- Tratar explicitamente situações de ausência e erro com `Maybe` e `Either`.
- Persistir o estado da aplicação num formato simples (ficheiro de texto/CSV/JSON próprio).
- Disponibilizar uma interface de terminal simples e previsível.
- Demonstrar de forma natural os conceitos da UC: recursão, pattern matching, HOF, `map`/`filter`/`fold`, composição, modularização e testes.

## 3. Funcionalidades

> **Nota:** esta lista descreve o âmbito do projeto, que está implementado na totalidade. A Fase 2 entregou o modelo de domínio, as consultas, os filtros, o progresso, a deteção de bloqueios, as transições de estado, a validação de dependências, as agregações e o relatório de projeto. A Fase 3 acrescentou a criação e edição de entidades, a pesquisa por texto, o parsing, a persistência e o menu (ver secção 6).

### 3.1 Gestão de entidades
- Criar, listar e consultar **projetos**.
- Criar, listar e consultar **tarefas** associadas a um projeto.
- Atribuir tarefas a membros da equipa.

### 3.2 Regras de domínio
- Transição de estados de tarefa com validação (`ToDo → InProgress → Review → Done`, com regras explícitas).
- Cálculo de progresso de projeto (percentagem de tarefas concluídas).
- Deteção de tarefas **bloqueadas** (dependências não concluídas).
- Validação de dependências de tarefas (`Either`).

### 3.3 Consulta e filtragem
- Filtrar tarefas por estado, prioridade ou responsável.
- Pesquisar tarefas por texto no título/descrição.
- Listar tarefas atribuídas a um membro.

### 3.4 Relatórios
- Relatório de projeto: progresso, tarefas por estado e tarefas bloqueadas.

### 3.5 Persistência e IO
- Carregar estado a partir de ficheiro no arranque.
- Guardar estado após alterações.
- Menu textual com operações organizadas por área.

### 3.6 Testes
- Testes das funções puras principais: transições de estado, cálculo de progresso, filtros combinados, deteção de bloqueios, parsing e validação.

## 4. Exemplo de fluxo

Este exemplo descreve a utilização da aplicação, sobre os dados de demonstração (`data/Seed.hs`), que têm um projeto com nove tarefas. O percurso pode ser seguido com `cabal run gestor-de-projetos`, como descreve `docs/guiao_fase3.md`.

```mermaid
flowchart TD
    A["Arranque"] --> B{"Existe ficheiro de estado?"}
    B -- não --> C["Carrega dados de demonstração"]
    B -- sim --> D["Carrega estado guardado"]
    C --> E["Projeto e tarefas"]
    D --> E
    E --> F["Projeto: 22%<br/>2 de 9 Done"]
    F --> G["Tarefa #4 bloqueada por #3"]
    G --> H["#4 para InProgress<br/>recusado"]
    H --> I["#3: InProgress → Review → Done"]
    I --> J["Projeto: 33%<br/>#4 desbloqueada"]
    J --> K["Relatório de projeto"]
    K --> L["Saída<br/>estado guardado"]
```

1. Ao arrancar, a aplicação procura o ficheiro de estado. Se ainda não existir, carrega os dados de demonstração.
2. O utilizador escolhe o projeto `gestor-de-projetos` e vê as tarefas. O projeto está a 22%, porque duas das nove tarefas já estão `Done`.
3. Pede a lista de tarefas. Cada linha mostra o título, o estado, a prioridade e o responsável. A tarefa `Escrever testes` aparece marcada como bloqueada: depende de `Implementar Domain.hs`, que ainda está `InProgress`.
4. Tenta avançar `Escrever testes` para `InProgress`. A aplicação recusa, porque a dependência não está concluída.
5. Volta a `Implementar Domain.hs` e conduz o estado até ao fim: `InProgress` → `Review` → `Done`. O progresso do projeto sobe.
6. `Escrever testes` deixa de estar bloqueada e já aceita a transição para `InProgress`.
7. Pede o relatório de projeto e vê a contagem por estado, a percentagem concluída e a lista de tarefas bloqueadas.
8. Sai. A aplicação guarda o estado no ficheiro, para a execução seguinte continuar daqui.

A regra de transição recusa saltos (`ToDo` → `Done`) e recuos (`Review` → `InProgress`), e a mensagem de erro indica qual foi a transição pedida.

## 5. Componente funcional

| Conceito | Onde aparece no projeto |
|---|---|
| **ADTs e records** | `TaskStatus`, `Member`, `Task`, `Project`. |
| **Pattern matching** | Transições de estado, formatação de relatórios, parsing. |
| **Recursão** | Percorrer listas de projetos/tarefas, deteção de dependências (possivelmente recursiva), cálculo de progresso. |
| **Funções de ordem superior** | Fase 2: predicados combináveis (`isStatus`, `isPriority`, `isAssignee`) passados a `filter`, com currying em `filterByStatus`/`filterByPriority`/`filterByAssignee`. |
| **`map` / `filter` / `fold`** | Fase 1: `filter` em `filterByStatus`/`filterByPriority`/`filterByAssignee`. Fase 2: pipelines e `fold`. |
| **Composição** | Fase 2: pipelines de filtragem e formatação. |
| **`Maybe`** | Pesquisa de tarefas/projetos/membros por ID; tarefa sem responsável. |
| **`Either`** | Fase 2: `transitionTask` e `validateDependencies`; Fase 3: parsing de ficheiros. |
| **IO separado do núcleo** | Módulo `Domain` puro; módulo `Main`/`IO` apenas para interação e persistência. |
| **Modularização** | `Model`, `Domain`, `Parsing`, `Persistence`, `Reports`, `Main`. |
| **Testes** | Testes das funções puras com casos normais, limites e erros. |

## 6. Plano de desenvolvimento por fases

### Fase 1: modelação e núcleo funcional (concluída)
- Definir `Model.hs` com ADTs e records principais.
- Estrutura inicial do repositório e módulos (`Parsing`, `Persistence`, `Reports` como stubs com assinaturas).
- Funções puras essenciais: consultas por ID, filtros, cálculo de progresso e deteção de bloqueios.
- Recursão justificada: `progressProject`, `isBlocked`.
- Dados de teste pequenos (`data/Seed.hs`) e suite HUnit (`test/Spec.hs`).
- `README.md`, `docs/modelo.md`, `docs/dados_teste.md`, `docs/guiao_fase1.md` e histórico Git.

### Fase 2 — Lógica Funcional e Transformação de Dados (concluída)

Plano inicial, cumprido com uma simplificação (a prioridade efetiva e o ADT `Sprint` foram removidos):
- Implementar a maioria da lógica de domínio: transições de estado e deteção de bloqueios.
- Introduzir HOF, pipelines com `map`/`filter`/`fold` e composição.
- Tratamento explícito com `Maybe`/`Either`.
- Testes de casos normais, limites e erros.
- Relatório puro de projeto em `Reports.hs`.
- Separação crescente entre lógica funcional e IO.
- Atualização de README e documentação.

O que foi adicionado:

| Área | Implementação | Módulo |
|---|---|---|
| Transições de estado | `validTransitions`, `canTransition`, `transitionTask :: Task -> TaskStatus -> Either String Task` | `Domain` |
| Validação de dependências | `validateDependencies :: [TaskId] -> [Task] -> Either String [TaskId]`, ao lado do `isBlocked` da Fase 1 | `Domain` |
| Agregações com `foldr` | `countByStatus`, `totalPriorityScore` | `Domain` |
| Predicados e filtros | `isStatus`, `isPriority`, `isAssignee`; `filterByStatus`/`filterByPriority`/`filterByAssignee` como composições | `Domain` |
| Pipelines e composição | `taskTitles`, `taskTitlesByStatus` (`map f . filter p`), `tasksOfMember` | `Domain` |
| Relatório puro | `projectReport`, `formatPercentage`, `formatTaskLine`, sem IO | `Reports` |
| Dados de erro e limite | projeto sem tarefas, tarefa sem responsável, membro sem tarefas, dependência inexistente | `data/Seed.hs` |
| Testes | 12 casos HUnit com `Just`/`Nothing` e `Right`/`Left`, integrados na suite final | `test/Spec.hs` |

Como testar:

```bash
cabal build all     # compila sem warnings
cabal test          # 19 casos, todos a passar
cabal repl          # para experimentar as funções puras
```

Documentação de apoio: `docs/documentacao_fase2.md` (funções de domínio),
`docs/dados_teste_fase2.md` (cenários de erro do seed) e
`docs/guiao_fase2.md` (guião de demonstração).

### Fase 3: aplicação final, apresentação e defesa (concluída)
- Aplicação integrada e executável com menu textual (`app/Main.hs`).
- Leitura/escrita de ficheiros integradas com parsing e validação seguros.
- Relatório completo de projeto impresso no terminal.
- Modularização final (`Model`, `Domain`, `Parsing`, `Persistence`, `Reports`, `Main`).
- Conjunto de testes das funcionalidades principais.
- `README.md` final e documentação de apoio à apresentação.

O que foi adicionado:

| Área | Implementação | Módulo |
|---|---|---|
| Parsing de ficheiro e de entrada | `parseProjects`, `parseTask`, `parseMember`, `parseProject`, `parseProjectId`, `parsePriority`, `parseTaskStatus`, `parseIdList`, `parseOptionalMemberId` | `Parsing` |
| Serialização | `showProjects`, `showProject`, `showTask`, `showMember` | `Parsing` |
| Persistência | `stateFileExists`, `loadState`, `loadStateFrom`, `saveState`, `saveStateTo`, `ensureDataDir` | `Persistence` |
| Criação | `createProject`, `createMember`, `createTask` com geração de IDs e validação | `Domain` |
| Edição | `assignTask`, `setTaskStatus`; HOF `updateProject`/`updateTask` | `Domain` |
| Pesquisa | `searchTasks`, sem distinguir maiúsculas de minúsculas | `Domain` |
| Menu | 11 operações agrupadas por área, guardar ao sair | `Main` |
| Formatação de listagens | `formatProjectLine`, `formatMemberLine` | `Reports` |
| Testes | 19 casos HUnit: parsing, persistência, criação, edição, pesquisa, formatação e fluxo integrado | `test/Spec.hs` |

Como executar e testar:

```bash
cabal build all                    # compila sem warnings
cabal test                         # 19 casos, todos a passar
cabal run gestor-de-projetos       # aplicação com menu textual
```

O estado é guardado em `data/state.txt`. No primeiro arranque, se o ficheiro
não existir, são usados os dados de demonstração. Um ficheiro inválido impede
o arranque com uma mensagem clara.

Documentação de apoio: `docs/formato_estado.md` (formato do ficheiro),
`docs/guiao_fase3.md` (guião de demonstração), `docs/documentacao_fase2.md`
(funções de domínio) e `docs/dados_teste_fase2.md` (cenários de erro do seed).

## 7. Estrutura do repositório

```
gestor-de-projetos/
├── README.md
├── gestor-de-projetos.cabal
├── cabal.project
├── src/
│   ├── Model.hs        -- tipos de domínio
│   ├── Domain.hs       -- núcleo funcional puro (consultas, criação, edição, filtros, progresso)
│   ├── Parsing.hs      -- parsing de ficheiros e da entrada do utilizador
│   ├── Persistence.hs  -- leitura/escrita de data/state.txt
│   └── Reports.hs      -- relatório e linhas de listagem
├── app/
│   └── Main.hs         -- menu textual e integração
├── test/
│   └── Spec.hs         -- suite HUnit
├── data/
│   ├── Seed.hs         -- dados de demonstração
│   └── state.txt       -- estado de execução (gerado, ignorado pelo Git)
└── docs/
    ├── modelo.md
    ├── dados_teste.md
    ├── documentacao_fase2.md
    ├── formato_estado.md
    ├── guiao_fase1.md
    ├── guiao_fase2.md
    ├── guiao_fase3.md
    ├── plano_fase1.md
    ├── plano_fase2.md
    └── plano_fase3.md
```
