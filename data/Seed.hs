-- Dados de demonstração (seed) para o projeto

-- Dados inventados para experimentar a aplicação sem começar do zero.
module Seed
  ( membros
  , tarefasProjeto
  , projeto
  , projetoVazio
  , projetoIncompleto
  , estadoInicial
  ) where

import Model

-- Membros da equipa
membros :: [Member]
-- Quatro pessoas: ID e nome.
membros =
  [ Member 1 "Alice"
  , Member 2 "Bob"
  , Member 3 "Carol"
  , Member 4 "David"
  ]

-- Tarefas do projeto
tarefasProjeto :: [Task]
tarefasProjeto =
  -- Ordem dos campos: ID, título, descrição, estado, prioridade, responsável,
  -- dependências.
  -- Já concluída.
  [ Task 1 "Configurar repositório" "Inicializar repo Git e CI" Done 3 (Just 1) []
  -- Também já está feita.
  , Task 2 "Criar modelo de domínio" "Definir ADTs e records em Model.hs" Done 3 (Just 1) []
  -- A que está a ser trabalhada neste momento.
  , Task 3 "Implementar Domain.hs" "Funções puras: consultas, filtros, progresso" InProgress 3 (Just 1) []
  -- Depende da 3, por isso ainda está bloqueada.
  , Task 4 "Escrever testes" "Testes unitários para Domain.hs" ToDo 2 (Just 2) [3]
  -- Sem dependências, pode começar quando se quiser.
  , Task 5 "Configurar persistência" "Leitura/escrita de ficheiros em Persistence.hs" ToDo 2 (Just 4) []
  -- Também livre para começar.
  , Task 6 "Implementar Parsing.hs" "Parsing de ficheiros e entrada do utilizador" ToDo 3 (Just 1) []
  -- Só avança depois de a 6 estar feita.
  , Task 7 "Implementar Reports.hs" "Relatórios de projeto" ToDo 2 (Just 3) [6]
  -- Tal como a 7, espera pela 6.
  , Task 8 "Interface de terminal" "Menu textual em Main.hs" ToDo 2 (Just 4) [6]
  -- A única com prioridade crítica.
  , Task 9 "Corrigir bug no parsing" "Parsing falha com datas inválidas" ToDo 4 (Just 2) []
  ]

-- Projeto principal
projeto :: Project
-- Junta os membros e as tarefas definidos acima.
projeto = Project 1 "gestor-de-projetos" "Sistema de gestão de projetos em Haskell" membros tarefasProjeto

-- Cenário limite: projeto sem tarefas nem membros -----------------------------

-- | Projeto sem tarefas e sem membros.
--   Serve para testar o progresso (0%) e as consultas que falham.
projetoVazio :: Project
-- As duas listas vazias, de propósito.
projetoVazio = Project 2 "Projeto Vazio" "Projeto sem tarefas nem membros" [] []

-- Cenário de erro: tarefa sem responsável e dependência inexistente ----------

membrosIncompletos :: [Member]
-- Uma equipa só para este cenário.
membrosIncompletos =
  [ Member 5 "Eve"
  , Member 6 "Frank"   -- sem tarefas atribuídas
  ]

tarefasIncompletas :: [Task]
-- Tarefas com problemas, para testar como o programa reage.
tarefasIncompletas =
  -- Nothing: ninguém ficou com ela.
  [ Task 10 "Tarefa sem responsável" "Tarefa ainda por atribuir" ToDo 2 Nothing []
  -- A tarefa 999 não existe.
  , Task 11 "Tarefa com dependência inexistente" "Depende da tarefa 999, que não existe" ToDo 3 (Just 5) [999]
  ]

-- | Projeto com os cenários de erro: tarefa sem responsável, membro sem tarefas
--   e dependência apontada a um ID inexistente.
projetoIncompleto :: Project
projetoIncompleto =
  -- Projeto número 3, com os dados problemáticos acima.
  Project 3 "Projeto Incompleto" "Projeto com cenários de erro e limite" membrosIncompletos tarefasIncompletas

-- Lista inicial de projetos
estadoInicial :: [Project]
-- É com estes três projetos que a aplicação arranca se não houver ficheiro.
estadoInicial = [projeto, projetoVazio, projetoIncompleto]
