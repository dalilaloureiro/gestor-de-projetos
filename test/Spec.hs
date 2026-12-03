{-|
Module      : Spec
Description : Suite de testes para o núcleo funcional (Domain e Reports)

Testes das funções puras principais:
- Consultas (findProject, findTask, findMember)
- Filtros (por estado, prioridade e responsável)
- Recursão justificada: progressProject, isBlocked
- Formatação (showStatus, showPriority)
- Pipelines (taskTitles, taskTitlesByStatus, tasksOfMember)
- Relatório puro de projeto (projectReport)
- Situações de erro: Left e Nothing
- Dados de demonstração (módulo Seed) usados como cenário real

Casos normais, limites (listas vazias) e consultas sem resultado.

Framework: HUnit (simples, sem dependências pesadas)
-}
module Main (main) where

import Data.Either (isLeft)
import Data.List (isInfixOf)
import Test.HUnit
import Model
import qualified Domain
import qualified Reports
import Seed
import System.Exit (exitFailure)

-- Dados de teste mínimos ------------------------------------------------------

testMember1 :: Member
testMember1 = Member 1 "Alice"

testMember2 :: Member
testMember2 = Member 2 "Bob"

testProject :: Project
testProject = Project 1 "Projeto Teste" "Descrição" [testMember1, testMember2] []

testTaskTodo :: Task
testTaskTodo = Task 1 "Tarefa 1" "Desc" ToDo 2 Nothing []

testTaskDone :: Task
testTaskDone = Task 2 "Tarefa 2" "Desc" Done 3 Nothing []

-- Testes ---------------------------------------------------------------------

testFindProject :: Test
testFindProject = TestCase $ do
  let projectList = [testProject]
  assertEqual "findProject existente" (Just testProject) (Domain.findProject 1 projectList)
  assertEqual "findProject inexistente" Nothing (Domain.findProject 999 projectList)

testFindTask :: Test
testFindTask = TestCase $ do
  let proj = testProject { projectTasks = [testTaskTodo, testTaskDone] }
  assertEqual "findTask existente" (Just testTaskTodo) (Domain.findTask 1 proj)
  assertEqual "findTask inexistente" Nothing (Domain.findTask 999 proj)

testFindMember :: Test
testFindMember = TestCase $ do
  assertEqual "findMember existente" (Just testMember2) (Domain.findMember 2 testProject)
  assertEqual "findMember inexistente" Nothing (Domain.findMember 999 testProject)

testFilterByStatus :: Test
testFilterByStatus = TestCase $ do
  let tasks = [testTaskTodo, testTaskDone]
  assertEqual "filterByStatus ToDo" [testTaskTodo] (Domain.filterByStatus ToDo tasks)
  assertEqual "filterByStatus Done" [testTaskDone] (Domain.filterByStatus Done tasks)
  assertEqual "filterByStatus vazio" [] (Domain.filterByStatus Review tasks)

testFilterByPriority :: Test
testFilterByPriority = TestCase $ do
  let tasks = [testTaskTodo, testTaskDone]
  assertEqual "filterByPriority 2" [testTaskTodo] (Domain.filterByPriority 2 tasks)
  assertEqual "filterByPriority 3" [testTaskDone] (Domain.filterByPriority 3 tasks)

testFilterByAssignee :: Test
testFilterByAssignee = TestCase $ do
  let taskAssigned = testTaskTodo { taskAssignee = Just 1 }
  let tasks = [taskAssigned, testTaskDone]
  assertEqual "filterByAssignee 1" [taskAssigned] (Domain.filterByAssignee 1 tasks)
  assertEqual "filterByAssignee 999" [] (Domain.filterByAssignee 999 tasks)

testTransitionTask :: Test
testTransitionTask = TestCase $ do
  assertBool "ToDo -> InProgress permitido"
    (Domain.canTransition ToDo InProgress)
  assertBool "InProgress -> Review permitido"
    (Domain.canTransition InProgress Review)
  assertBool "Review -> Done permitido"
    (Domain.canTransition Review Done)
  assertBool "não permite saltar estados"
    (not (Domain.canTransition ToDo Done))
  assertEqual "transição válida atualiza apenas o estado"
    (Right (testTaskTodo { taskStatus = InProgress }))
    (Domain.transitionTask testTaskTodo InProgress)
  assertEqual "repetir o estado atual é inválido"
    (Left "Transição de estado inválida: ToDo -> ToDo")
    (Domain.transitionTask testTaskTodo ToDo)
  assertEqual "não permite voltar atrás"
    (Left "Transição de estado inválida: InProgress -> ToDo")
    (Domain.transitionTask (testTaskTodo { taskStatus = InProgress }) ToDo)
  assertEqual "transição inválida explica o erro"
    (Left "Transição de estado inválida: ToDo -> Done")
    (Domain.transitionTask testTaskTodo Done)

testCountByStatus :: Test
testCountByStatus = TestCase $ do
  let tasks = [testTaskTodo, testTaskDone]
  assertEqual "conta tarefas ToDo" 1 (Domain.countByStatus ToDo tasks)
  assertEqual "conta tarefas Done" 1 (Domain.countByStatus Done tasks)
  assertEqual "estado sem tarefas dá zero" 0 (Domain.countByStatus Review tasks)
  assertEqual "lista vazia dá zero" 0 (Domain.countByStatus Done [])

testTotalPriorityScore :: Test
testTotalPriorityScore = TestCase $ do
  let tasks =
        [ testTaskTodo { taskPriority = 1 }
        , testTaskTodo { taskPriority = 2 }
        , testTaskTodo { taskPriority = 3 }
        , testTaskTodo { taskPriority = 4 }
        ]
  assertEqual "soma as prioridades das quatro tarefas" 10
    (Domain.totalPriorityScore tasks)
  assertEqual "lista vazia tem pontuação zero" 0
    (Domain.totalPriorityScore [])

testValidateDependencies :: Test
testValidateDependencies = TestCase $ do
  let tasks = [testTaskTodo, testTaskDone]
  assertEqual "dependências existentes são devolvidas"
    (Right [2, 1]) (Domain.validateDependencies [2, 1] tasks)
  assertEqual "lista vazia de dependências é válida"
    (Right []) (Domain.validateDependencies [] tasks)
  assertEqual "ID inexistente devolve erro"
    (Left "ID de dependência inexistente: 99")
    (Domain.validateDependencies [99] tasks)
  assertEqual "devolve erro se uma dependência posterior não existe"
    (Left "ID de dependência inexistente: 99")
    (Domain.validateDependencies [2, 99] tasks)

testProgressProject :: Test
testProgressProject = TestCase $ do
  let proj = testProject { projectTasks = [testTaskDone, testTaskTodo] }
  -- 1 de 2 concluído -> 50%
  assertEqual "progressProject" 50.0 (Domain.progressProject proj)

testProgressProjectEmpty :: Test
testProgressProjectEmpty = TestCase $ do
  assertEqual "progressProject sem tarefas" 0.0 (Domain.progressProject testProject)

testIsBlockedNoDeps :: Test
testIsBlockedNoDeps = TestCase $ do
  let tasks = [testTaskTodo]
  assertBool "isBlocked sem dependências" (not (Domain.isBlocked 1 tasks))

testIsBlockedWithDoneDep :: Test
testIsBlockedWithDoneDep = TestCase $ do
  let taskDep = testTaskTodo { taskId = 1, taskDependsOn = [2] }
  let taskDone = testTaskDone { taskId = 2 }
  let tasks = [taskDep, taskDone]
  assertBool "isBlocked com dependência Done" (not (Domain.isBlocked 1 tasks))

testIsBlockedWithPendingDep :: Test
testIsBlockedWithPendingDep = TestCase $ do
  let taskDep = testTaskTodo { taskId = 1, taskDependsOn = [2] }
  let taskTodo = testTaskTodo { taskId = 2 }
  let tasks = [taskDep, taskTodo]
  assertBool "isBlocked com dependência ToDo" (Domain.isBlocked 1 tasks)

testIsBlockedWithMissingDep :: Test
testIsBlockedWithMissingDep = TestCase $ do
  let taskDep = testTaskTodo { taskDependsOn = [999] }
  assertBool "isBlocked com dependência inexistente" (Domain.isBlocked 1 [taskDep])

testIsBlockedMissingTask :: Test
testIsBlockedMissingTask = TestCase $ do
  assertBool "isBlocked de tarefa inexistente" (not (Domain.isBlocked 999 [testTaskTodo]))

testShowStatusAndPriority :: Test
testShowStatusAndPriority = TestCase $ do
  assertEqual "showStatus ToDo" "ToDo" (Domain.showStatus ToDo)
  assertEqual "showStatus Done" "Done" (Domain.showStatus Done)
  assertEqual "showPriority 4" "Critical" (Domain.showPriority 4)
  assertEqual "showPriority 1" "Low" (Domain.showPriority 1)

-- Testes sobre os dados de demonstração (Seed) --------------------------------

testSeedFind :: Test
testSeedFind = TestCase $ do
  assertEqual "seed: findProject 1" (Just projeto) (Domain.findProject 1 estadoInicial)
  assertEqual "seed: findTask 4" (Just (tarefasProjeto !! 3)) (Domain.findTask 4 projeto)
  assertEqual "seed: findMember 4" (Just (membros !! 3)) (Domain.findMember 4 projeto)

testSeedProgressProject :: Test
testSeedProgressProject = TestCase $ do
  let total = length tarefasProjeto
      done = length (filter ((== Done) . taskStatus) tarefasProjeto)
      expected = fromIntegral done / fromIntegral total * 100
  assertEqual "seed: progressProject" expected (Domain.progressProject projeto)

testSeedBlocked :: Test
testSeedBlocked = TestCase $ do
  -- tarefa 4 depende da 3, que está InProgress -> bloqueada
  assertBool "seed: tarefa 4 bloqueada" (Domain.isBlocked 4 tarefasProjeto)
  -- tarefa 3 não tem dependências -> não bloqueada
  assertBool "seed: tarefa 3 desbloqueada" (not (Domain.isBlocked 3 tarefasProjeto))

testSeedFilters :: Test
testSeedFilters = TestCase $ do
  assertEqual "seed: filtro Done" 2 (length (Domain.filterByStatus Done tarefasProjeto))
  assertEqual "seed: filtro 3 (High)" 4 (length (Domain.filterByPriority 3 tarefasProjeto))
  assertEqual "seed: filtro Alice" 4 (length (Domain.filterByAssignee 1 tarefasProjeto))
  assertEqual "seed: filtro inexistente" [] (Domain.filterByAssignee 99 tarefasProjeto)

-- Fase 2: pipelines ----------------------------------------------------------

testPipelines :: Test
testPipelines = TestCase $ do
  let tasks = [testTaskTodo, testTaskDone]
  assertEqual "taskTitles mantém a ordem" ["Tarefa 1", "Tarefa 2"]
    (Domain.taskTitles tasks)
  assertEqual "taskTitles de lista vazia" [] (Domain.taskTitles [])
  assertEqual "taskTitlesByStatus" ["Tarefa 2"]
    (Domain.taskTitlesByStatus Done tasks)
  assertEqual "taskTitlesByStatus sem resultados" []
    (Domain.taskTitlesByStatus Review tasks)

testTasksOfMember :: Test
testTasksOfMember = TestCase $ do
  let mine1 = testTaskTodo { taskAssignee = Just 1 }
  let mine2 = testTaskDone { taskAssignee = Just 1 }
  let proj = testProject { projectTasks = [mine1, mine2] }
  assertEqual "tasksOfMember percorre as tarefas do projeto" [mine1, mine2]
    (Domain.tasksOfMember 1 proj)
  assertEqual "membro sem tarefas" [] (Domain.tasksOfMember 2 proj)

-- Fase 2: relatório puro -----------------------------------------------------

testFormatPercentage :: Test
testFormatPercentage = TestCase $ do
  assertEqual "zero" "0.0%" (Reports.formatPercentage 0)
  assertEqual "cem" "100.0%" (Reports.formatPercentage 100)
  assertEqual "arredonda a uma casa" "66.7%" (Reports.formatPercentage (200 / 3))

testFormatTaskLine :: Test
testFormatTaskLine = TestCase $ do
  assertEqual "sem responsável"
    "#1 Tarefa 1 | ToDo | prioridade: Medium | responsável: sem responsável"
    (Reports.formatTaskLine testTaskTodo)
  assertEqual "com responsável"
    "#2 Tarefa 2 | Done | prioridade: High | responsável: membro #1"
    (Reports.formatTaskLine testTaskDone { taskAssignee = Just 1 })

testProjectReport :: Test
testProjectReport = TestCase $ do
  let proj = testProject { projectTasks = [testTaskTodo, testTaskDone] }
  let report = Reports.projectReport proj
  assertBool "progresso a 50%" ("Progresso: 50.0%" `isInfixOf` report)
  assertBool "conta tarefa ToDo" ("ToDo (1)" `isInfixOf` report)
  assertBool "conta tarefa Done" ("Done (1)" `isInfixOf` report)

-- Fase 2: situações de erro --------------------------------------------------

testTransitionErrors :: Test
testTransitionErrors = TestCase $ do
  assertEqual "tarefa concluída não reabre"
    (Left "Transição de estado inválida: Done -> InProgress")
    (Domain.transitionTask testTaskDone InProgress)
  assertEqual "ToDo não salta para Review"
    (Left "Transição de estado inválida: ToDo -> Review")
    (Domain.transitionTask testTaskTodo Review)
  assertEqual "Review não recua"
    (Left "Transição de estado inválida: Review -> InProgress")
    (Domain.transitionTask testTaskTodo { taskStatus = Review } InProgress)

testDependencyErrors :: Test
testDependencyErrors = TestCase $ do
  assertEqual "sem tarefas, qualquer dependência é inexistente"
    (Left "ID de dependência inexistente: 1")
    (Domain.validateDependencies [1] [])
  assertEqual "com vários erros, reporta o primeiro"
    (Left "ID de dependência inexistente: 98")
    (Domain.validateDependencies [98, 99] [testTaskTodo])

-- Das 16 combinações de estados, só as 3 de avanço são aceites.
testAllInvalidTransitions :: Test
testAllInvalidTransitions = TestCase $ do
  let states = [minBound .. maxBound] :: [TaskStatus]
  let results =
        [ Domain.transitionTask testTaskTodo { taskStatus = from } to
        | from <- states
        , to <- states
        ]
  assertEqual "13 transições devolvem Left" 13 (length (filter isLeft results))

testNothingOnEmpty :: Test
testNothingOnEmpty = TestCase $ do
  assertEqual "findProject em lista vazia" Nothing (Domain.findProject 1 [])
  assertEqual "findTask em projeto sem tarefas" Nothing (Domain.findTask 1 testProject)
  assertEqual "findMember em projeto sem membros" Nothing
    (Domain.findMember 1 testProject { projectMembers = [] })

-- Fase 2: cenários de erro e limite do Seed ----------------------------------

testSeedEmptyProject :: Test
testSeedEmptyProject = TestCase $ do
  assertEqual "seed: projeto vazio encontra-se por ID" (Just projetoVazio)
    (Domain.findProject 2 estadoInicial)
  assertEqual "seed: projeto sem tarefas não tem a tarefa 1" Nothing
    (Domain.findTask 1 projetoVazio)
  assertEqual "seed: projeto sem membros não tem o membro 1" Nothing
    (Domain.findMember 1 projetoVazio)
  assertEqual "seed: progresso de projeto sem tarefas" 0.0
    (Domain.progressProject projetoVazio)

testSeedUnassignedTask :: Test
testSeedUnassignedTask = TestCase $ do
  case Domain.findTask 10 projetoIncompleto of
    Nothing -> assertFailure "seed: a tarefa 10 devia existir"
    Just task -> do
      assertEqual "seed: tarefa 10 sem responsável" Nothing (taskAssignee task)
      assertBool "seed: tarefa sem responsável não pertence a Eve"
        (not (Domain.isAssignee 5 task))
  assertEqual "seed: filtro por Eve devolve só a tarefa 11" [11]
    (map taskId (Domain.filterByAssignee 5 (projectTasks projetoIncompleto)))

testSeedMemberWithoutTasks :: Test
testSeedMemberWithoutTasks = TestCase $ do
  assertEqual "seed: Frank existe" (Just (Member 6 "Frank"))
    (Domain.findMember 6 projetoIncompleto)
  assertEqual "seed: membro sem tarefas" []
    (Domain.tasksOfMember 6 projetoIncompleto)

testSeedMissingDependency :: Test
testSeedMissingDependency = TestCase $ do
  let tasks = projectTasks projetoIncompleto
  assertEqual "seed: dependência inexistente devolve Left"
    (Left "ID de dependência inexistente: 999")
    (Domain.validateDependencies [999] tasks)
  assertEqual "seed: dependências existentes devolvem Right"
    (Right [10, 11]) (Domain.validateDependencies [10, 11] tasks)
  assertBool "seed: tarefa 11 bloqueada por dependência inexistente"
    (Domain.isBlocked 11 tasks)

testSeedMissingIds :: Test
testSeedMissingIds = TestCase $ do
  assertEqual "seed: findProject 99" Nothing (Domain.findProject 99 estadoInicial)
  assertEqual "seed: findTask 99" Nothing (Domain.findTask 99 projetoIncompleto)
  assertEqual "seed: findMember 99" Nothing (Domain.findMember 99 projetoIncompleto)

-- Suite principal -------------------------------------------------------------

tests :: Test
tests = TestList
  [ testFindProject
  , testFindTask
  , testFindMember
  , testFilterByStatus
  , testFilterByPriority
  , testFilterByAssignee
  , testTransitionTask
  , testCountByStatus
  , testTotalPriorityScore
  , testValidateDependencies
  , testProgressProject
  , testProgressProjectEmpty
  , testIsBlockedNoDeps
  , testIsBlockedWithDoneDep
  , testIsBlockedWithPendingDep
  , testIsBlockedWithMissingDep
  , testIsBlockedMissingTask
  , testShowStatusAndPriority
  , testSeedFind
  , testSeedProgressProject
  , testSeedBlocked
  , testSeedFilters
  , testPipelines
  , testTasksOfMember
  , testFormatPercentage
  , testFormatTaskLine
  , testProjectReport
  , testTransitionErrors
  , testDependencyErrors
  , testNothingOnEmpty
  , testAllInvalidTransitions
  , testSeedEmptyProject
  , testSeedUnassignedTask
  , testSeedMemberWithoutTasks
  , testSeedMissingDependency
  , testSeedMissingIds
  ]

main :: IO ()
main = do
  testCounts <- runTestTT tests
  if errors testCounts > 0 || failures testCounts > 0
    then exitFailure
    else pure ()
