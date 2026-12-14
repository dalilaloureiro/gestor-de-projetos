{-|
Module      : Model
Description : Modelo de domínio do gestor de projetos
Copyright   : (c) 2024 Francisco, Dalila, Duarte
License     : MIT
Maintainer  : exemplo@universidade.pt

Tipos algébricos e records que modelam o domínio de gestão de projetos:
projetos, tarefas e membros.

A modelação segue os princípios da Programação Funcional:
- Tipos de soma (sum types) para estados finitos (`TaskStatus`)
- Records para entidades com campos nomeados
- Maybe para campos opcionais (ex.: responsável)
- Listas para relações 1:N (tarefas de um projeto)
- Derivação de typeclasses padrão para igualdade, exibição e enumeração
-}
-- O módulo se chama Model e só deixa sair o que está nesta lista.
module Model
  ( -- * Identificadores
    ProjectId
  , TaskId
  , MemberId
    -- * Tipos de soma (estados)
  , TaskStatus (..)
    -- * Escala de prioridade (sinónimo de Int)
  , Priority
    -- * Entidades
  , Member (..)
  , Task (..)
  , Project (..)
  ) where

-- | Identificador único de projeto
-- Os três IDs são apenas Int com outro nome. O compilador não os distingue,
-- mas quem lê a assinatura percebe logo de que ID se trata.
type ProjectId = Int

-- | Identificador único de tarefa
type TaskId = Int

-- | Identificador único de membro
type MemberId = Int

-- | Estado de uma tarefa.
--   Transições válidas: ToDo -> InProgress -> Review -> Done
-- Uma tarefa só pode estar num destes quatro estados, não há outra hipótese.
-- Sintaxe: "data" cria um tipo novo. Cada "|" lê-se como "ou", e cada nome
-- à direita é um construtor, ou seja, um valor possível desse tipo.
data TaskStatus
  -- Ainda por começar.
  = ToDo
  -- Alguém já está a trabalhar nela.
  | InProgress
  -- Feita, mas à espera de revisão.
  | Review
  -- Concluída.
  | Done
  -- Eq deixa comparar estados com (==); Show deixa convertê-los em texto.
  deriving (Eq, Show)

-- | Prioridade de uma tarefa, numa escala de 1 a 4:
--   1 = Low, 2 = Medium, 3 = High, 4 = Critical.
--   A ordem numérica é a ordem semântica, por isso subir um nível é somar 1.
-- Mais um sinónimo de Int. O intervalo de 1 a 4 não é garantido pelo tipo,
-- por isso é validado quando se cria ou se lê uma tarefa.
type Priority = Int

-- | Membro da equipa
-- Um membro é só um número e um nome.
data Member = Member
  -- Número do membro (único dentro do projeto).
  { memberId   :: MemberId
  -- Nome da pessoa.
  , memberName :: String
  -- Permite comparar e mostrar membros, o que dá muito jeito nos testes.
  } deriving (Eq, Show)

-- | Tarefa individual
-- Tudo o que sabemos sobre uma tarefa.
-- Sintaxe: o primeiro "Task" é o nome do tipo, o segundo é o construtor.
-- Entre chavetas vão os campos (record), cada um como "nome :: Tipo".
-- Cada campo funciona também como função: "taskTitle tarefa" dá o título.
-- "Maybe X" é "Nothing" ou "Just x"; "[X]" é uma lista de X.
data Task = Task
  -- Número da tarefa dentro do projeto.
  { taskId          :: TaskId
  -- Título curto, o que aparece nas listagens.
  , taskTitle       :: String
  -- Explicação mais longa do que há a fazer.
  , taskDescription :: String
  -- Em que ponto do fluxo está.
  , taskStatus      :: TaskStatus
  -- Urgência, de 1 (baixa) a 4 (crítica).
  , taskPriority    :: Priority
  -- Maybe porque a tarefa pode ainda não ter responsável (Nothing).
  , taskAssignee    :: Maybe MemberId
  -- IDs das tarefas que têm de estar Done antes de esta poder avançar.
  , taskDependsOn   :: [TaskId]
  } deriving (Eq, Show)

-- | Projeto contendo tarefas e membros
-- O projeto junta tudo: os dados dele, a equipa e as tarefas.
data Project = Project
  -- Número do projeto.
  { projectId     :: ProjectId
  -- Nome do projeto.
  , projectName   :: String
  -- Descrição em texto livre.
  , projectDesc   :: String
  -- Pessoas que fazem parte deste projeto.
  , projectMembers :: [Member]
  -- Tarefas deste projeto.
  , projectTasks  :: [Task]
  } deriving (Eq, Show)

-- Nota: os getters são gerados automaticamente pela sintaxe de record:
--   taskStatus :: Task -> TaskStatus
--   projectTasks, projectMembers :: Project -> ...
-- Estão disponíveis para uso direto via a exportação dos construtores de record (..)