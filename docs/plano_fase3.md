# Atribuição de Tarefas — Fase 3 (Aplicação final, apresentação e defesa)

## 1. Visão Geral da Fase 3

O framework define a Fase 3 como a versão final, executável e demonstrável do projeto:

```
entrada/ficheiros -> parsing/validação -> núcleo funcional -> saída/relatórios
```

As expectativas do framework (secção 5.3 do PDF) e onde são cumpridas:

| Expectativa do framework | Onde se concretiza |
|---|---|
| **Aplicação** — versão completa, executável e demonstrável | `app/Main.hs` + menu textual |
| **IO** — entrada e saída separadas do núcleo funcional | `Main`/`Persistence` fazem IO; `Domain`/`Reports` são puros |
| **Ficheiros/dados** — leitura e escrita integradas | `Persistence` + `Parsing` |
| **Parsing e validação** — tratamento seguro dos dados externos | `Parsing` e validações de criação/edição no `Domain` |
| **Erros** — tratamento consistente de situações anómalas | `Either String` no parsing, persistência e operações de domínio |
| **Modularização** — estrutura final por módulos | `Model`, `Domain`, `Parsing`, `Persistence`, `Reports`, `Main` |
| **Testes** — conjunto de testes das funcionalidades principais | `test/Spec.hs`, com casos normais, limite e erro |
| **Qualidade** — código legível, simples, sem duplicação desnecessária | funções pequenas, contratos explícitos e reutilização do núcleo |
| **Documentação** — README final e apoio à apresentação | `README.md`, `docs/formato_estado.md`, `docs/guiao_fase3.md` |

Entregáveis da Fase 3 (checklist do framework):

- [ ] Aplicação integrada e executável com menu textual.
- [ ] Leitura/escrita de ficheiros integradas com parsing e validação seguros.
- [ ] Relatório completo de projeto impresso no terminal.
- [ ] Modularização final (`Model`, `Domain`, `Parsing`, `Persistence`, `Reports`, `Main`).
- [ ] Conjunto de testes das funcionalidades principais.
- [ ] `README.md` final e documentação de suporte à apresentação.

### Fora do âmbito da Fase 3

Para manter a solução simples e alinhada com o framework:

- Não se introduzem `newtype` para IDs nem conversão de datas com `Day`/`time`;
- Não se usa JSON nem bibliotecas externas além de `directory`;
- A edição fica limitada ao estado e ao responsável das tarefas; não há edição de título, descrição ou prioridade;
- Não há eliminação de projetos, tarefas ou membros;
- Não se detetam ciclos de dependências (continuam a ser tratados como bloqueios);
- Não se acrescentam relatórios além do relatório de projeto existente.

Princípio orientador do framework (secção 13): *"O objetivo não é maximizar a quantidade de código"*. Cada tarefa abaixo existe para evidenciar um conceito pedido, não para aumentar a funcionalidade. O foco é a integração ponta a ponta, a clareza e a defesa da solução.

---

## 2. Decisões Técnicas

### 2.1 Formato do ficheiro de estado

Formato textual próprio, uma linha por registo, com `|` como separador:

```
PROJECT|<id>|<nome>|<descrição>
MEMBER|<id>|<nome>
TASK|<id>|<título>|<descrição>|<estado>|<prioridade>|<responsável>|<dependências>
```

Regras:

- `<estado>` é `ToDo`, `InProgress`, `Review` ou `Done`; o parsing aceita qualquer capitalização e a serialização usa a forma canónica.
- `<prioridade>` é um inteiro de 1 a 4.
- `<responsável>` é vazio (`Nothing`) ou um `MemberId`.
- `<dependências>` é vazio ou uma lista de `TaskId` separados por vírgulas.
- Um projeto é um bloco iniciado por `PROJECT`; as linhas `MEMBER` e `TASK` seguintes pertencem ao projeto corrente.
- Linhas em branco são ignoradas; os projetos podem ser separados por uma linha em branco.
- Os campos de texto não podem conter `|` nem mudanças de linha. O menu valida esta restrição; o parser rejeita linhas com número de campos inesperado.
- O parser tolera finais de linha CRLF.

Exemplo:

```
PROJECT|1|gestor-de-projetos|Sistema de gestão de projetos em Haskell
MEMBER|1|Alice
MEMBER|2|Bob
TASK|1|Configurar repositório|Inicializar repo Git e CI|Done|3|1|
TASK|4|Escrever testes|Testes unitários para Domain.hs|ToDo|2|2|3

PROJECT|2|Projeto Vazio|Projeto sem tarefas nem membros
```

Validações efetuadas no parsing:

- número de campos de cada linha;
- IDs positivos;
- prioridade entre 1 e 4;
- estado reconhecido;
- IDs de membros e tarefas duplicados dentro do mesmo projeto;
- linhas `MEMBER`/`TASK` antes de qualquer `PROJECT`;
- prefixos desconhecidos.

O parsing **não** valida a existência de membros ou de dependências referidas. Essa validação é semântica e fica na criação/edição do `Domain`. Assim, o cenário de erro do `Seed` (tarefa 11 depende da tarefa inexistente 999) continua a poder ser guardado e carregado, e `isBlocked` trata a dependência em falta como bloqueio.

O ficheiro vazio é válido e corresponde a `Right []`. Para dados válidos, deve valer:

```haskell
parseProjects (showProjects projetos) == Right projetos
```

### 2.2 Persistência

- O ficheiro de estado é `data/state.txt`.
- No arranque:
  - se o ficheiro não existir, a aplicação usa `Seed.estadoInicial` e informa o utilizador;
  - se existir e for válido, carrega o estado;
  - se existir mas falhar o parsing ou a leitura, mostra o erro e termina com falha. Não substitui dados silenciosamente pelo seed.
- O estado é guardado:
  - automaticamente ao sair;
  - através da opção “Guardar” do menu.
- `ensureDataDir` garante a existência da pasta `data`.
- Os erros de IO são convertidos em `Left String` com `tryIOError`.
- `data/state.txt` é acrescentado ao `.gitignore`, por ser dados de execução.
- Para permitir testes sem tocar no estado real, a persistência expõe versões parametrizadas:
  - `loadStateFrom :: FilePath -> IO (Either String [Project])`
  - `saveStateTo :: FilePath -> [Project] -> IO (Either String ())`

### 2.3 Menu e fluxo

Menu textual plano, agrupado por área:

```
1. Projetos: listar
2. Projetos: consultar
3. Projetos: criar
4. Projetos: adicionar membro
5. Tarefas: criar
6. Tarefas: atribuir a membro
7. Tarefas: mudar estado
8. Consultas: filtrar tarefas
9. Consultas: pesquisar tarefas
10. Relatórios: relatório de projeto
11. Estado: guardar
0. Sair (guarda)
```

Cada operação pede o projeto ou a tarefa necessária, mostra o resultado e volta ao menu. Um `Left` imprime a mensagem de erro e não altera o estado.

A mudança de estado respeita duas regras:

1. a sequência `ToDo → InProgress → Review → Done`;
2. uma tarefa com dependências por concluir não avança.

A ordem de validação é: tarefa existe → transição é válida → tarefa não está bloqueada. Assim, `ToDo → Done` devolve erro de transição, enquanto `ToDo → InProgress` numa tarefa bloqueada devolve erro de bloqueio. Isto reproduz o fluxo do README: a tarefa `#4` é recusada enquanto a `#3` não estiver `Done`; depois de `#3` chegar a `Done`, a `#4` já aceita `InProgress`.

### 2.4 Erros e validação

- `Either String` para parsing, persistência, criação e edição.
- `Maybe` para consultas por ID (`findProject`, `findTask`, `findMember`).
- As mensagens indicam o valor que falhou, por exemplo:
  - `"ID de dependência inexistente: 999"`
  - `"Tarefa inexistente: 42"`
  - `"Membro inexistente: 7"`
  - `"Tarefa bloqueada por dependências por concluir: #3"`
  - `"Transição de estado inválida: ToDo -> Done"`
- Em caso de erro numa operação do menu, o estado em memória mantém-se e o utilizador pode tentar outra opção.
- Um ficheiro de estado inválido impede o arranque; a mensagem deve permitir corrigir ou remover o ficheiro.

### 2.5 Arquitetura e separação de IO

| Módulo | Responsabilidade | IO? |
|---|---|---|
| `Model` | Tipos de domínio | Não |
| `Domain` | Regras puras: consultas, filtros, criação, edição, progresso, bloqueios | Não |
| `Parsing` | Conversão `String` ↔ modelo, com validação | Não |
| `Persistence` | Leitura/escrita do ficheiro de estado | Sim |
| `Reports` | Formatação textual pura | Não |
| `Main` | Menu, prompts, integração e tratamento de erros | Sim |

Fluxo de dados:

```
Main (IO) -> Persistence (IO) -> Parsing (puro) -> [Project]
[Project] -> Domain (puro) -> [Project] -> Reports (puro) -> String -> Main (IO)
```

`Domain` e `Reports` continuam sem imports de IO. `Parsing` também é puro, para poder ser testado sem ficheiros.

---

## 3. Contratos dos Módulos

### 3.1 `src/Parsing.hs`

```haskell
-- Parsing de ficheiros de estado
parseProjects :: String -> Either String [Project]
parseProject  :: String -> Either String Project
parseTask     :: String -> Either String Task
parseMember   :: String -> Either String Member

-- Parsing de entrada do utilizador
parseProjectId        :: String -> Either String ProjectId
parseTaskId           :: String -> Either String TaskId
parseMemberId         :: String -> Either String MemberId
parsePriority         :: String -> Either String Priority
parseTaskStatus       :: String -> Either String TaskStatus
parseIdList           :: String -> Either String [TaskId]
parseOptionalMemberId :: String -> Either String (Maybe MemberId)

-- Serialização (modelo -> texto)
showProjects :: [Project] -> String
showProject  :: Project -> String
showTask     :: Task -> String
showMember   :: Member -> String
```

Notas:

- `parseTask`, `parseMember` e `parseProject` recebem uma linha ou um bloco, não o ficheiro completo.
- `parseProject` rejeita um segundo `PROJECT` no mesmo bloco.
- `parseIdList` aceita `"3, 6"` e `""`; rejeita campos vazios interiores, como `"3,,6"`.
- `parseOptionalMemberId` trata `""` e espaços como `Nothing`.
- `parseDate` é removido: o modelo não tem datas.
- `showStatus` de `Domain` é reutilizado para a serialização do estado.

### 3.2 `src/Persistence.hs`

```haskell
defaultStateFile :: FilePath
stateFileExists  :: IO Bool
loadState        :: IO (Either String [Project])
loadStateFrom    :: FilePath -> IO (Either String [Project])
saveState        :: [Project] -> IO (Either String ())
saveStateTo      :: FilePath -> [Project] -> IO (Either String ())
ensureDataDir    :: IO ()
```

Notas:

- `loadState` e `saveState` usam `defaultStateFile`.
- `loadStateFrom` devolve `Left` com mensagem distinta para ficheiro inexistente e para erro de parsing/IO.
- `saveState` chama `ensureDataDir` antes de escrever.
- `seedFile`, `loadSeed` e `saveSeed` são removidos: o seed continua em `data/Seed.hs`.

### 3.3 `src/Domain.hs` — novas funções puras

```haskell
createProject :: String -> String -> [Project] -> Either String [Project]
createMember  :: String -> Project -> Either String Project
createTask    :: String -> String -> Priority -> Maybe MemberId -> [TaskId]
              -> Project -> Either String Project

assignTask    :: TaskId -> MemberId -> Project -> Either String Project
setTaskStatus :: TaskId -> TaskStatus -> Project -> Either String Project

searchTasks   :: String -> [Task] -> [Task]

updateProject :: ProjectId -> (Project -> Either String Project)
              -> [Project] -> Either String [Project]
updateTask    :: TaskId -> (Task -> Either String Task)
              -> Project -> Either String Project
```

Comportamento:

- `createProject` valida que o nome não é vazio, gera o próximo ID e acrescenta o projeto sem membros nem tarefas.
- `createMember` valida que o nome não é vazio, gera o próximo `MemberId` do projeto e acrescenta o membro.
- `createTask` valida título não vazio, prioridade 1–4, existência do membro (se indicado) e existência das dependências; gera o próximo `TaskId` e cria a tarefa em `ToDo`.
- `assignTask` verifica que a tarefa e o membro existem e atualiza `taskAssignee`.
- `setTaskStatus` verifica que a tarefa existe, que a transição é válida e que a tarefa não está bloqueada; só depois atualiza o estado.
- `searchTasks` procura, sem distinguir maiúsculas de minúsculas, no título e na descrição. Uma pesquisa vazia devolve todas as tarefas.
- `updateProject` e `updateTask` são funções de ordem superior: recebem a função que transforma a entidade e devolvem `Left` se o ID não existir. São usadas por `createMember`, `createTask`, `assignTask` e `setTaskStatus` para evitar repetição.
- Os geradores de IDs (`nextProjectId`, `nextTaskId`, `nextMemberId`) são auxiliares internos, não exportados.

As funções existentes (`findProject`, `transitionTask`, `isBlocked`, `validateDependencies`, etc.) mantêm o contrato atual.

### 3.4 `src/Reports.hs`

Acrescentar formatação pura para o menu:

```haskell
formatProjectLine :: Project -> String
formatMemberLine  :: Member -> String
```

- `formatProjectLine` mostra ID, nome, progresso, número de tarefas e número de membros.
- `formatMemberLine` mostra ID e nome.
- `projectReport`, `formatPercentage` e `formatTaskLine` mantêm-se.

### 3.5 `app/Main.hs`

Responsabilidades:

1. chamar `ensureDataDir`;
2. verificar `stateFileExists`;
3. carregar o estado ou usar `Seed.estadoInicial`;
4. terminar com erro se o ficheiro existir mas não for válido;
5. executar o ciclo do menu;
6. guardar ao sair e na opção “Guardar”;
7. imprimir mensagens de erro de `Either` sem alterar o estado.

O `Main` não contém regras de domínio: apenas lê entrada, chama funções puras e imprime resultados.

### 3.6 `gestor-de-projetos.cabal`

- `library`: acrescentar `directory` a `build-depends`.
- `executable`: acrescentar `data` a `hs-source-dirs` e `Seed` a `other-modules`.
- `test-suite`: acrescentar `directory` a `build-depends`.

---

## 4. Atribuição por Elemento

### Elemento A (Duarte) — Parsing e Persistência

**Responsabilidade central:** definir o formato do ficheiro, implementar o parsing e a serialização e isolar todo o IO de ficheiros na camada de persistência.

| # | Tarefa | Entregável | Depende de |
|---|---|---|---|
| A1 | Documentar o formato do ficheiro de estado, com exemplo e regras de validação | `docs/formato_estado.md` | — |
| A2 | Implementar parsing de entrada do utilizador: IDs, prioridade, estado, lista de dependências e responsável opcional | `src/Parsing.hs` | A1 |
| A3 | Implementar parsing de ficheiro: `parseTask`, `parseMember`, `parseProject`, `parseProjects` | `src/Parsing.hs` | A1 |
| A4 | Implementar serialização: `showTask`, `showMember`, `showProject`, `showProjects` | `src/Parsing.hs` | A1 |
| A5 | Implementar `stateFileExists`, `loadStateFrom`, `loadState`, `saveStateTo`, `saveState`, `ensureDataDir` com `Either` para erros de IO | `src/Persistence.hs` | A3, A4 |
| A6 | Acrescentar `directory` às dependências da biblioteca e da suite de testes | `gestor-de-projetos.cabal` | A5 |
| A7 | Escrever testes de parsing e persistência e adicionar os grupos à suite | `test/Spec.hs` | A2–A5 |
| A8 | Remover `parseDate` e as funções de seed não usadas | `src/Parsing.hs`, `src/Persistence.hs` | A2–A5 |

**Critérios de conclusão:**

- O parsing devolve `Left` com mensagem útil para todas as entradas inválidas previstas.
- `parseProjects (showProjects projetos) == Right projetos` para dados válidos.
- `loadStateFrom`/`saveStateTo` funcionam com um ficheiro temporário.
- `cabal build all` passa sem warnings.
- `docs/formato_estado.md` permite a um terceiro escrever um ficheiro válido.

**Riscos:**

- Texto com `|` a partir o formato → validar na entrada do menu e documentar a restrição.
- IO preguiçoso do `readFile` → usar `tryIOError` e forçar a leitura suficiente para o parsing.
- Ficheiros com CRLF → normalizar `\r` no parsing.
- Validar referências no parsing quebraria o cenário de erro do `Seed` → manter a validação referencial no `Domain`.

---

### Elemento B (Dalila) — Domínio, criação/edição e testes

**Responsabilidade central:** acrescentar ao núcleo puro a criação de entidades, a edição de estado/responsável, a pesquisa e os respetivos testes, sem introduzir IO.

| # | Tarefa | Entregável | Depende de |
|---|---|---|---|
| B1 | Implementar `createProject`, `createMember`, `createTask` com geração automática de IDs e validações | `src/Domain.hs` | — |
| B2 | Implementar `updateProject` e `updateTask` como HOF reutilizáveis | `src/Domain.hs` | B1 |
| B3 | Implementar `assignTask` e `setTaskStatus`, incluindo a regra de bloqueio | `src/Domain.hs` | B2 |
| B4 | Implementar `searchTasks` sem distinguir maiúsculas de minúsculas | `src/Domain.hs` | — |
| B5 | Escrever testes de criação, edição e pesquisa e integrar a lista final de testes | `test/Spec.hs` | B1–B4 |
| B6 | Garantir assinaturas explícitas, comentários e ausência de imports de IO no `Domain` | `src/Domain.hs` | B1–B5 |

**Critérios de conclusão:**

- Criação rejeita nomes/títulos vazios, prioridade fora de 1–4, membro inexistente e dependência inexistente.
- `setTaskStatus` distingue transição inválida de tarefa bloqueada e não altera o estado em caso de erro.
- `searchTasks` encontra correspondências no título e na descrição, em qualquer capitalização.
- `Domain.hs` não importa módulos de IO.
- A suite completa passa com os novos casos.

**Riscos:**

- Duplicar validações já feitas no `Parsing` → separar sintaxe (parsing) de semântica (domínio).
- Conflito entre a regra de transição e a regra de bloqueio → validar primeiro a transição e depois o bloqueio.
- Conflitos de merge em `test/Spec.hs` → B é o dono da integração final da lista `tests`.

---

### Elemento C (Francisco) — Menu, integração, documentação e guião

**Responsabilidade central:** construir a aplicação executável, ligar o menu ao núcleo e à persistência, e preparar a documentação e a demonstração final.

| # | Tarefa | Entregável | Depende de |
|---|---|---|---|
| C1 | Acrescentar `formatProjectLine` e `formatMemberLine` ao `Reports` | `src/Reports.hs` | — |
| C2 | Implementar o arranque: `ensureDataDir`, verificação do ficheiro e carregamento do estado/seed | `app/Main.hs` | A5 |
| C3 | Implementar o ciclo do menu e todas as operações listadas na secção 2.3 | `app/Main.hs` | B3, B4, C1 |
| C4 | Tratar `Either`, prompts e guardar ao sair | `app/Main.hs` | C2, C3 |
| C5 | Acrescentar `data` a `hs-source-dirs` e `Seed` a `other-modules` no executável | `gestor-de-projetos.cabal` | — |
| C6 | Acrescentar `data/state.txt` ao `.gitignore` | `.gitignore` | — |
| C7 | Atualizar o `README.md` final: execução, menu, formato, testes e estrutura | `README.md` | A1, C3 |
| C8 | Escrever o guião de demonstração final | `docs/guiao_fase3.md` | C3, C7 |
| C9 | Escrever testes de formatação e apoiar a integração da suite | `test/Spec.hs` | C1 |

**Critérios de conclusão:**

- `cabal run gestor-de-projetos` arranca com seed quando não há ficheiro.
- Todas as opções do menu funcionam e devolvem ao menu após erros.
- Guardar e voltar a arrancar preserva o estado.
- Um ficheiro de estado inválido impede o arranque com mensagem clara.
- O `README.md` permite compilar, executar, testar e perceber o menu.
- O guião permite demonstrar a aplicação em cerca de 10 minutos.

**Riscos:**

- `Main` a crescer demasiado → manter regras no `Domain` e formatação no `Reports`.
- Duplicação na escolha de projeto/tarefa → pequenos auxiliares de IO no `Main`.
- Alterações de assinatura no `Domain` → combinar com B antes do PR.
- `data/Seed.hs` não estar disponível no executável → incluir `data` no Cabal.

---

## 5. Plano de Testes

### Parsing de entrada

- IDs válidos, zero, negativos e texto não numérico.
- Prioridades 1–4 válidas; 0, 5 e texto inválidos.
- Estados nas formas canónica e minúscula; estado desconhecido.
- Lista de dependências vazia, com espaços e com campo vazio interior.
- Responsável vazio (`Nothing`) e responsável válido.

### Parsing de ficheiro

- `parseTask`, `parseMember` e `parseProject` com linhas válidas.
- `parseProjects` com um e vários projetos.
- Ficheiro vazio → `Right []`.
- Campos a menos, prefixo desconhecido, `TASK` antes de `PROJECT`, segundo `PROJECT` no mesmo bloco.
- Prioridade/estado/ID inválidos e IDs duplicados.
- Round-trip `parseProjects (showProjects projetos)`.
- Tolerância a CRLF.

### Persistência

- `saveStateTo` seguido de `loadStateFrom` num ficheiro temporário.
- Ficheiro inexistente → `Left`.
- Conteúdo inválido → `Left`.
- Limpeza do ficheiro temporário no fim do teste.

### Domínio

- `createProject`: sucesso, nome vazio, geração de IDs.
- `createMember`: sucesso, nome vazio, geração de IDs.
- `createTask`: sucesso, título vazio, prioridade inválida, membro inexistente, dependência inexistente, estado inicial `ToDo`.
- `assignTask`: sucesso, tarefa inexistente, membro inexistente.
- `setTaskStatus`: transição válida, transição inválida, tarefa inexistente, tarefa bloqueada e tarefa desbloqueada após dependência `Done`.
- `updateProject`/`updateTask`: projeto/tarefa inexistente devolve `Left`.
- `searchTasks`: título, descrição, capitalização, sem resultados e pesquisa vazia.

### Relatórios

- `formatProjectLine` contém ID, nome e progresso.
- `formatMemberLine` contém ID e nome.
- Os testes existentes de `projectReport` continuam a passar.

### Integração

- O fluxo do README: tarefa `#4` bloqueada, transição recusada, `#3` até `Done`, `#4` desbloqueada, progresso atualizado.
- Guardar, voltar a carregar e confirmar que o estado é preservado.

---

## 6. Regras de Colaboração e Git

- **Branches:** `feat/a3-parsing`, `feat/b3-dominio`, `feat/c3-menu`.
- **Commits pequenos e frequentes**, com mensagens claras
  (`feat: implementa parseProjects`, `test: cobre tarefa bloqueada`).
- **Pull Requests** para `main` com pelo menos 1 revisão de outro elemento.
- Alterações de contrato em `Model`/`Domain` exigem aviso prévio a todos.
- `test/Spec.hs` é integrado por B; A e C acrescentam grupos separados para reduzir conflitos.
- Nenhum merge para `main` sem `cabal build all` e `cabal test` a passar.

---

## 7. Critérios de Aceitação da Fase 3 (checklist coletivo)

- [ ] `cabal build all` passa sem erros nem warnings.
- [ ] `cabal test` passa na totalidade.
- [ ] `cabal run gestor-de-projetos` arranca e percorre o fluxo de demonstração.
- [ ] Não existe `undefined` em `src/` nem em `app/`.
- [ ] `Domain.hs` e `Reports.hs` não importam módulos de IO.
- [ ] `Parsing.hs` é puro e devolve `Either String` para dados inválidos.
- [ ] `Persistence.hs` isola a leitura/escrita e devolve `Left` em erros de IO/parsing.
- [ ] O parsing valida estrutura, IDs, prioridade e estado.
- [ ] A criação/edição no domínio valida nomes, prioridade, membros e dependências.
- [ ] Uma tarefa bloqueada não avança; depois de a dependência ficar `Done`, avança.
- [ ] O menu cobre todas as operações previstas na secção 2.3.
- [ ] Guardar e voltar a carregar preserva o estado.
- [ ] Um ficheiro de estado inválido impede o arranque com mensagem clara.
- [ ] `data/state.txt` está no `.gitignore`.
- [ ] `README.md`, `docs/formato_estado.md` e `docs/guiao_fase3.md` estão atualizados.
- [ ] Os testes cobrem casos normais, limite e erro.
- [ ] O guião permite apresentar e defender a aplicação.

---

## 8. Definição de "Done" por Tarefa

1. O código compila e os testes passam.
2. Tem assinatura explícita e comentários onde necessário.
3. Foi revisto por pelo menos outro elemento (PR aprovado).
4. Está integrado em `main`.
5. Se aplicável, tem teste associado.
6. Se aplicável, está refletido na documentação (`README`, `docs/`).

---

## 9. Resultado Esperado ao Final da Fase 3

1. **Aplicação integrada** — executável com menu textual e todas as operações previstas.
2. **IO separado** — `Main`/`Persistence` fazem IO; `Domain`/`Parsing`/`Reports` são puros.
3. **Persistência** — estado guardado e carregado de `data/state.txt`, com erros explícitos.
4. **Parsing seguro** — dados externos validados com `Either String` e mensagens úteis.
5. **Domínio completo** — criação de projetos/membros/tarefas, atribuição, transições e pesquisa.
6. **Testes** — parsing, persistência, criação/edição, pesquisa, relatórios e fluxo integrado.
7. **Documentação** — README final, formato do ficheiro, guião de demonstração e este plano.
8. **Defesa** — demonstração ponta a ponta e justificação das decisões de tipos, erros, IO e modularização.
