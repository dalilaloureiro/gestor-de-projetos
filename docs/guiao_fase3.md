# Guião de Demonstração — Fase 3

Duração alvo: 10 minutos. A demonstração percorre a aplicação completa:
arranque, menu, regras de domínio, relatório, persistência e tratamento de
erros.

## Antes de começar

```bash
cabal build all
cabal test
```

Referir que o build passa sem warnings e que a suite tem 18 casos, todos a
passar.

Para uma demonstração limpa, garantir que não existe estado antigo:

```bash
rm -f data/state.txt
```

## 1. Arranque com o seed (1 min)

```bash
cabal run gestor-de-projetos
```

- Como não existe `data/state.txt`, a aplicação avisa que vai usar os dados de
  demonstração.
- Escolher `1` para listar os projetos; carregar Enter para voltar ao menu.
  O projeto `gestor-de-projetos` aparece com `22.2%`, nove tarefas e quatro
  membros.

## 2. Bloqueios e transições (2 min)

- Escolher `6` (mudar estado), projeto `1`, tarefa `4` e estado `InProgress`.
  A aplicação recusa com:

  ```text
  Erro: Tarefa bloqueada por dependências por concluir: #3
  ```

- Tentar `6`, projeto `1`, tarefa `4`, estado `Done`. A aplicação recusa com
  erro de transição (`ToDo -> Done`).
- Agora conduzir a tarefa `#3` até `Done`: `InProgress` → `Review` → `Done`.
- Voltar a `6`, projeto `1`, tarefa `4`, `InProgress`: já é aceite.
- Referir a ordem de validação: primeiro a transição, depois o bloqueio.

## 3. Consultas (2 min)

- `7` (filtrar tarefas), projeto `1`, critério `1`, estado `Done`.
- `7`, projeto `1`, critério `2`, prioridade `3`.
- `7`, projeto `1`, critério `3`, membro `1`.
- `8` (pesquisar), projeto `1`, texto `testes`. A pesquisa não distingue
  maiúsculas de minúsculas e procura no título e na descrição.

## 4. Criação e edição (2 min)

- `2` (criar projeto): nome `Demo`, descrição `Apresentação`.
- `3` (adicionar membro): projeto `4`, nome `Zeca`.
- `4` (criar tarefa): projeto `4`, título `Preparar demo`, descrição
  `Guião`, prioridade `2`, responsável `1`, dependências vazio.
- `5` (atribuir tarefa): projeto `4`, tarefa `1`, membro `1`.
- Referir que o domínio valida título, prioridade, membro e dependências, e
  que um erro não altera o estado em memória.

## 5. Relatório (1 min)

- `9` (relatório de projeto), projeto `1`.
- Mostrar o progresso, a contagem por estado e a lista de tarefas bloqueadas.

## 6. Persistência e reinício (1 min)

- `0` (sair, que guarda).
- Mostrar `data/state.txt` com `cat data/state.txt`.
- Voltar a arrancar e usar `1` para listar os projetos; o projeto `Demo` criado
  deve aparecer na lista.

```bash
cabal run gestor-de-projetos
```

## 7. Erro de ficheiro de estado (1 min)

- Corromper o ficheiro de propósito:

  ```bash
  echo 'Isto|nao|e|valido' > data/state.txt
  cabal run gestor-de-projetos
  ```

- A aplicação termina com uma mensagem clara e não substitui os dados pelo
  seed. Corrigir ou remover `data/state.txt` para voltar a arrancar.

## 8. Pontos a defender

- **Tipos:** `TaskStatus` como tipo de soma; `Maybe` para responsável e
  consultas; `Either String` para erros de entrada, parsing e persistência.
- **Separação de IO:** `Domain`, `Parsing` e `Reports` são puros;
  `Persistence` e `Main` fazem IO.
- **Parsing seguro:** validação de estrutura e valores com mensagens úteis;
  a validação referencial fica no domínio.
- **HOF:** `updateProject`/`updateTask` recebem a transformação; filtros e
  pesquisa usam `filter`, `map` e `foldr`.
- **Recursão:** `progressProject`; bloqueios com `filter` e `case`.
- **Testes:** casos normais, limite e erro, incluindo o fluxo do README.
