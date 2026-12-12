{-|
Module      : Domain
Description : Núcleo funcional puro - consultas, listagens, filtros e recursão


Funções puras que implementam as regras de domínio da Fase 1:
- Consultas por ID (retornam Maybe)
- Listagens de entidades
- Filtros por estado, prioridade e responsável
- Cálculos de progresso (recursão justificada)
- Deteção de bloqueios por dependências
- Formatação textual de estados e prioridades

Todas as funções são puras (sem IO) e usam Maybe para
tratamento explícito de ausência.
-}
module Domain
  ( -- * Consultas básicas (retornam Maybe)
    findProject
  , findTask
  , findMember
    -- * Criação de entidades
  , createProject
  , createMember
  , createTask
    -- * Edição de entidades
  , assignTask
  , setTaskStatus
  , updateProject
  , updateTask
    -- * Pesquisa por texto
  , searchTasks
    -- * Predicados combináveis
  , isStatus
  , isPriority
  , isAssignee
    -- * Filtros
  , filterByStatus
  , filterByPriority
  , filterByAssignee
    -- * Transições de estado
  , validTransitions
  , canTransition
  , transitionTask
  , validateDependencies
    -- * Agregações
  , countByStatus
    -- * Recursão justificada #1: progresso de projeto
  , progressProject
    -- * Verificação de bloqueios
  , isBlocked
  , pendingDependencies
    -- * Formatação pura
  , showStatus
  , showPriority
  ) where

import Data.Char (isSpace, toLower)
import Data.List (isInfixOf)
import Model

-- Consultas básicas -----------------------------------------------------------

-- | Encontra um projeto por ID
findProject :: ProjectId -> [Project] -> Maybe Project
findProject _ [] = Nothing
findProject pid (project : rest)
  | projectId project == pid = Just project
  | otherwise = findProject pid rest

-- | Encontra uma tarefa por ID dentro de um projeto
findTask :: TaskId -> Project -> Maybe Task
findTask tid project = findTaskById tid (projectTasks project)

-- | Encontra um membro por ID dentro de um projeto
findMember :: MemberId -> Project -> Maybe Member
findMember mid project = findMemberIn (projectMembers project)
  where
    findMemberIn [] = Nothing
    findMemberIn (member : rest)
      | memberId member == mid = Just member
      | otherwise = findMemberIn rest

-- Criação de entidades --------------------------------------------------------

-- | Um texto é vazio quando só tem espaços.
isBlank :: String -> Bool
isBlank = all isSpace

-- | Cria um projeto sem membros nem tarefas, com o próximo ID livre.
createProject :: String -> String -> [Project] -> Either String [Project]
createProject name description projects
  | isBlank name = Left "Nome de projeto vazio"
  | otherwise =
      Right
        ( projects
            ++ [Project (nextProjectId projects) name description [] []]
        )

-- | Acrescenta um membro ao projeto, com o próximo MemberId livre.
createMember :: String -> Project -> Either String Project
createMember name project
  | isBlank name = Left "Nome de membro vazio"
  | otherwise =
      Right
        project
          { projectMembers =
              projectMembers project ++ [Member (nextMemberId project) name]
          }

-- | Cria uma tarefa em 'ToDo', validando título, prioridade, membro e dependências.
createTask
  :: String
  -> String
  -> Priority
  -> Maybe MemberId
  -> [TaskId]
  -> Project
  -> Either String Project
createTask title description priority assignee dependencies project
  | isBlank title = Left "Título de tarefa vazio"
  | priority < 1 || priority > 4 =
      Left ("Prioridade inválida: " ++ show priority)
  | otherwise = do
      checkedAssignee <- checkAssignee assignee
      checkedDependencies <- validateDependencies dependencies (projectTasks project)
      let newTask =
            Task
              (nextTaskId project)
              title
              description
              ToDo
              priority
              checkedAssignee
              checkedDependencies
      Right project { projectTasks = projectTasks project ++ [newTask] }
  where
    checkAssignee :: Maybe MemberId -> Either String (Maybe MemberId)
    checkAssignee Nothing = Right Nothing
    checkAssignee (Just mid) = case findMember mid project of
      Nothing -> Left ("Membro inexistente: " ++ show mid)
      Just _ -> Right (Just mid)

-- Edição de entidades ---------------------------------------------------------

-- | Atribui uma tarefa a um membro existente do projeto.
assignTask :: TaskId -> MemberId -> Project -> Either String Project
assignTask tid mid project = updateTask tid assign project
  where
    assign :: Task -> Either String Task
    assign task = case findMember mid project of
      Nothing -> Left ("Membro inexistente: " ++ show mid)
      Just _ -> Right task { taskAssignee = Just mid }

-- | Muda o estado de uma tarefa.
--   A ordem de validação é: tarefa existe (em 'updateTask'), transição é
--   válida, tarefa não está bloqueada. Assim, um salto de estado devolve erro
--   de transição e um avanço válido numa tarefa bloqueada devolve erro de bloqueio.
setTaskStatus :: TaskId -> TaskStatus -> Project -> Either String Project
setTaskStatus tid target project = updateTask tid changeStatus project
  where
    changeStatus :: Task -> Either String Task
    changeStatus task = do
      updated <- transitionTask task target
      case pendingDependencies task (projectTasks project) of
        [] -> Right updated
        (blocker : _) ->
          Left ("Tarefa bloqueada por dependências por concluir: #" ++ show blocker)

-- | Aplica uma transformação a um projeto existente da lista.
--   É a função de ordem superior usada pelas operações de edição.
updateProject
  :: ProjectId
  -> (Project -> Either String Project)
  -> [Project]
  -> Either String [Project]
updateProject pid change projects = case findProject pid projects of
  Nothing -> Left ("Projeto inexistente: " ++ show pid)
  Just project -> do
    updated <- change project
    Right (map (replaceProject pid updated) projects)

-- | Aplica uma transformação a uma tarefa existente do projeto.
updateTask
  :: TaskId
  -> (Task -> Either String Task)
  -> Project
  -> Either String Project
updateTask tid change project = case findTask tid project of
  Nothing -> Left ("Tarefa inexistente: " ++ show tid)
  Just task -> do
    updated <- change task
    Right project { projectTasks = map (replaceTask tid updated) (projectTasks project) }

-- | Substitui o projeto com o ID indicado pela versão atualizada.
replaceProject :: ProjectId -> Project -> Project -> Project
replaceProject pid updated current
  | projectId current == pid = updated
  | otherwise = current

-- | Substitui a tarefa com o ID indicado pela versão atualizada.
replaceTask :: TaskId -> Task -> Task -> Task
replaceTask tid updated current
  | taskId current == tid = updated
  | otherwise = current

-- Pesquisa por texto ----------------------------------------------------------

-- | Procura, sem distinguir maiúsculas de minúsculas, no título e na descrição.
--   Uma pesquisa vazia devolve todas as tarefas.
searchTasks :: String -> [Task] -> [Task]
searchTasks query tasks
  | isBlank query = tasks
  | otherwise = filter matches tasks
  where
    needle = map toLower query

    matches :: Task -> Bool
    matches task =
      needle `isInfixOf` map toLower (taskTitle task)
        || needle `isInfixOf` map toLower (taskDescription task)

-- | Próximo ProjectId livre.
nextProjectId :: [Project] -> ProjectId
nextProjectId [] = 1
nextProjectId (project : rest) = max (projectId project + 1) (nextProjectId rest)

-- | Próximo TaskId livre dentro do projeto.
nextTaskId :: Project -> TaskId
nextTaskId project = nextTaskIdIn (projectTasks project)
  where
    nextTaskIdIn [] = 1
    nextTaskIdIn (task : rest) = max (taskId task + 1) (nextTaskIdIn rest)

-- | Próximo MemberId livre dentro do projeto.
nextMemberId :: Project -> MemberId
nextMemberId project = nextMemberIdIn (projectMembers project)
  where
    nextMemberIdIn [] = 1
    nextMemberIdIn (member : rest) = max (memberId member + 1) (nextMemberIdIn rest)


-- Predicados ------------------------------------------------------------------

-- | A tarefa está no estado indicado?
isStatus :: TaskStatus -> Task -> Bool
isStatus status task = taskStatus task == status

-- | A tarefa tem a prioridade indicada?
isPriority :: Priority -> Task -> Bool
isPriority priority task = taskPriority task == priority

-- | A tarefa está atribuída ao membro indicado?
--   Uma tarefa sem responsável nunca é aceite.
isAssignee :: MemberId -> Task -> Bool
isAssignee mid task = taskAssignee task == Just mid

-- Filtros ---------------------------------------------------------------------

-- | Filtra tarefas por estado.
filterByStatus :: TaskStatus -> [Task] -> [Task]
filterByStatus status = filter (isStatus status)

-- | Filtra tarefas por prioridade.
filterByPriority :: Priority -> [Task] -> [Task]
filterByPriority priority = filter (isPriority priority)

-- | Filtra tarefas por responsável.
filterByAssignee :: MemberId -> [Task] -> [Task]
filterByAssignee mid = filter (isAssignee mid)

-- | Pares de estados cuja transição é permitida.
validTransitions :: [(TaskStatus, TaskStatus)]
validTransitions =
  [ (ToDo, InProgress)
  , (InProgress, Review)
  , (Review, Done)
  ]

-- | Verifica se a transição entre dois estados é permitida.
canTransition :: TaskStatus -> TaskStatus -> Bool
canTransition current target = (current, target) `elem` validTransitions

-- | Atualiza o estado de uma tarefa ou devolve uma mensagem de erro.
transitionTask :: Task -> TaskStatus -> Either String Task
transitionTask task target
  | canTransition (taskStatus task) target =
      Right (task { taskStatus = target })
  | otherwise =
      Left
        ( "Transição de estado inválida: "
            ++ showStatus (taskStatus task)
            ++ " -> "
            ++ showStatus target
        )

-- | Confirma que todos os IDs de dependência existem na lista de tarefas.
validateDependencies :: [TaskId] -> [Task] -> Either String [TaskId]
validateDependencies depIds allTasks =
  case missingDependencies depIds allTasks of
    [] -> Right depIds
    (badId : _) -> Left ("ID de dependência inexistente: " ++ show badId)

-- | IDs de dependência que não correspondem a nenhuma tarefa existente.
missingDependencies :: [TaskId] -> [Task] -> [TaskId]
missingDependencies depIds allTasks = filter missing depIds
  where
    missing depId =
      case findTaskById depId allTasks of
        Nothing -> True
        Just _ -> False

-- | Conta tarefas num estado específico percorrendo a lista com foldr.
countByStatus :: TaskStatus -> [Task] -> Int
countByStatus status = foldr countMatching 0
  where
    countMatching :: Task -> Int -> Int
    countMatching task count
      | taskStatus task == status = count + 1
      | otherwise = count

-- Recursão justificada #1: progresso de projeto -------------------------------

-- | Calcula o progresso de um projeto (percentagem de tarefas 'Done').
--   Justificação: percorre a lista de tarefas recursivamente para contar
--   quantas estão 'Done' e o total.
progressProject :: Project -> Double
progressProject project =
  let tasks = projectTasks project
      (done, total) = countDoneAndTotal tasks
  in if total == 0 then 0.0 else fromIntegral done / fromIntegral total * 100.0

-- | Auxiliar recursivo: conta tarefas 'Done' e total.
--   Recursão estrutural sobre a lista de tarefas.
countDoneAndTotal :: [Task] -> (Int, Int)
countDoneAndTotal [] = (0, 0)
countDoneAndTotal (t:ts) =
  let (done, total) = countDoneAndTotal ts
  in if taskStatus t == Done
        then (done + 1, total + 1)
        else (done, total + 1)

-- Verificação de bloqueios ---------------------------------------------------

-- | Dependências da tarefa que ainda não estão satisfeitas, pela ordem declarada.
--   Uma dependência conta como satisfeita se existir na lista e estiver 'Done'.
pendingDependencies :: Task -> [Task] -> [TaskId]
pendingDependencies task allTasks = filter unsatisfied (taskDependsOn task)
  where
    unsatisfied depId =
      case findTaskById depId allTasks of
        Just dep -> taskStatus dep /= Done
        Nothing -> True

-- | Uma tarefa está bloqueada quando tem pelo menos uma dependência por satisfazer.
--   Uma tarefa que não existe não está bloqueada.
isBlocked :: TaskId -> [Task] -> Bool
isBlocked tid allTasks = blocked (findTaskById tid allTasks)
  where
    blocked Nothing = False
    blocked (Just task) = not (null (pendingDependencies task allTasks))

-- | Busca auxiliar por TaskId numa lista de tarefas.
findTaskById :: TaskId -> [Task] -> Maybe Task
findTaskById _ [] = Nothing
findTaskById tid (task : rest)
  | taskId task == tid = Just task
  | otherwise = findTaskById tid rest

-- Formatação pura -------------------------------------------------------------

-- | Representação textual do estado
showStatus :: TaskStatus -> String
showStatus ToDo       = "ToDo"
showStatus InProgress = "InProgress"
showStatus Review     = "Review"
showStatus Done       = "Done"

-- | Representação textual da prioridade (1 = Low ... 4 = Critical).
showPriority :: Priority -> String
showPriority 1 = "Low"
showPriority 2 = "Medium"
showPriority 3 = "High"
showPriority 4 = "Critical"
showPriority _ = "desconhecida"
