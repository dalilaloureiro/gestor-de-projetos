# Dados de Teste do Projeto

Este ficheiro documenta o conjunto de dados de demonstração usado para validar o núcleo funcional do sistema e para apoiar a apresentação da Fase 1.

## Objetivo

Os dados de teste foram desenhados para cobrir:

- projeto com membros e tarefas distintas
- tarefas em diferentes estados
- prioridades variadas
- dependências entre tarefas
- casos normais e casos limite

## Estrutura do cenário

### Projeto principal
- Nome: `gestor-de-projetos`
- Membros: Alice, Bob, Carol, David
- 9 tarefas num único projeto

### Tarefas do projeto

1. `Configurar repositório`  
   - Estado: `Done`
   - Prioridade: `3` (`High`)
   - Responsável: Alice
   - Sem dependências

2. `Criar modelo de domínio`  
   - Estado: `Done`
   - Prioridade: `3` (`High`)
   - Responsável: Alice
   - Sem dependências

3. `Implementar Domain.hs`  
   - Estado: `InProgress`
   - Prioridade: `3` (`High`)
   - Responsável: Alice
   - Sem dependências

4. `Escrever testes`  
   - Estado: `ToDo`
   - Prioridade: `2` (`Medium`)
   - Responsável: Bob
   - Depende de tarefa 3

5. `Configurar persistência`  
   - Estado: `ToDo`
   - Prioridade: `2` (`Medium`)
   - Responsável: David
   - Sem dependências

6. `Implementar Parsing.hs`  
   - Estado: `ToDo`
   - Prioridade: `3` (`High`)
   - Responsável: Alice
   - Sem dependências

7. `Implementar Reports.hs`  
   - Estado: `ToDo`
   - Prioridade: `2` (`Medium`)
   - Responsável: Carol
   - Depende da tarefa 6

8. `Interface de terminal`  
   - Estado: `ToDo`
   - Prioridade: `2` (`Medium`)
   - Responsável: David
   - Depende da tarefa 6

9. `Corrigir bug no parsing`  
   - Estado: `ToDo`
   - Prioridade: `4` (`Critical`)
   - Responsável: Bob
   - Sem dependências

## Casos cobertos

### Casos normais
- tarefa concluída
- tarefa em progresso
- tarefa por fazer
- prioridade alta, média e crítica
- membro com múltiplas tarefas
- dependências entre tarefas

### Casos limite
- projeto sem tarefas (podendo ser criado em testes de progresso)
- tarefa bloqueada por dependência não concluída
- tarefa inexistente em consultas por ID

## Como estes dados ajudam os testes

O ficheiro `data/Seed.hs` é compilado com a suite de testes (`cabal test`), pelo que os dados de demonstração são verificados a cada build. O módulo `Seed` exporta `membros`, `tarefasProjeto`, `projeto` e `estadoInicial`.

Os dados permitem validar diretamente:

- `findProject` / `findTask` / `findMember`
- `filterByStatus` / `filterByPriority` / `filterByAssignee`
- `progressProject`
- `isBlocked`

### Valores esperados sobre o seed

| Expressão | Resultado |
|---|---|
| `progressProject` | `2/9 ≈ 22.2%` (2 de 9 tarefas `Done`) |
| `isBlocked 4` | `True` (depende da tarefa 3, `InProgress`) |
| `isBlocked 3` | `False` (sem dependências) |
| `filterByStatus Done` | 2 tarefas |
| `filterByPriority 3` | 4 tarefas |
| `filterByAssignee 1` | 4 tarefas (Alice) |

A combinação de tarefas concluídas, em progresso e por fazer funciona como base para demonstrar o comportamento real do domínio em Haskell.
