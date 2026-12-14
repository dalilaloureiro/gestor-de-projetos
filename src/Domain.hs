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
  -- Tudo o que está nesta lista pode ser usado fora do módulo; o resto é interno.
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

-- isSpace serve para detetar texto em branco; toLower para ignorar maiúsculas.
import Data.Char (isSpace, toLower)
-- isInfixOf diz se um texto aparece dentro de outro (usado na pesquisa).
import Data.List (isInfixOf)
-- Os tipos do nosso domínio (Project, Task, Member...).
import Model

-- Consultas básicas -----------------------------------------------------------

-- | Encontra um projeto por ID
findProject :: ProjectId -> [Project] -> Maybe Project
-- Chegámos ao fim da lista sem encontrar: não há projeto.
-- Sintaxe: a função é definida por várias equações e o Haskell usa a primeira
-- cujo padrão encaixar. "_" é um argumento que não interessa, "[]" é a lista
-- vazia e "(x : resto)" separa a cabeça da lista do resto.
-- As barras "|" são guardas: condições testadas de cima para baixo;
-- "otherwise" é o "senão".
findProject _ [] = Nothing
-- Separa o primeiro projeto dos restantes.
findProject pid (project : rest)
  -- É este? Então devolvemo-lo dentro de um Just.
  | projectId project == pid = Just project
  -- Senão, continua a procurar no resto da lista.
  | otherwise = findProject pid rest

-- | Encontra uma tarefa por ID dentro de um projeto
findTask :: TaskId -> Project -> Maybe Task
-- Vai buscar as tarefas do projeto e procura lá dentro.
findTask tid project = findTaskById tid (projectTasks project)

-- | Encontra um membro por ID dentro de um projeto
findMember :: MemberId -> Project -> Maybe Member
-- A procura é feita na lista de membros do projeto.
-- Sintaxe: o "where" define auxiliares que só existem dentro desta função e
-- que veem os argumentos dela (por isso "mid" não é passado de novo).
findMember mid project = findMemberIn (projectMembers project)
  where
    -- Lista esgotada: o membro não existe.
    findMemberIn [] = Nothing
    -- Olha para o primeiro e guarda os outros para depois.
    findMemberIn (member : rest)
      -- Encontrado.
      | memberId member == mid = Just member
      -- Ainda não é este, segue em frente.
      | otherwise = findMemberIn rest

-- Criação de entidades --------------------------------------------------------

-- | Um texto é vazio quando só tem espaços.
isBlank :: String -> Bool
-- "all" só dá True se todos os caracteres forem espaços (ou se não houver nenhum).
isBlank = all isSpace

-- | Cria um projeto sem membros nem tarefas, com o próximo ID livre.
createProject :: String -> String -> [Project] -> Either String [Project]
createProject name description projects
  -- Não aceitamos projetos sem nome.
  | isBlank name = Left "Nome de projeto vazio"
  -- Caso contrário, devolvemos a lista nova dentro de um Right.
  | otherwise =
      Right
        -- A lista antiga não muda; criamos outra com o projeto novo no fim.
        ( projects
            -- O projeto nasce sem membros e sem tarefas (as duas listas vazias).
            ++ [Project (nextProjectId projects) name description [] []]
        )

-- | Acrescenta um membro ao projeto, com o próximo MemberId livre.
createMember :: String -> Project -> Either String Project
createMember name project
  -- Mesma regra: nome em branco não passa.
  | isBlank name = Left "Nome de membro vazio"
  -- Se estiver tudo bem, devolve o projeto já com o membro.
  | otherwise =
      Right
        -- Sintaxe de record: cópia do projeto, só com este campo diferente.
        project
          { projectMembers =
              -- O novo membro vai para o fim, com o próximo número livre.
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
-- Sintaxe: os nomes antes do "=" são os argumentos, pela ordem da assinatura.
-- Na assinatura, o último tipo (depois da última seta) é o do resultado.
-- "Either String Project" é "Left mensagem" (erro) ou "Right projeto".
createTask title description priority assignee dependencies project
  -- Primeiro as validações simples: título preenchido...
  | isBlank title = Left "Título de tarefa vazio"
  -- ... e prioridade dentro do intervalo.
  | priority < 1 || priority > 4 =
      Left ("Prioridade inválida: " ++ show priority)
  -- Daqui para baixo, o "do" para no primeiro Left que aparecer.
  -- Sintaxe: num "do" sobre Either, "x <- expressão" tira o valor de dentro
  -- do Right. Se vier um Left, a função acaba ali e devolve esse erro.
  | otherwise = do
      -- O responsável indicado tem de existir no projeto.
      checkedAssignee <- checkAssignee assignee
      -- E as dependências têm de apontar para tarefas que existem.
      checkedDependencies <- validateDependencies dependencies (projectTasks project)
      -- Passou tudo, já podemos montar a tarefa.
      -- Sintaxe: "let" dá nome a um valor sem falhas possíveis (usa "=", não "<-").
      let newTask =
            Task
              -- ID novo, calculado a partir das tarefas existentes.
              (nextTaskId project)
              title
              description
              -- Uma tarefa começa sempre em ToDo.
              ToDo
              priority
              checkedAssignee
              checkedDependencies
      -- Devolve o projeto com a tarefa acrescentada no fim.
      -- Sintaxe: "registo { campo = valor }" cria uma cópia com esse campo trocado.
      -- "++" junta duas listas.
      Right project { projectTasks = projectTasks project ++ [newTask] }
  where
    checkAssignee :: Maybe MemberId -> Either String (Maybe MemberId)
    -- Sem responsável é perfeitamente válido.
    checkAssignee Nothing = Right Nothing
    -- Com responsável, confirmamos que o membro existe mesmo.
    -- Sintaxe: "case ... of" escolhe um ramo conforme a forma do valor, e
    -- "Just x" dá um nome ao que vem lá dentro.
    checkAssignee (Just mid) = case findMember mid project of
      -- Não existe: erro a dizer qual o número.
      Nothing -> Left ("Membro inexistente: " ++ show mid)
      -- Existe: devolvemos o ID tal como veio.
      Just _ -> Right (Just mid)

-- Edição de entidades ---------------------------------------------------------

-- | Atribui uma tarefa a um membro existente do projeto.
assignTask :: TaskId -> MemberId -> Project -> Either String Project
-- O updateTask trata de encontrar a tarefa; nós só dizemos o que mudar nela.
-- Sintaxe: "assign" é passada como argumento, sem ser chamada aqui. Funções
-- que recebem funções chamam-se funções de ordem superior.
assignTask tid mid project = updateTask tid assign project
  where
    assign :: Task -> Either String Task
    -- Antes de atribuir, verifica se o membro pertence ao projeto.
    assign task = case findMember mid project of
      Nothing -> Left ("Membro inexistente: " ++ show mid)
      -- Copia a tarefa e preenche o responsável.
      Just _ -> Right task { taskAssignee = Just mid }

-- | Muda o estado de uma tarefa.
--   A ordem de validação é: tarefa existe (em 'updateTask'), transição é
--   válida, tarefa não está bloqueada. Assim, um salto de estado devolve erro
--   de transição e um avanço válido numa tarefa bloqueada devolve erro de bloqueio.
setTaskStatus :: TaskId -> TaskStatus -> Project -> Either String Project
-- Mais uma vez, a procura e a substituição ficam a cargo do updateTask.
setTaskStatus tid target project = updateTask tid changeStatus project
  where
    changeStatus :: Task -> Either String Task
    changeStatus task = do
      -- Primeiro vê se a mudança de estado é permitida.
      updated <- transitionTask task target
      -- Depois vê se ainda há dependências por concluir.
      case pendingDependencies task (projectTasks project) of
        -- Nada pendente: a tarefa atualizada é aceite.
        [] -> Right updated
        -- Há pelo menos uma: mostramos a primeira na mensagem de erro.
        (blocker : _) ->
          Left ("Tarefa bloqueada por dependências por concluir: #" ++ show blocker)

-- | Aplica uma transformação a um projeto existente da lista.
--   É a função de ordem superior usada pelas operações de edição.
updateProject
  :: ProjectId
  -- Sintaxe: os parênteses em "(Project -> Either String Project)" indicam que
  -- este argumento é, ele próprio, uma função.
  -> (Project -> Either String Project)
  -> [Project]
  -> Either String [Project]
-- Procura o projeto pelo ID.
updateProject pid change projects = case findProject pid projects of
  -- Se não existir, não há nada para alterar.
  Nothing -> Left ("Projeto inexistente: " ++ show pid)
  Just project -> do
    -- Aplica a alteração pedida (que também pode falhar).
    updated <- change project
    -- Volta a montar a lista, trocando só o projeto que mudou.
    -- Sintaxe: "map f lista" aplica f a todos os elementos. Aqui o f é
    -- "replaceProject pid updated", a que ainda falta o último argumento: o map
    -- entrega-lhe cada projeto da lista.
    Right (map (replaceProject pid updated) projects)

-- | Aplica uma transformação a uma tarefa existente do projeto.
updateTask
  :: TaskId
  -> (Task -> Either String Task)
  -> Project
  -> Either String Project
-- A mesma ideia do updateProject, agora ao nível das tarefas.
updateTask tid change project = case findTask tid project of
  -- Tarefa não encontrada.
  Nothing -> Left ("Tarefa inexistente: " ++ show tid)
  Just task -> do
    -- Aplica a transformação à tarefa.
    updated <- change task
    -- Devolve o projeto com essa tarefa substituída.
    Right project { projectTasks = map (replaceTask tid updated) (projectTasks project) }

-- | Substitui o projeto com o ID indicado pela versão atualizada.
replaceProject :: ProjectId -> Project -> Project -> Project
replaceProject pid updated current
  -- Se for o projeto que queremos trocar, entra a versão nova...
  | projectId current == pid = updated
  -- ... os outros ficam como estavam.
  | otherwise = current

-- | Substitui a tarefa com o ID indicado pela versão atualizada.
replaceTask :: TaskId -> Task -> Task -> Task
replaceTask tid updated current
  -- Igual ao de cima, mas para tarefas.
  | taskId current == tid = updated
  -- As restantes não mudam.
  | otherwise = current

-- Pesquisa por texto ----------------------------------------------------------

-- | Procura, sem distinguir maiúsculas de minúsculas, no título e na descrição.
--   Uma pesquisa vazia devolve todas as tarefas.
searchTasks :: String -> [Task] -> [Task]
searchTasks query tasks
  -- Sem texto para procurar, não filtramos nada.
  | isBlank query = tasks
  -- Fica só com as tarefas que passam no teste "matches".
  -- Sintaxe: "filter teste lista" fica com os elementos em que o teste dá True.
  | otherwise = filter matches tasks
  where
    -- O texto pesquisado em minúsculas (calculado uma única vez).
    needle = map toLower query

    matches :: Task -> Bool
    matches task =
      -- Procura no título...
      -- Sintaxe: entre crases, uma função de dois argumentos escreve-se no meio:
      -- "a `isInfixOf` b" é o mesmo que "isInfixOf a b". "||" é o "ou".
      needle `isInfixOf` map toLower (taskTitle task)
        -- ... ou na descrição, ambos também em minúsculas.
        || needle `isInfixOf` map toLower (taskDescription task)

-- | Próximo ProjectId livre.
nextProjectId :: [Project] -> ProjectId
-- Sem projetos ainda, começamos no 1.
nextProjectId [] = 1
-- Fica com o maior ID encontrado, mais um. Assim nunca há repetidos.
nextProjectId (project : rest) = max (projectId project + 1) (nextProjectId rest)

-- | Próximo TaskId livre dentro do projeto.
nextTaskId :: Project -> TaskId
-- A conta é feita só com as tarefas deste projeto.
nextTaskId project = nextTaskIdIn (projectTasks project)
  where
    -- Projeto sem tarefas: a primeira será a número 1.
    nextTaskIdIn [] = 1
    -- Mesmo truque do "máximo mais um".
    nextTaskIdIn (task : rest) = max (taskId task + 1) (nextTaskIdIn rest)

-- | Próximo MemberId livre dentro do projeto.
nextMemberId :: Project -> MemberId
-- E o mesmo para os membros.
nextMemberId project = nextMemberIdIn (projectMembers project)
  where
    -- Primeiro membro do projeto.
    nextMemberIdIn [] = 1
    -- Maior ID existente mais um.
    nextMemberIdIn (member : rest) = max (memberId member + 1) (nextMemberIdIn rest)


-- Predicados ------------------------------------------------------------------

-- | A tarefa está no estado indicado?
isStatus :: TaskStatus -> Task -> Bool
-- Compara o estado da tarefa com o que foi pedido.
isStatus status task = taskStatus task == status

-- | A tarefa tem a prioridade indicada?
isPriority :: Priority -> Task -> Bool
-- O mesmo, mas para a prioridade.
isPriority priority task = taskPriority task == priority

-- | A tarefa está atribuída ao membro indicado?
--   Uma tarefa sem responsável nunca é aceite.
isAssignee :: MemberId -> Task -> Bool
-- Comparamos com "Just mid", por isso uma tarefa com Nothing nunca passa.
isAssignee mid task = taskAssignee task == Just mid

-- Filtros ---------------------------------------------------------------------

-- | Filtra tarefas por estado.
filterByStatus :: TaskStatus -> [Task] -> [Task]
-- Repara que não se escreve a lista: fica à espera dela (aplicação parcial).
-- Sintaxe: a assinatura pede dois argumentos, mas só se escreve um. Como
-- "filter (isStatus status)" ainda está à espera da lista, o resultado é uma
-- função que a recebe.
filterByStatus status = filter (isStatus status)

-- | Filtra tarefas por prioridade.
filterByPriority :: Priority -> [Task] -> [Task]
-- Filtra usando o predicado de prioridade.
filterByPriority priority = filter (isPriority priority)

-- | Filtra tarefas por responsável.
filterByAssignee :: MemberId -> [Task] -> [Task]
-- Filtra usando o predicado de responsável.
filterByAssignee mid = filter (isAssignee mid)

-- | Pares de estados cuja transição é permitida.
validTransitions :: [(TaskStatus, TaskStatus)]
-- Sintaxe: uma lista de pares. A vírgula no início da linha é só uma forma
-- habitual de alinhar listas em Haskell.
validTransitions =
  -- Só se avança um passo de cada vez, sem saltos nem recuos.
  -- Começar a tarefa.
  [ (ToDo, InProgress)
  -- Mandar para revisão.
  , (InProgress, Review)
  -- Aprovar e fechar.
  , (Review, Done)
  ]

-- | Verifica se a transição entre dois estados é permitida.
canTransition :: TaskStatus -> TaskStatus -> Bool
-- A transição é válida se o par (atual, destino) estiver na lista.
-- Sintaxe: "elem x lista" diz se x está na lista.
canTransition current target = (current, target) `elem` validTransitions

-- | Atualiza o estado de uma tarefa ou devolve uma mensagem de erro.
transitionTask :: Task -> TaskStatus -> Either String Task
transitionTask task target
  -- Se a mudança for permitida...
  | canTransition (taskStatus task) target =
      -- ... devolve a tarefa com o estado novo.
      Right (task { taskStatus = target })
  -- Caso contrário...
  | otherwise =
      -- ... devolve uma mensagem a explicar de onde para onde se tentou ir.
      Left
        ( "Transição de estado inválida: "
            ++ showStatus (taskStatus task)
            ++ " -> "
            ++ showStatus target
        )

-- | Confirma que todos os IDs de dependência existem na lista de tarefas.
validateDependencies :: [TaskId] -> [Task] -> Either String [TaskId]
validateDependencies depIds allTasks =
  -- Procura que dependências não existem.
  case missingDependencies depIds allTasks of
    -- Nenhuma em falta: a lista é válida.
    [] -> Right depIds
    -- Há IDs inválidos: queixamo-nos do primeiro.
    (badId : _) -> Left ("ID de dependência inexistente: " ++ show badId)

-- | IDs de dependência que não correspondem a nenhuma tarefa existente.
missingDependencies :: [TaskId] -> [Task] -> [TaskId]
-- Fica apenas com os IDs que não correspondem a nenhuma tarefa.
missingDependencies depIds allTasks = filter missing depIds
  where
    missing depId =
      -- Tenta encontrar a tarefa com esse ID.
      case findTaskById depId allTasks of
        -- Não encontrou, logo está em falta.
        Nothing -> True
        -- Encontrou, está tudo bem.
        Just _ -> False

-- | Conta tarefas num estado específico percorrendo a lista com foldr.
countByStatus :: TaskStatus -> [Task] -> Int
-- O foldr percorre a lista e vai acumulando a contagem, a começar em 0.
-- Sintaxe: "foldr f inicial lista" combina os elementos, da direita para a
-- esquerda. "f" recebe um elemento e o acumulado e devolve o novo acumulado.
countByStatus status = foldr countMatching 0
  where
    countMatching :: Task -> Int -> Int
    countMatching task count
      -- Tarefa no estado pretendido: soma um.
      | taskStatus task == status = count + 1
      -- Senão, a contagem fica igual.
      | otherwise = count

-- Recursão justificada #1: progresso de projeto -------------------------------

-- | Calcula o progresso de um projeto (percentagem de tarefas 'Done').
--   Justificação: percorre a lista de tarefas recursivamente para contar
--   quantas estão 'Done' e o total.
progressProject :: Project -> Double
progressProject project =
  -- As tarefas do projeto.
  -- Sintaxe: "let ... in expressão" cria nomes para usar na expressão.
  -- "(done, total) = ..." desfaz logo o par em duas variáveis.
  -- "if ... then ... else" devolve sempre um valor, por isso o else é obrigatório.
  let tasks = projectTasks project
      -- Quantas estão feitas e quantas são ao todo.
      (done, total) = countDoneAndTotal tasks
  -- Sem tarefas dá 0% (evita dividir por zero). O fromIntegral converte os
  -- Int em Double para a divisão dar casas decimais.
  in if total == 0 then 0.0 else fromIntegral done / fromIntegral total * 100.0

-- | Auxiliar recursivo: conta tarefas 'Done' e total.
--   Recursão estrutural sobre a lista de tarefas.
countDoneAndTotal :: [Task] -> (Int, Int)
-- Caso base: lista vazia, zero feitas em zero.
countDoneAndTotal [] = (0, 0)
countDoneAndTotal (t:ts) =
  -- Primeiro conta o resto da lista...
  let (done, total) = countDoneAndTotal ts
  -- ... e depois junta a tarefa atual às contas.
  in if taskStatus t == Done
        -- Concluída: conta para os dois números.
        then (done + 1, total + 1)
        -- Por concluir: só conta para o total.
        else (done, total + 1)

-- Verificação de bloqueios ---------------------------------------------------

-- | Dependências da tarefa que ainda não estão satisfeitas, pela ordem declarada.
--   Uma dependência conta como satisfeita se existir na lista e estiver 'Done'.
pendingDependencies :: Task -> [Task] -> [TaskId]
-- Das dependências declaradas, sobram as que ainda não estão cumpridas.
-- Sintaxe: "/=" é o "diferente de".
pendingDependencies task allTasks = filter unsatisfied (taskDependsOn task)
  where
    unsatisfied depId =
      -- Procura a tarefa de que se depende.
      case findTaskById depId allTasks of
        -- Existe: está pendente enquanto não estiver Done.
        Just dep -> taskStatus dep /= Done
        -- Não existe: também conta como pendente, por precaução.
        Nothing -> True

-- | Uma tarefa está bloqueada quando tem pelo menos uma dependência por satisfazer.
--   Uma tarefa que não existe não está bloqueada.
isBlocked :: TaskId -> [Task] -> Bool
-- Procura a tarefa e avalia o resultado.
isBlocked tid allTasks = blocked (findTaskById tid allTasks)
  where
    -- Uma tarefa que não existe não está bloqueada.
    blocked Nothing = False
    -- Está bloqueada se a lista de pendentes não vier vazia.
    -- Sintaxe: "not (null xs)" significa "a lista não está vazia".
    blocked (Just task) = not (null (pendingDependencies task allTasks))

-- | Busca auxiliar por TaskId numa lista de tarefas.
findTaskById :: TaskId -> [Task] -> Maybe Task
-- Não há mais tarefas para ver.
findTaskById _ [] = Nothing
findTaskById tid (task : rest)
  -- Encontrada.
  | taskId task == tid = Just task
  -- Continua no resto da lista.
  | otherwise = findTaskById tid rest

-- Formatação pura -------------------------------------------------------------

-- | Representação textual do estado
showStatus :: TaskStatus -> String
-- Um caso por estado; se surgir um novo, o compilador avisa que falta aqui.
showStatus ToDo       = "ToDo"
showStatus InProgress = "InProgress"
showStatus Review     = "Review"
showStatus Done       = "Done"

-- | Representação textual da prioridade (1 = Low ... 4 = Critical).
showPriority :: Priority -> String
-- 1 é a prioridade mais baixa...
showPriority 1 = "Low"
showPriority 2 = "Medium"
showPriority 3 = "High"
-- ... e 4 a mais alta.
showPriority 4 = "Critical"
-- Qualquer outro número (não devia acontecer).
showPriority _ = "desconhecida"
