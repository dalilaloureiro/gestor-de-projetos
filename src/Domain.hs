{-|
Module      : Domain
Description : Núcleo funcional puro - consultas, listagens, filtros e recursão


Funções puras que implementam as regras de domínio da Fase 1:
- Consultas por ID (retornam Maybe)
- Listagens de entidades
- Filtros por estado, prioridade e responsável
- Cálculos de progresso (recursão justificada)
- Deteção de bloqueios por dependências (recursão justificada)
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
    -- * Pipelines de transformação
  , taskTitles
  , taskTitlesByStatus
  , tasksOfMember
    -- * Transições de estado
  , validTransitions
  , canTransition
  , transitionTask
  , validateDependencies
    -- * Agregações
  , countByStatus
  , totalPriorityScore
    -- * Recursão justificada #1: progresso de projeto
  , progressProject
    -- * Recursão justificada #3: verificação de bloqueios
  , isBlocked
  , pendingDependencies
    -- * Formatação pura
  , showStatus
  , showPriority
  ) where

import Data.Char (isSpace, toLower)
import Data.List (find, isInfixOf)
import Data.Maybe (isNothing)
import Model

-- Consultas básicas -----------------------------------------------------------

-- | Encontra um projeto por ID
findProject :: ProjectId -> [Project] -> Maybe Project
findProject pid = find ((== pid) . projectId)

-- | Encontra uma tarefa por ID dentro de um projeto
findTask :: TaskId -> Project -> Maybe Task
findTask tid = findTaskById tid . projectTasks

-- | Encontra um membro por ID dentro de um projeto
findMember :: MemberId -> Project -> Maybe Member
findMember mid project = find ((== mid) . memberId) (projectMembers project)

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
nextProjectId projects = 1 + maximum (0 : map projectId projects)

-- | Próximo TaskId livre dentro do projeto.
nextTaskId :: Project -> TaskId
nextTaskId project = 1 + maximum (0 : map taskId (projectTasks project))

-- | Próximo MemberId livre dentro do projeto.
nextMemberId :: Project -> MemberId
nextMemberId project = 1 + maximum (0 : map memberId (projectMembers project))


-- Predicados ------------------------------------------------------------------

-- | A tarefa está no estado indicado?
--   Composição: extrai o campo e compara-o.
isStatus :: TaskStatus -> Task -> Bool
isStatus status = (== status) . taskStatus

-- | A tarefa tem a prioridade indicada?
--   Composição: o mesmo padrão de 'isStatus', para poder ser passado a um filtro.
isPriority :: Priority -> Task -> Bool
isPriority priority = (== priority) . taskPriority

-- | A tarefa está atribuída ao membro indicado?
--   Composição: compara com @Just mid@, por isso uma tarefa sem responsável
--   nunca é aceite.
isAssignee :: MemberId -> Task -> Bool
isAssignee mid = (== Just mid) . taskAssignee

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

-- Pipelines de transformação --------------------------------------------------

-- | Títulos das tarefas. 'map' porque a lista mantém o tamanho e a ordem.
taskTitles :: [Task] -> [String]
taskTitles = map taskTitle

-- | Títulos das tarefas num dado estado: pipeline @map f . filter p@.
--   'filter' seleciona as tarefas e só depois 'map' extrai os títulos, porque o
--   estado deixa de estar disponível após a transformação.
taskTitlesByStatus :: TaskStatus -> [Task] -> [String]
taskTitlesByStatus status = map taskTitle . filter (isStatus status)

-- | Tarefas de um membro no projeto.
--   Filtra as tarefas do projeto pelo responsável.
tasksOfMember :: MemberId -> Project -> [Task]
tasksOfMember mid = filter (isAssignee mid) . projectTasks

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
validateDependencies depIds allTasks = check (missingDependencies depIds allTasks)
  where
    check [] = Right depIds
    check (badId : _) = Left ("ID de dependência inexistente: " ++ show badId)

-- | IDs de dependência que não correspondem a nenhuma tarefa existente.
missingDependencies :: [TaskId] -> [Task] -> [TaskId]
missingDependencies depIds allTasks =
  filter (\depId -> isNothing (findTaskById depId allTasks)) depIds

-- | Conta tarefas num estado específico percorrendo a lista com foldr.
countByStatus :: TaskStatus -> [Task] -> Int
countByStatus status = foldr countMatching 0
  where
    countMatching :: Task -> Int -> Int
    countMatching task count
      | taskStatus task == status = count + 1
      | otherwise = count

-- | Soma as prioridades das tarefas (escala de 1 a 4) usando foldr.
totalPriorityScore :: [Task] -> Int
totalPriorityScore = foldr addPriorityScore 0
  where
    addPriorityScore :: Task -> Int -> Int
    addPriorityScore task total = taskPriority task + total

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

-- Recursão justificada #3: verificação de bloqueios ---------------------------

-- | Dependências da tarefa que ainda não estão satisfeitas, pela ordem declarada.
--   Uma dependência conta como satisfeita se existir na lista e estiver 'Done'.
--   Recursão estrutural sobre a lista de IDs (percorre uma vez, sem inverter).
pendingDependencies :: Task -> [Task] -> [TaskId]
pendingDependencies task allTasks = pending (taskDependsOn task)
  where
    pending [] = []
    pending (depId : depIds)
      | satisfied depId = pending depIds
      | otherwise = depId : pending depIds

    satisfied depId = isDone (findTaskById depId allTasks)
    isDone Nothing = False
    isDone (Just dep) = taskStatus dep == Done

-- | Uma tarefa está bloqueada quando tem pelo menos uma dependência por satisfazer.
--   Uma tarefa que não existe não está bloqueada.
isBlocked :: TaskId -> [Task] -> Bool
isBlocked tid allTasks = blocked (findTaskById tid allTasks)
  where
    blocked Nothing = False
    blocked (Just task) = not (null (pendingDependencies task allTasks))

-- | Busca auxiliar por TaskId numa lista de tarefas (recursiva)
findTaskById :: TaskId -> [Task] -> Maybe Task
findTaskById tid = find ((== tid) . taskId)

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
