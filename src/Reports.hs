{-|
Module      : Reports
Description : Geração de relatórios textuais a partir do modelo

Responsável por:
- Relatório de projeto: progresso, tarefas por estado e tarefas bloqueadas
- Formatação pura (sem IO) - apenas transforma modelo em String

O relatório usa funções de 'Domain' (progressProject, isBlocked, etc.)
e composição funcional: 'filter' seleciona tarefas, 'map' transforma-as em
linhas e 'unlines'/'concatMap' juntam o resultado.
-}
module Reports
  ( -- * Relatório de Projeto
    projectReport
    -- * Linhas de listagem
  , formatProjectLine
  , formatMemberLine
    -- * Utilitários de formatação
  , formatPercentage
  , formatTaskLine
  ) where

import Data.List (intercalate)
import Domain
import Model
import Text.Printf (printf)

-- Relatório de Projeto --------------------------------------------------------

-- | Relatório completo de um projeto: cabeçalho, progresso, tarefas por estado
--   e tarefas bloqueadas.
projectReport :: Project -> String
projectReport project =
  concat
    [ unlines
        [ "== " ++ projectName project ++ " =="
        , "Progresso: " ++ formatPercentage (progressProject project)
        , ""
        , "Tarefas por estado:"
        ]
    , projectTasksByStatus project
    , unlines ["", "Tarefas bloqueadas:"]
    , projectBlockedTasks project
    ]

-- | Lista tarefas agrupadas por estado.
--   'concatMap' gera uma secção por cada estado do tipo 'TaskStatus' e junta-as.
projectTasksByStatus :: Project -> String
projectTasksByStatus project = concatMap section [minBound .. maxBound]
  where
    section :: TaskStatus -> String
    section status =
      let tasks = filterByStatus status (projectTasks project)
          title = showStatus status ++ " (" ++ show (length tasks) ++ ")"
      in unlines (title : indentList (map formatTaskLine tasks))

-- | Lista as tarefas bloqueadas do projeto e as dependências que as bloqueiam.
--   Pipeline: 'filter' escolhe as bloqueadas e 'map' formata cada uma.
projectBlockedTasks :: Project -> String
projectBlockedTasks project =
  unlines . indentList . map blockedLine . filter blocked $ projectTasks project
  where
    blocked :: Task -> Bool
    blocked = (`isBlocked` projectTasks project) . taskId

    blockedLine :: Task -> String
    blockedLine task =
      showTaskRef (taskId task) ++ " " ++ taskTitle task
        ++ " (à espera de: "
        ++ intercalate ", " (map showTaskRef (pendingDependencies task (projectTasks project)))
        ++ ")"

-- | Linha resumida de um projeto para listagens do menu.
formatProjectLine :: Project -> String
formatProjectLine project =
  intercalate " | "
    [ "#" ++ show (projectId project) ++ " " ++ projectName project
    , "progresso: " ++ formatPercentage (progressProject project)
    , "tarefas: " ++ show (length (projectTasks project))
    , "membros: " ++ show (length (projectMembers project))
    ]

-- | Linha de um membro para listagens do menu.
formatMemberLine :: Member -> String
formatMemberLine member =
  "#" ++ show (memberId member) ++ " " ++ memberName member

-- Utilitários de formatação ---------------------------------------------------

-- | Formata percentagem com uma casa decimal
formatPercentage :: Double -> String
formatPercentage = printf "%.1f%%"

-- | Formata uma linha de tarefa para listagens.
--   'intercalate' junta os campos com um separador; 'maybe' (HOF) aplica
--   'showMemberRef' só quando existe responsável.
formatTaskLine :: Task -> String
formatTaskLine task =
  intercalate " | "
    [ showTaskRef (taskId task) ++ " " ++ taskTitle task
    , showStatus (taskStatus task)
    , "prioridade: " ++ showPriority (taskPriority task)
    , "responsável: " ++ maybe "sem responsável" showMemberRef (taskAssignee task)
    ]
  where
    showMemberRef :: MemberId -> String
    showMemberRef mid = "membro #" ++ show mid

-- | Referência curta a uma tarefa, por exemplo @#4@.
showTaskRef :: TaskId -> String
showTaskRef tid = '#' : show tid

-- | Indenta as linhas de uma lista; uma lista vazia é assinalada explicitamente.
--   'map' porque cada linha é transformada de forma independente.
indentList :: [String] -> [String]
indentList [] = ["  (nenhuma)"]
indentList items = map ("  " ++) items
