# Formato do ficheiro de estado

O estado da aplicação é guardado em `data/state.txt`, num formato textual
próprio. Cada registo ocupa uma linha e os campos são separados por `|`.

## Registos

Um projeto começa com um registo `PROJECT`. Os registos `MEMBER` e `TASK`
seguintes pertencem ao projeto corrente:

```text
PROJECT|<id>|<nome>|<descrição>
MEMBER|<id>|<nome>
TASK|<id>|<título>|<descrição>|<estado>|<prioridade>|<responsável>|<dependências>
```

Os campos têm os seguintes significados:

- `id`: identificador inteiro positivo.
- `nome`, `título` e `descrição`: texto sem `|` nem mudanças de linha.
- `estado`: `ToDo`, `InProgress`, `Review` ou `Done`.
- `prioridade`: inteiro de 1 a 4.
- `responsável`: vazio (`Nothing`) ou o ID de um membro.
- `dependências`: vazio ou uma lista de IDs de tarefas separados por vírgulas.

Os IDs de membros e tarefas têm que ser únicos dentro do mesmo projeto.

## Exemplo

```text
PROJECT|1|gestor-de-projetos|Sistema de gestão de projetos em Haskell
MEMBER|1|Alice
MEMBER|2|Bob
TASK|1|Configurar repositório|Inicializar repo Git e CI|Done|3|1|
TASK|4|Escrever testes|Testes unitários para Domain.hs|ToDo|2|2|3

PROJECT|2|Projeto Vazio|Projeto sem tarefas nem membros
```

Neste exemplo, a tarefa `4` depende da tarefa `3`. Os projetos podem ser
separados por uma linha em branco, mas essa linha não é obrigatória.

## Regras de parsing

- O ficheiro vazio é válido e corresponde a uma lista de projetos vazia.
- Linhas em branco são ignoradas.
- Os finais de linha CRLF são aceites.
- Cada linha tem de ter o número exato de campos esperado.
- Prefixos desconhecidos são rejeitados.
- `MEMBER` e `TASK` antes de qualquer `PROJECT` são rejeitados.
- Um bloco não pode conter um segundo registo `PROJECT`.
- IDs, incluindo IDs de dependências, têm de ser inteiros positivos.
- A prioridade tem de estar entre 1 e 4.
- O estado tem de ser `ToDo`, `InProgress`, `Review` ou `Done`.
- O parsing de estado não distingue maiúsculas de minúsculas; a
  serialização usa sempre a forma canónica.
- IDs de membros e tarefas duplicados dentro do mesmo projeto são rejeitados.
- Uma lista de dependências pode ser vazia ou conter IDs separados por
  vírgulas. Espaços à volta dos IDs são aceites, mas campos vazios interiores,
  como `3,,6`, são rejeitados.
- Um responsável vazio representa `Nothing`; espaços também são aceites como
  vazio.
- Campos de texto não podem conter `|` nem mudanças de linha.

## Validação sintática e semântica

O parsing valida a estrutura e os valores escritos no ficheiro. Não valida se
os IDs de membros ou dependências correspondem a entidades existentes.

Essa validação semântica é feita pelo núcleo `Domain` ao criar ou editar
entidades. Esta separação permite guardar e carregar, por exemplo, uma tarefa
que depende da tarefa inexistente `999`; a tarefa fica guardada, mas a
validação de domínio rejeita a referência inexistente.

## Serialização

A serialização produz o mesmo formato descrito acima. Para dados válidos,
deve ser possível ler novamente o texto produzido:

```haskell
parseProjects (showProjects projetos) == Right projetos
```

O ficheiro é escrito em `data/state.txt`. A aplicação cria a pasta `data`
quando necessário e trata erros de leitura ou escrita através de `Either
String`.
