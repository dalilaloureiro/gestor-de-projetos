# Guião de Demonstração — Fase 2

Duração alvo: 5 minutos. Tudo o que se mostra abaixo já está implementado e
coberto por testes.

## Antes de começar

```bash
cabal build all
cabal test
```

Mostrar que o build passa sem warnings e que a suite termina em `PASS`
(12 casos, 91 asserções).

Abrir o `ghci` para as demonstrações:

```bash
cabal repl
> import Model
> import Domain
> import Reports
> import Seed
```

## 1. Transições de estado com `Either` — `src/Domain.hs` (1 min)

```haskell
validTransitions :: [(TaskStatus, TaskStatus)]
canTransition     :: TaskStatus -> TaskStatus -> Bool
transitionTask    :: Task -> TaskStatus -> Either String Task
```

```
> transitionTask (head tarefasProjeto) InProgress
> transitionTask (head tarefasProjeto) Done        -- Left "Transição de estado inválida: ToDo -> Done"
```

Pontos a referir: a regra avança um estado de cada vez, repetir o estado atual
ou recuar é recusado, e o `Left` explica a transição pedida.

## 2. Validação de dependências com `Either` (1 min)

```haskell
validateDependencies :: [TaskId] -> [Task] -> Either String [TaskId]
```

```
> validateDependencies [3, 6] tarefasProjeto        -- Right [3,6]
> validateDependencies [999] (projectTasks projetoIncompleto)
                                                    -- Left "ID de dependência inexistente: 999"
```

Referir que `isBlocked` (Fase 1) continua separado: valida existência de IDs,
não o estado das dependências.

## 3. HOF, predicados e pipelines (1 min)

```
> filterByStatus Done tarefasProjeto
> filterByPriority 3 tarefasProjeto
> filterByAssignee 1 tarefasProjeto
> taskTitlesByStatus Done tarefasProjeto
> tasksOfMember 1 projeto
```

Referir: `filterByStatus status = filter (isStatus status)` — o predicado é
composto e passado como argumento a `filter`; `taskTitlesByStatus` é
`map taskTitle . filter (isStatus status)`.

## 4. Agregações com `foldr` (30 s)

```
> countByStatus Done tarefasProjeto
> totalPriorityScore tarefasProjeto
```

Referir: ambas percorrem a lista com `foldr` e acumulador, e não com
`length`/`sum` disfarçados.

## 5. Relatório puro — `src/Reports.hs` (1 min)

```
> putStrLn (projectReport projeto)
```

Mostrar cabeçalho, progresso (22.2%), contagem por estado e lista de tarefas
bloqueadas. Referir que `Reports` não faz IO: recebe `Project` e devolve
`String`.

## 6. Cenários de erro sobre o seed (30 s)

```
> progressProject projetoVazio               -- 0.0
> tasksOfMember 6 projetoIncompleto          -- []
> validateDependencies [999] (projectTasks projetoIncompleto)
> isBlocked 11 (projectTasks projetoIncompleto) -- True
```

Cenários documentados em `docs/dados_teste_fase2.md` e verificados pelos
testes `testSeed*` em `test/Spec.hs`.

## Perguntas previsíveis do professor

- **Onde está uma HOF vossa, que receba uma função?** Não existe: usamos a HOF
  da biblioteca (`filter`, `map`, `foldr`, `maybe`, `concatMap`) e o currying
  dos filtros. Uma função que recebesse um predicado foi removida na
  simplificação por não ser usada.
- **Porque `Priority` é `Int` e não um ADT?** A prioridade é uma escala
  ordenada de 1 a 4, por isso a ordem numérica é a ordem semântica; o ADT
  `Sprint` e a prioridade efetiva foram removidos por não serem necessários.
- **Porque não há criação de entidades?** A criação e edição pertencem à
  Fase 3, a par do parsing e da persistência.
- **`Parsing` e `Persistence` continuam `undefined`?** Sim, são stubs com
  assinaturas, para fixar o contrato dos módulos até à Fase 3.
