# Relatório Final — gestor-de-projetos

Relatório técnico da Fase 3, organizado segundo a estrutura pedida no
`Framework para Trabalho Prático de Programação Funcional`.

## 1. Projeto

Equipas pequenas gerem projetos em folhas de cálculo e listas soltas. Quando o
trabalho cresce, deixa de ser possível ver ao mesmo tempo o estado das tarefas,
a prioridade de cada uma, o que está bloqueado à espera de outra tarefa e
quanto já avançou o projeto.

O **gestor-de-projetos** é uma aplicação de linha de comandos em Haskell que
reúne essa informação num sítio só: guarda projetos, tarefas e membros, aplica
as regras de transição de estado e de dependências, e apresenta o estado do
trabalho em relatórios.

Objetivos principais:

- modelar o domínio com tipos algébricos e records claros;
- concentrar a lógica num núcleo funcional puro;
- tratar ausência e erro com `Maybe` e `Either`;
- persistir o estado num formato textual simples;
- demonstrar os conceitos da UC (recursão, HOF, `map`/`filter`/`fold`,
  composição, modularização e testes).

## 2. Requisitos

Funcionalidades implementadas:

- listar, consultar e criar projetos;
- adicionar membros a um projeto;
- criar tarefas com prioridade, responsável opcional e dependências;
- atribuir tarefas a membros;
- mudar o estado de uma tarefa (`ToDo → InProgress → Review → Done`);
- filtrar tarefas por estado, prioridade ou responsável;
- pesquisar tarefas por texto no título e na descrição;
- imprimir o relatório de um projeto;
- guardar e carregar o estado em `data/state.txt`.

Requisitos transversais:

- funções puras predominantes no núcleo;
- assinaturas explícitas nas funções principais;
- IO limitado à interação com o utilizador e aos ficheiros;
- mensagens de erro explícitas para dados externos inválidos;
- testes das funções principais e dos casos limite;
- README e documentação de apoio.

## 3. Modelo

Os tipos estão em `src/Model.hs`.

| Tipo | Definição | Decisão |
|---|---|---|
| `ProjectId`, `TaskId`, `MemberId` | `type ... = Int` | Simplicidade e legibilidade; não se introduziu `newtype`. |
| `TaskStatus` | `ToDo \| InProgress \| Review \| Done` | Tipo de soma para estados finitos e transições válidas. |
| `Priority` | `type Priority = Int` (1–4) | Escala numérica ordenada: subir de prioridade é somar 1. |
| `Member` | `memberId`, `memberName` | Record simples para a equipa. |
| `Task` | id, título, descrição, estado, prioridade, responsável, dependências | Relações 1:N com listas; responsável opcional com `Maybe`. |
| `Project` | id, nome, descrição, membros, tarefas | Agrega membros e tarefas do projeto. |

Decisões relevantes:

- **Sem `Sprint`**: o ADT foi removido por não acrescentar regras ao domínio.
- **Prioridade como `Int` de 1 a 4**: evita um ADT redundante e mantém a ordem
  semântica.
- **Responsável como `Maybe MemberId`**: representa explicitamente tarefas por
  atribuir.
- **Dependências como `[TaskId]`**: permitem a deteção de bloqueios.
- **IDs como `Int`**: mantém o modelo simples e os erros legíveis.

Limitações do modelo: não há datas, não há deteção de ciclos de dependências
(um ciclo comporta-se como bloqueio) e não há eliminação de entidades.

## 4. Arquitetura

| Módulo | Responsabilidade | IO? |
|---|---|---|
| `Model` | Tipos de domínio | Não |
| `Domain` | Regras puras: consultas, criação, edição, transições, filtros, progresso, bloqueios, pesquisa | Não |
| `Parsing` | Conversão texto ↔ modelo, com validação | Não |
| `Persistence` | Leitura/escrita do ficheiro de estado | Sim |
| `Reports` | Formatação textual pura | Não |
| `Main` | Menu, prompts, integração e tratamento de erros | Sim |

Fluxo de dados:

```text
Main (IO) -> Persistence (IO) -> Parsing (puro) -> [Project]
[Project] -> Domain (puro) -> [Project] -> Reports (puro) -> String -> Main (IO)
```

O núcleo (`Domain`, `Parsing`, `Reports`) não importa módulos de IO, o que
permite testá-lo sem ficheiros nem terminal. A persistência isola o IO e
devolve `Either String` para erros de leitura, escrita e parsing.

## 5. Programação funcional

- **Pattern matching**: transições de estado, parsing de linhas, formatação e
  validação de prefixos (`PROJECT`, `MEMBER`, `TASK`).
- **Recursão justificada**: `progressProject` conta tarefas concluídas com
  `countDoneAndTotal`.
- **Deteção de bloqueios**: `pendingDependencies` usa `filter` e `case` para
  determinar as dependências por satisfazer.
- **Funções de ordem superior**: predicados (`isStatus`, `isPriority`,
  `isAssignee`) passados a `filter`; `updateProject`/`updateTask` recebem a
  transformação a aplicar a uma entidade; pattern matching sobre `Maybe`
  formata o responsável.
- **`map` / `filter` / `fold`**: `filter` nos filtros e na pesquisa; `map` e
  `concat` nos relatórios e listagens; `foldr` em `countByStatus`.
- **Composição**: `filterByStatus status = filter (isStatus status)`;
  formatação por composição em `Reports`.
- **`Maybe`**: `findProject`, `findTask`, `findMember`; responsável opcional.
- **`Either`**: transições inválidas, dependências inexistentes, criação e
  edição inválidas, parsing e persistência.
- **Imutabilidade**: as edições devolvem cópias atualizadas com sintaxe de
  record update; não há mutação.

## 6. Tratamento de erros

Há duas camadas de validação, deliberadamente separadas:

1. **Sintaxe (`Parsing`)**: valida número de campos, IDs positivos, prioridade
   1–4, estado reconhecido, IDs duplicados, prefixos desconhecidos e linhas
   antes de `PROJECT`.
2. **Semântica (`Domain`)**: valida nomes vazios, existência de membros e de
   dependências, transições e bloqueios.

As mensagens indicam o valor que falhou, por exemplo:

```text
ID de dependência inexistente: 999
Transição de estado inválida: ToDo -> Done
Tarefa bloqueada por dependências por concluir: #3
Tarefa inexistente: 42
Membro inexistente: 7
```

A ordem de validação de `setTaskStatus` é: tarefa existe → transição válida →
tarefa não bloqueada. Assim, `ToDo -> Done` devolve erro de transição e
`ToDo -> InProgress` numa tarefa bloqueada devolve erro de bloqueio.

Na persistência, erros de IO são convertidos em `Left String`; um ficheiro de
estado inválido impede o arranque com uma mensagem que permite corrigir ou
remover o ficheiro, sem substituir dados silenciosamente pelo seed.

No menu, um `Left` imprime o erro e mantém o estado em memória, permitindo
tentar outra operação.

## 7. Testes

A suite usa HUnit e tem 18 casos, em `test/Spec.hs`. Cada grupo cobre casos
normais, limites e situações de erro:

| Grupo | Cobertura |
|---|---|
| `testConsultas` | `findProject`, `findTask`, `findMember`; IDs inexistentes. |
| `testFiltros` | filtros por estado, prioridade e responsável. |
| `testTransicoes` | transições válidas, inválidas e todas as combinações de estados. |
| `testValidacaoDependencias` | dependências existentes, inexistentes e lista vazia. |
| `testAgregacoes` | `countByStatus` com `foldr`; listas vazias. |
| `testProgresso` | progresso com metade concluída e projeto sem tarefas. |
| `testBloqueios` | dependências concluídas, pendentes, inexistentes e tarefa ausente. |
| `testFormatacao` | estados, prioridades, percentagens e linhas de tarefa. |
| `testRelatorio` | progresso e contagens no relatório de projeto. |
| `testSeedCasosNormais` / `testSeedCasosErro` | dados de demonstração e cenários de erro. |
| `testParsing` | linhas válidas, listas de IDs, responsável opcional, ficheiro vazio e round-trip. |
| `testPersistence` | guardar/carregar em ficheiro temporário e ficheiro inexistente. |
| `testCriacao` | criação de projetos, membros e tarefas; validações. |
| `testEdicao` | atribuição, mudança de estado, transição inválida, bloqueio e IDs inexistentes. |
| `testPesquisa` | título, descrição, capitalização e pesquisa vazia. |
| `testRelatoriosMenu` | linhas de listagem de projetos e membros. |
| `testIntegracao` | fluxo do README: `#4` bloqueada, `#3` até `Done`, `#4` desbloqueada, progresso 50%. |

Execução:

```bash
cabal build all   # sem warnings
cabal test        # 18 casos
```

## 8. Evolução

- **Fase 1**: modelo de domínio, consultas, filtros, progresso e deteção de
  bloqueios, com recursão justificada.
- **Fase 2**: transições com `Either`, validação de dependências, HOF,
  agregações com `fold`, relatório puro e dados de erro/limite. Nesta fase
  foram removidos o ADT `Sprint` e a prioridade efetiva, por não acrescentarem
  regras.
- **Fase 3**: parsing e persistência, criação e edição de entidades, pesquisa,
  menu textual, testes de integração e documentação final.

Na consolidação final removeram-se funções de demonstração que a aplicação não
usava (`totalPriorityScore`, `taskTitles`, `taskTitlesByStatus`,
`tasksOfMember`) e os documentos históricos das fases anteriores, para manter
a solução pequena e clara, como a secção 13 do framework recomenda. O conceito
de `fold` mantém-se em `countByStatus`; `map`, `filter` e composição continuam
presentes nos filtros, na pesquisa e nos relatórios.

## 9. Conclusões

Limitações:

- não há eliminação de projetos, tarefas ou membros;
- a edição está limitada ao estado e ao responsável das tarefas;
- não há deteção de ciclos de dependências (um ciclo conta como bloqueio);
- não há datas nem tipos próprios para IDs;
- o formato de estado é textual e não suporta `|` nem mudanças de linha nos
  campos de texto;
- o seed é usado apenas quando não existe ficheiro de estado.

Extensões possíveis:

- deteção de ciclos e ordenação topológica das tarefas;
- eliminação com confirmação e regras de integridade;
- edição de título, descrição e prioridade;
- relatórios adicionais (carga por membro, atrasos);
- formato JSON ou outro formato estruturado;
- datas com `Day`/`time` e `newtype` para os IDs.

## 10. Contribuições

| Elemento | Âmbito |
|---|---|
| **Duarte (A)** | Formato do ficheiro de estado, `Parsing`, `Persistence`, tratamento de erros de IO/parsing e testes de parsing/persistência. |
| **Dalila (B)** | Criação e edição de entidades, pesquisa, HOF `updateProject`/`updateTask`, testes de domínio e integração da suite. |
| **Francisco (C)** | Linhas de listagem em `Reports`, menu e integração em `Main`, README e guião de demonstração. |

Todos os elementos participaram na revisão do modelo, das regras de domínio e
da demonstração final.
