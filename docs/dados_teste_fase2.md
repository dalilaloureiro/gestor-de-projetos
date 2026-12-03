# Dados de Teste — Fase 2

Cenários de erro e limite acrescentados a `data/Seed.hs` na Fase 2, para além
do cenário normal já descrito em `docs/dados_teste.md`.

## Objetivo

Os dados da Fase 1 cobrem apenas percursos normais. Estes cenários existem
para que as situações de erro sejam demonstráveis sobre dados reais e não
apenas sobre fixtures criados dentro dos testes:

- projeto sem tarefas
- tarefa sem responsável
- membro sem tarefas atribuídas
- tarefa com dependência apontada a um ID inexistente

## O que não mudou

O projeto principal (`projeto`, id 1) mantém as 9 tarefas e os 4 membros. As
percentagens, contagens de filtros e bloqueios usados nos testes da Fase 1
continuam válidos.

## Estrutura dos cenários novos

`estadoInicial` passa a ter três projetos: `projeto` (id 1),
`projetoVazio` (id 2) e `projetoIncompleto` (id 3).

### Projeto sem tarefas — `projetoVazio`

- Nome: `Projeto Vazio`
- Sem membros e sem tarefas

### Projeto com cenários de erro — `projetoIncompleto`

- Nome: `Projeto Incompleto`
- Membros: Eve (5), com tarefa atribuída; Frank (6), sem tarefas
- Tarefas:
  1. `Tarefa sem responsável` — `ToDo`, prioridade `2`, responsável `Nothing`, sem dependências
  2. `Tarefa com dependência inexistente` — `ToDo`, prioridade `3`, responsável Eve (5), depende de `999`

## Resultados esperados

| Cenário | Expressão | Resultado |
|---|---|---|
| Projeto sem tarefas | `progressProject projetoVazio` | `0.0` |
| Projeto sem tarefas | `findTask 1 projetoVazio` | `Nothing` |
| Projeto sem membros | `findMember 1 projetoVazio` | `Nothing` |
| Tarefa sem responsável | `taskAssignee` da tarefa 10 | `Nothing` |
| Tarefa sem responsável | `isAssignee 5` na tarefa 10 | `False` |
| Tarefa sem responsável | `filterByAssignee 5 (projectTasks projetoIncompleto)` | só a tarefa `11` |
| Membro sem tarefas | `tasksOfMember 6 projetoIncompleto` | `[]` |
| Dependência inexistente | `validateDependencies [999] (projectTasks projetoIncompleto)` | `Left "ID de dependência inexistente: 999"` |
| Dependências existentes | `validateDependencies [10, 11] (projectTasks projetoIncompleto)` | `Right [10, 11]` |
| Dependência inexistente | `isBlocked 11 (projectTasks projetoIncompleto)` | `True` |
| Consultas falhadas | `findProject 99 estadoInicial`, `findTask 99`, `findMember 99` | `Nothing` |

## Como estes dados ajudam os testes

Os cenários são verificados em `test/Spec.hs` pelos testes
`testSeedEmptyProject`, `testSeedUnassignedTask`, `testSeedMemberWithoutTasks`,
`testSeedMissingDependency` e `testSeedMissingIds`, que confirmam
explicitamente `Just`/`Nothing` e `Right`/`Left`.

Como `Seed` é compilado com a suite, os dados de demonstração não podem ficar
desatualizados em relação ao modelo sem que `cabal test` falhe.
