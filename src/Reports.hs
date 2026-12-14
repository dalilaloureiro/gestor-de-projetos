{-|
Module      : Reports
Description : Geração de relatórios textuais a partir do modelo

Responsável por:
- Relatório de projeto: progresso, tarefas por estado e tarefas bloqueadas
- Formatação pura (sem IO) - apenas transforma modelo em String

O relatório usa funções de 'Domain' (progressProject, isBlocked, etc.)
e composição funcional: 'filter' seleciona tarefas, 'map' transforma-as em
linhas e 'unlines'/'concat' juntam o resultado.
-}
-- Daqui só saem funções que produzem texto; quem o imprime é o Main.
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

-- Para juntar campos com separadores.
import Data.List (intercalate)
-- Progresso, filtros e bloqueios vêm do Domain.
import Domain
-- Os tipos que vamos formatar.
import Model
-- printf, para controlar o número de casas decimais.
import Text.Printf (printf)

-- Relatório de Projeto --------------------------------------------------------

-- | Relatório completo de um projeto: cabeçalho, progresso, tarefas por estado
--   e tarefas bloqueadas.
projectReport :: Project -> String
projectReport project =
  -- O relatório é montado juntando vários pedaços de texto.
  unlines
    -- Título com o nome do projeto.
    [ "== " ++ projectName project ++ " =="
    -- Percentagem de tarefas concluídas.
    , "Progresso: " ++ formatPercentage (progressProject project)
    -- Linha em branco para arejar.
    , ""
    , "Tarefas por estado:"
    ]
    -- Depois vêm as tarefas agrupadas por estado...
    -- Sintaxe: "unlines [...]" devolve um texto, e texto é uma lista de
    -- caracteres, por isso os vários pedaços podem ser juntos com "++".
    ++ projectTasksByStatus project
    -- ... o título da secção dos bloqueios...
    ++ unlines ["", "Tarefas bloqueadas:"]
    -- ... e a lista das tarefas bloqueadas.
    ++ projectBlockedTasks project

-- | Lista tarefas agrupadas por estado.
--   'map' gera uma secção por cada estado e 'concat' junta-as.
projectTasksByStatus :: Project -> String
projectTasksByStatus project =
  -- Os estados são indicados à mão, pela ordem do fluxo de trabalho.
  -- Sintaxe: "concat" transforma uma lista de textos num só.
  concat (map section [ToDo, InProgress, Review, Done])
  where
    section :: TaskStatus -> String
    section status =
      -- Só as tarefas que estão neste estado.
      let tasks = filterByStatus status (projectTasks project)
          -- Cabeçalho da secção com a contagem, por exemplo "ToDo (3)".
          title = showStatus status ++ " (" ++ show (length tasks) ++ ")"
      -- Cabeçalho seguido das tarefas, ligeiramente indentadas.
      in unlines (title : indentList (map formatTaskLine tasks))

-- | Lista as tarefas bloqueadas do projeto e as dependências que as bloqueiam.
--   'filter' escolhe as bloqueadas e 'map' formata cada uma.
projectBlockedTasks :: Project -> String
projectBlockedTasks project =
  -- Lê-se de dentro para fora: filtra, formata, indenta e junta as linhas.
  -- Sintaxe: os parênteses mostram a ordem. O mais interior (filter) corre
  -- primeiro, depois map, indentList e por fim unlines.
  unlines (indentList (map blockedLine (filter blocked (projectTasks project))))
  where
    blocked :: Task -> Bool
    -- Pergunta ao Domain se a tarefa está presa por alguma dependência.
    blocked task = isBlocked (taskId task) (projectTasks project)

    blockedLine :: Task -> String
    blockedLine task =
      -- Referência e título da tarefa...
      showTaskRef (taskId task) ++ " " ++ taskTitle task
        -- ... seguidos do que ainda falta fazer antes dela.
        ++ " (à espera de: "
        -- Os IDs pendentes, separados por vírgulas.
        ++ intercalate ", " (map showTaskRef (pendingDependencies task (projectTasks project)))
        -- Fecha o parêntese.
        ++ ")"

-- | Linha resumida de um projeto para listagens do menu.
formatProjectLine :: Project -> String
formatProjectLine project =
  -- Tudo numa só linha, com " | " a separar.
  intercalate " | "
    -- Número e nome.
    [ "#" ++ show (projectId project) ++ " " ++ projectName project
    -- Quanto já está feito.
    , "progresso: " ++ formatPercentage (progressProject project)
    -- Quantas tarefas tem.
    , "tarefas: " ++ show (length (projectTasks project))
    -- Quantas pessoas.
    , "membros: " ++ show (length (projectMembers project))
    ]

-- | Linha de um membro para listagens do menu.
formatMemberLine :: Member -> String
formatMemberLine member =
  -- Algo como "#1 Alice".
  "#" ++ show (memberId member) ++ " " ++ memberName member

-- Utilitários de formatação ---------------------------------------------------

-- | Formata percentagem com uma casa decimal
formatPercentage :: Double -> String
-- "%.1f" dá uma casa decimal; "%%" escreve o próprio símbolo de percentagem.
-- Sintaxe: o "printf" adapta-se ao tipo pedido na assinatura, neste caso
-- "Double -> String", e por isso não se escreve o argumento.
formatPercentage = printf "%.1f%%"

-- | Formata uma linha de tarefa para listagens.
--   'intercalate' junta os campos com um separador; o responsável é tratado
--   com pattern matching sobre 'Maybe'.
formatTaskLine :: Task -> String
formatTaskLine task =
  -- Os campos da tarefa, separados por barras.
  intercalate " | "
    -- Referência e título.
    [ showTaskRef (taskId task) ++ " " ++ taskTitle task
    -- Estado atual.
    , showStatus (taskStatus task)
    -- Prioridade por extenso.
    , "prioridade: " ++ showPriority (taskPriority task)
    -- Quem está encarregue.
    , "responsável: " ++ assigneeText (taskAssignee task)
    ]
  where
    assigneeText :: Maybe MemberId -> String
    -- Ainda ninguém pegou nela.
    assigneeText Nothing = "sem responsável"
    -- Mostramos o número do membro (aqui não temos o nome).
    assigneeText (Just mid) = "membro #" ++ show mid

-- | Referência curta a uma tarefa, por exemplo @#4@.
showTaskRef :: TaskId -> String
-- Cola o "#" à frente do número.
-- Sintaxe: "'#' : texto" põe um carácter à frente de um texto.
showTaskRef tid = '#' : show tid

-- | Indenta as linhas de uma lista; uma lista vazia é assinalada explicitamente.
--   'map' porque cada linha é transformada de forma independente.
indentList :: [String] -> [String]
-- Em vez de deixar a secção vazia, dizemos que não há nada.
indentList [] = ["  (nenhuma)"]
-- Dois espaços antes de cada linha.
indentList items = map ("  " ++) items
