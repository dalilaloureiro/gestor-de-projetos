{-|
Module      : Spec
Description : Suite de testes do núcleo funcional (Domain e Reports)

A suite está organizada por assunto: cada 'TestCase' junta as asserções que
testam a mesma coisa (consultas, filtros, transições, agregações, progresso,
bloqueios, formatação, relatório, parsing, persistência e dados do 'Seed').

Cobrimos três tipos de situação, como a Fase 2 pede:
- casos normais: a operação devolve o resultado esperado;
- casos limite: listas vazias, projeto sem tarefas, membro sem tarefas;
- situações de erro: 'Left' nas validações e 'Nothing' nas consultas.

Framework: HUnit. Cada 'assertEqual' leva um rótulo para que a falha diga
logo qual verificação correu mal.
-}
module Main (main) where

-- isLeft diz se um Either é um erro.
import Data.Either (isLeft)
-- isInfixOf procura um texto dentro de outro.
import Data.List (isInfixOf)
-- finally garante que a limpeza corre mesmo que algo falhe.
import Control.Exception (finally)
-- A biblioteca de testes (assertEqual, assertBool, etc.).
import Test.HUnit
-- Os tipos do projeto.
import Model
-- Os módulos a testar, importados com o nome completo para se ver a origem.
import qualified Domain
import qualified Parsing
import qualified Persistence
import qualified Reports
-- Os dados de demonstração, que também são testados.
import Seed
-- Para criar e apagar o ficheiro temporário.
import System.Directory (getTemporaryDirectory, removeFile)
-- Para os testes falharem com código de erro.
import System.Exit (exitFailure)
-- Abrir e fechar o ficheiro temporário.
import System.IO (hClose, openTempFile)

-- Fixtures --------------------------------------------------------------------
-- Dados pequenos criados aqui dentro. Usam-se nos testes do 'Domain' e do
-- 'Reports' para controlar exatamente o que está a ser testado. O 'Seed'
-- (dados de demonstração) é verificado à parte, nos dois últimos casos.

testMember1 :: Member
-- Dois membros de brincar.
testMember1 = Member 1 "Alice"

testMember2 :: Member
testMember2 = Member 2 "Bob"

-- Um projeto vazio: as tarefas são acrescentadas em cada teste que precise.
-- A sintaxe @projeto { campo = valor }@ devolve uma cópia do registo com esse
-- campo trocado; o original não é alterado (não há mutação em Haskell).
testProject :: Project
-- Projeto base com os dois membros e nenhuma tarefa.
testProject = Project 1 "Projeto Teste" "Descrição" [testMember1, testMember2] []

testTaskTodo :: Task
-- Uma tarefa por fazer, prioridade 2, sem ninguém.
testTaskTodo = Task 1 "Tarefa 1" "Desc" ToDo 2 Nothing []

testTaskDone :: Task
-- E uma já concluída, prioridade 3.
testTaskDone = Task 2 "Tarefa 2" "Desc" Done 3 Nothing []

-- | Estado de uma tarefa depois de uma operação, para simplificar testes de sucesso.
statusOf :: TaskId -> Either String Project -> TaskStatus
statusOf tid result = case result of
  -- Se a operação falhou, devolvemos ToDo (o teste vai notar a diferença).
  Left _ -> ToDo
  -- Senão, procuramos a tarefa e vemos o estado dela.
  Right project -> maybe ToDo taskStatus (Domain.findTask tid project)

-- Consultas por ID ------------------------------------------------------------

testConsultas :: Test
testConsultas = TestCase $ do
  -- findProject: um projeto existente, um ID que não existe e uma lista vazia.
  assertEqual "findProject existente" (Just testProject) (Domain.findProject 1 [testProject])
  assertEqual "findProject inexistente" Nothing (Domain.findProject 999 [testProject])
  assertEqual "findProject em lista vazia" Nothing (Domain.findProject 1 [])

  -- Projeto com as duas tarefas de teste.
  let proj = testProject { projectTasks = [testTaskTodo, testTaskDone] }
  assertEqual "findTask existente" (Just testTaskTodo) (Domain.findTask 1 proj)
  assertEqual "findTask inexistente" Nothing (Domain.findTask 999 proj)
  assertEqual "findTask em projeto sem tarefas" Nothing (Domain.findTask 1 testProject)

  -- Agora as procuras de membros.
  assertEqual "findMember existente" (Just testMember2) (Domain.findMember 2 testProject)
  assertEqual "findMember inexistente" Nothing (Domain.findMember 999 testProject)
  assertEqual "findMember em projeto sem membros" Nothing
    (Domain.findMember 1 (testProject { projectMembers = [] }))

-- Filtros por estado, prioridade e responsável --------------------------------

testFiltros :: Test
testFiltros = TestCase $ do
  -- A lista usada em todos os filtros abaixo.
  let tasks = [testTaskTodo, testTaskDone]
  -- Estado: um resultado em cada estado e nenhum num estado sem tarefas.
  assertEqual "filterByStatus ToDo" [testTaskTodo] (Domain.filterByStatus ToDo tasks)
  assertEqual "filterByStatus Done" [testTaskDone] (Domain.filterByStatus Done tasks)
  assertEqual "filterByStatus vazio" [] (Domain.filterByStatus Review tasks)
  -- Prioridade: a escala é 1 a 4, por isso 2 e 3 distinguem as duas tarefas.
  assertEqual "filterByPriority 2" [testTaskTodo] (Domain.filterByPriority 2 tasks)
  assertEqual "filterByPriority 3" [testTaskDone] (Domain.filterByPriority 3 tasks)
  -- Responsável: a tarefa sem responsável (Nothing) nunca entra num filtro.
  -- Damos um responsável a uma das tarefas para haver o que filtrar.
  let taskAssigned = testTaskTodo { taskAssignee = Just 1 }
  assertEqual "filterByAssignee 1" [taskAssigned]
    (Domain.filterByAssignee 1 [taskAssigned, testTaskDone])
  assertEqual "filterByAssignee inexistente" []
    (Domain.filterByAssignee 999 [taskAssigned, testTaskDone])

-- Transições de estado --------------------------------------------------------

testTransicoes :: Test
testTransicoes = TestCase $ do
  -- As três transições que a regra aceita: sempre um estado de cada vez.
  assertBool "ToDo -> InProgress permitido" (Domain.canTransition ToDo InProgress)
  assertBool "InProgress -> Review permitido" (Domain.canTransition InProgress Review)
  assertBool "Review -> Done permitido" (Domain.canTransition Review Done)
  assertBool "não permite saltar estados" (not (Domain.canTransition ToDo Done))

  -- Numa transição válida, só o estado muda; o resto da tarefa fica igual.
  assertEqual "transição válida atualiza apenas o estado"
    (Right (testTaskTodo { taskStatus = InProgress }))
    (Domain.transitionTask testTaskTodo InProgress)

  -- As mensagens são comparadas à letra de propósito: é este o texto que
  -- aparece ao utilizador, por isso se alguém o mudar o teste avisa.
  assertEqual "repetir o estado atual é inválido"
    (Left "Transição de estado inválida: ToDo -> ToDo")
    (Domain.transitionTask testTaskTodo ToDo)
  assertEqual "não permite voltar atrás"
    (Left "Transição de estado inválida: InProgress -> ToDo")
    (Domain.transitionTask (testTaskTodo { taskStatus = InProgress }) ToDo)
  assertEqual "ToDo não salta para Done"
    (Left "Transição de estado inválida: ToDo -> Done")
    (Domain.transitionTask testTaskTodo Done)
  assertEqual "tarefa concluída não reabre"
    (Left "Transição de estado inválida: Done -> InProgress")
    (Domain.transitionTask testTaskDone InProgress)
  assertEqual "ToDo não salta para Review"
    (Left "Transição de estado inválida: ToDo -> Review")
    (Domain.transitionTask testTaskTodo Review)
  assertEqual "Review não recua"
    (Left "Transição de estado inválida: Review -> InProgress")
    (Domain.transitionTask (testTaskTodo { taskStatus = Review }) InProgress)

  -- Contagem de todas as combinações possíveis. Os quatro estados são
  -- enumerados explicitamente para não depender de 'Enum'/'Bounded'.
  -- São 4 x 4 = 16 pares e apenas os 3 de avanço são aceites, logo 13 têm
  -- de devolver 'Left'. Contamos com 'isLeft' em vez de listar as 13
  -- mensagens uma a uma.
  let states = [ToDo, InProgress, Review, Done] :: [TaskStatus]
      results =
        -- Gera todas as combinações de origem e destino.
        [ Domain.transitionTask (testTaskTodo { taskStatus = from }) to
        | from <- states
        , to <- states
        ]
  assertEqual "13 das 16 combinações devolvem Left" 13 (length (filter isLeft results))

-- Validação de dependências ---------------------------------------------------

testValidacaoDependencias :: Test
testValidacaoDependencias = TestCase $ do
  -- Duas tarefas existentes, com IDs 1 e 2.
  let tasks = [testTaskTodo, testTaskDone]
  -- Caso normal: os IDs existem e a ordem original é mantida.
  assertEqual "dependências existentes são devolvidas" (Right [2, 1])
    (Domain.validateDependencies [2, 1] tasks)
  assertEqual "lista vazia de dependências é válida" (Right [])
    (Domain.validateDependencies [] tasks)
  -- Erros: um ID que não existe, e o caso de não haver tarefas nenhumas.
  assertEqual "ID inexistente devolve erro"
    (Left "ID de dependência inexistente: 99")
    (Domain.validateDependencies [99] tasks)
  assertEqual "sem tarefas, qualquer dependência é inexistente"
    (Left "ID de dependência inexistente: 1")
    (Domain.validateDependencies [1] [])
  -- Com vários IDs inválidos, o erro reportado é o do primeiro que falha.
  assertEqual "com vários erros, reporta o primeiro"
    (Left "ID de dependência inexistente: 98")
    (Domain.validateDependencies [98, 99] tasks)

-- Agregações com foldr --------------------------------------------------------

testAgregacoes :: Test
testAgregacoes = TestCase $ do
  let tasks = [testTaskTodo, testTaskDone]
  assertEqual "conta tarefas ToDo" 1 (Domain.countByStatus ToDo tasks)
  assertEqual "conta tarefas Done" 1 (Domain.countByStatus Done tasks)
  assertEqual "estado sem tarefas dá zero" 0 (Domain.countByStatus Review tasks)
  assertEqual "lista vazia dá zero" 0 (Domain.countByStatus Done [])

-- Progresso de projeto --------------------------------------------------------

testProgresso :: Test
testProgresso = TestCase $ do
  -- 1 de 2 concluída dá 50%. O caso limite é o projeto sem tarefas: não há
  -- divisão por zero, o progresso é 0.0.
  assertEqual "progressProject com metade concluída" 50.0
    (Domain.progressProject (testProject { projectTasks = [testTaskDone, testTaskTodo] }))
  assertEqual "progressProject sem tarefas" 0.0
    (Domain.progressProject testProject)

-- Deteção de bloqueios --------------------------------------------------------

testBloqueios :: Test
testBloqueios = TestCase $ do
  -- Sem dependências não há bloqueio.
  assertBool "sem dependências" (not (Domain.isBlocked 1 [testTaskTodo]))
  -- Dependência concluída: a tarefa pode avançar.
  assertBool "com dependência Done" (not (Domain.isBlocked 1 tasksDone))
  -- Dependência ainda por fazer: fica bloqueada.
  assertBool "com dependência ToDo" (Domain.isBlocked 1 tasksPending)
  -- Dependência que não existe conta como por satisfazer, por isso bloqueia.
  assertBool "com dependência inexistente" (Domain.isBlocked 1 tasksMissing)
  -- E uma tarefa que não existe não está bloqueada (não há nada para avaliar).
  assertBool "tarefa inexistente" (not (Domain.isBlocked 999 [testTaskTodo]))
  where
    -- A tarefa 1 depende da 2, que está Done.
    tasksDone = [testTaskTodo { taskDependsOn = [2] }, testTaskDone { taskId = 2 }]
    -- A tarefa 1 depende da 2, que ainda está ToDo.
    tasksPending = [testTaskTodo { taskDependsOn = [2] }, testTaskTodo { taskId = 2 }]
    -- A tarefa 1 depende de uma que não existe.
    tasksMissing = [testTaskTodo { taskDependsOn = [999] }]

-- Formatação ------------------------------------------------------------------

testFormatacao :: Test
testFormatacao = TestCase $ do
  assertEqual "showStatus ToDo" "ToDo" (Domain.showStatus ToDo)
  assertEqual "showStatus Done" "Done" (Domain.showStatus Done)
  assertEqual "showPriority 4" "Critical" (Domain.showPriority 4)
  assertEqual "showPriority 1" "Low" (Domain.showPriority 1)

  -- 'formatPercentage' usa o printf e arredonda a uma casa decimal.
  assertEqual "percentagem zero" "0.0%" (Reports.formatPercentage 0)
  assertEqual "percentagem cem" "100.0%" (Reports.formatPercentage 100)
  assertEqual "arredonda a uma casa" "66.7%" (Reports.formatPercentage (200 / 3))

  -- A linha de tarefa junta os campos com " | " e troca o 'Nothing' por
  -- "sem responsável". O texto exato é comparado para fixar o formato.
  assertEqual "linha sem responsável"
    "#1 Tarefa 1 | ToDo | prioridade: Medium | responsável: sem responsável"
    (Reports.formatTaskLine testTaskTodo)
  assertEqual "linha com responsável"
    "#2 Tarefa 2 | Done | prioridade: High | responsável: membro #1"
    (Reports.formatTaskLine (testTaskDone { taskAssignee = Just 1 }))

-- Relatório de projeto --------------------------------------------------------

testRelatorio :: Test
testRelatorio = TestCase $ do
  -- O relatório é uma String, por isso verificamos que contém as partes que
  -- interessam em vez de comparar o texto todo (que muda com facilidade).
  let proj = testProject { projectTasks = [testTaskTodo, testTaskDone] }
      -- Gera o relatório uma vez e fazemos as verificações sobre ele.
      report = Reports.projectReport proj
  assertBool "progresso a 50%" ("Progresso: 50.0%" `isInfixOf` report)
  assertBool "conta tarefa ToDo" ("ToDo (1)" `isInfixOf` report)
  assertBool "conta tarefa Done" ("Done (1)" `isInfixOf` report)

-- Dados de demonstração (Seed): casos normais ---------------------------------
-- O Seed é compilado com a suite, por isso estes testes também servem para
-- garantir que os dados de demonstração continuam coerentes com o modelo.

testSeedCasosNormais :: Test
testSeedCasosNormais = TestCase $ do
  assertEqual "seed: findProject 1" (Just projeto) (Domain.findProject 1 estadoInicial)
  -- O operador '!!' vai buscar o n-ésimo elemento. A quarta tarefa (índice 3)
  -- é a de ID 4; o teste falha se a ordem da lista mudar.
  assertEqual "seed: findTask 4" (Just (tarefasProjeto !! 3)) (Domain.findTask 4 projeto)
  assertEqual "seed: findMember 4" (Just (membros !! 3)) (Domain.findMember 4 projeto)

  -- O progresso é calculado no próprio teste a partir da lista, para não
  -- termos um número mágico que se desatualiza quando o Seed muda.
  let total = length tarefasProjeto
      done = length (filter ((== Done) . taskStatus) tarefasProjeto)
      -- Percentagem esperada: feitas a dividir pelo total, vezes 100.
      expected = fromIntegral done / fromIntegral total * 100
  assertEqual "seed: progressProject" expected (Domain.progressProject projeto)

  -- A tarefa 4 depende da 3, que está InProgress; a 3 não depende de nada.
  assertBool "seed: tarefa 4 bloqueada" (Domain.isBlocked 4 tarefasProjeto)
  assertBool "seed: tarefa 3 desbloqueada" (not (Domain.isBlocked 3 tarefasProjeto))

  assertEqual "seed: filtro Done" 2 (length (Domain.filterByStatus Done tarefasProjeto))
  assertEqual "seed: filtro 3 (High)" 4 (length (Domain.filterByPriority 3 tarefasProjeto))
  assertEqual "seed: filtro Alice" 4 (length (Domain.filterByAssignee 1 tarefasProjeto))
  assertEqual "seed: filtro inexistente" [] (Domain.filterByAssignee 99 tarefasProjeto)

-- Dados de demonstração (Seed): casos de erro e limite ------------------------
-- Cenários documentados em docs/dados_teste_fase2.md.

testSeedCasosErro :: Test
testSeedCasosErro = TestCase $ do
  -- Projeto sem tarefas nem membros: as consultas falham e o progresso é 0.
  assertEqual "seed: projeto vazio por ID" (Just projetoVazio)
    (Domain.findProject 2 estadoInicial)
  assertEqual "seed: projeto sem tarefas" Nothing (Domain.findTask 1 projetoVazio)
  assertEqual "seed: projeto sem membros" Nothing (Domain.findMember 1 projetoVazio)
  assertEqual "seed: progresso de projeto vazio" 0.0
    (Domain.progressProject projetoVazio)

  -- Tarefa sem responsável: o campo é Nothing, por isso não aparece em
  -- nenhum filtro por responsável. Só a tarefa 11 é da Eve.
  -- Procura a tarefa 10; se não aparecer, o teste falha logo.
  case Domain.findTask 10 projetoIncompleto of
    Nothing -> assertFailure "seed: a tarefa 10 devia existir"
    Just task -> do
      assertEqual "seed: tarefa 10 sem responsável" Nothing (taskAssignee task)
      assertBool "seed: tarefa sem responsável não pertence a Eve"
        (not (Domain.isAssignee 5 task))
  assertEqual "seed: filtro por Eve devolve só a tarefa 11" [11]
    (map taskId (Domain.filterByAssignee 5 (projectTasks projetoIncompleto)))

  -- Membro que existe mas não tem tarefas.
  assertEqual "seed: Frank existe" (Just (Member 6 "Frank"))
    (Domain.findMember 6 projetoIncompleto)
  assertEqual "seed: membro sem tarefas" []
    (Domain.filterByAssignee 6 (projectTasks projetoIncompleto))

  -- Dependência apontada a um ID que não existe: a validação devolve Left e a
  -- tarefa conta como bloqueada.
  -- Todas as tarefas deste projeto.
  let tasks = projectTasks projetoIncompleto
  assertEqual "seed: dependência inexistente devolve Left"
    (Left "ID de dependência inexistente: 999")
    (Domain.validateDependencies [999] tasks)
  assertEqual "seed: dependências existentes devolvem Right"
    (Right [10, 11]) (Domain.validateDependencies [10, 11] tasks)
  assertBool "seed: tarefa 11 bloqueada por dependência inexistente"
    (Domain.isBlocked 11 tasks)

  -- IDs que não existem em nenhuma das consultas.
  assertEqual "seed: findProject 99" Nothing (Domain.findProject 99 estadoInicial)
  assertEqual "seed: findTask 99" Nothing (Domain.findTask 99 projetoIncompleto)
  assertEqual "seed: findMember 99" Nothing (Domain.findMember 99 projetoIncompleto)

-- Parsing ---------------------------------------------------------------------

testParsing :: Test
testParsing = TestCase $ do
  -- A tarefa que esperamos obter ao ler a linha de texto.
  let task = Task 4 "Escrever testes" "Testes unitários"
        ToDo 2 (Just 2) [3]
  -- Uma linha bem formada tem de dar exatamente essa tarefa.
  assertEqual "parseTask válido"
    (Right task)
    (Parsing.parseTask
      "TASK|4|Escrever testes|Testes unitários|ToDo|2|2|3")
  -- Os espaços à volta dos números não incomodam.
  assertEqual "parseIdList com espaços"
    (Right [3, 6]) (Parsing.parseIdList "3, 6")
  -- Duas vírgulas seguidas deixam um ID vazio, que é erro.
  assertEqual "parseIdList campo vazio"
    (Left "ID de tarefa inválido: ")
    (Parsing.parseIdList "3,,6")
  -- Só espaços é o mesmo que não ter responsável.
  assertEqual "parseOptionalMemberId vazio"
    (Right Nothing) (Parsing.parseOptionalMemberId "   ")
  -- Um ficheiro vazio não é erro, é uma lista vazia.
  assertEqual "parseProjects ficheiro vazio"
    (Right []) (Parsing.parseProjects "")

  let project = testProject { projectTasks = [testTaskTodo] }
  -- Ida e volta: escrever e voltar a ler tem de dar o mesmo projeto.
  assertEqual "round trip de serialização"
    (Right [project])
    (Parsing.parseProjects (Parsing.showProjects [project]))

-- Persistência ----------------------------------------------------------------

testPersistence :: Test
testPersistence = TestCase $ do
  -- Usa a pasta temporária do sistema para não sujar o projeto.
  tempDir <- getTemporaryDirectory
  -- Cria um ficheiro com nome único.
  (tempPath, handle) <- openTempFile tempDir "gestor-state-a7.txt"
  -- Fecha-o já, para o podermos escrever e ler a seguir.
  hClose handle

  -- Grava, volta a ler e tenta ainda abrir um ficheiro que não existe.
  -- O "finally" apaga o temporário no fim, haja erro ou não.
  result <- (do
    saveResult <- Persistence.saveStateTo tempPath [testProject]
    loaded <- Persistence.loadStateFrom tempPath
    missing <- Persistence.loadStateFrom (tempPath ++ "-inexistente")
    return (saveResult, loaded, missing)) `finally` removeFile tempPath

  -- Só é sucesso se a gravação e a leitura correrem bem.
  case result of
    (Right (), Right projects, missing) -> do
      assertEqual "save/load preserva o estado" [testProject] projects
      assertBool "ficheiro inexistente devolve Left" (isLeft missing)
    -- Qualquer outra combinação faz o teste falhar.
    _ -> assertFailure "falha inesperada na persistência"

-- Criação de entidades --------------------------------------------------------

testCriacao :: Test
testCriacao = TestCase $ do
  -- O ID novo tem de ser o seguinte ao maior que já existe.
  assertEqual "createProject gera o próximo ID"
    (Right [testProject, Project 2 "Novo" "Descrição nova" [] []])
    (Domain.createProject "Novo" "Descrição nova" [testProject])
  assertEqual "createProject em lista vazia começa em 1"
    (Right [Project 1 "Primeiro" "D" [] []])
    (Domain.createProject "Primeiro" "D" [])
  assertBool "createProject rejeita nome vazio"
    (isLeft (Domain.createProject "   " "D" [testProject]))

  -- O mesmo para os membros: já há 1 e 2, vem o 3.
  assertEqual "createMember gera o próximo ID"
    (Right (testProject { projectMembers = projectMembers testProject ++ [Member 3 "Carol"] }))
    (Domain.createMember "Carol" testProject)
  assertBool "createMember rejeita nome vazio"
    (isLeft (Domain.createMember "" testProject))

  -- Partimos de um projeto com uma tarefa (a número 2).
  let baseProject = testProject { projectTasks = [testTaskDone] }
  -- Criação válida: deve sair um projeto com a tarefa 3.
  case Domain.createTask "Nova" "Desc" 2 Nothing [] baseProject of
    Left err -> assertFailure ("createTask devia aceitar: " ++ err)
    Right created -> do
      let added = filter ((== 3) . taskId) (projectTasks created)
      assertEqual "createTask gera o próximo ID" 1 (length added)
      assertEqual "createTask nasce em ToDo" [ToDo] (map taskStatus added)
  -- Agora todos os casos que têm de ser recusados.
  assertBool "createTask rejeita título vazio"
    (isLeft (Domain.createTask "  " "D" 2 Nothing [] baseProject))
  assertBool "createTask rejeita prioridade 0"
    (isLeft (Domain.createTask "T" "D" 0 Nothing [] baseProject))
  assertBool "createTask rejeita prioridade 5"
    (isLeft (Domain.createTask "T" "D" 5 Nothing [] baseProject))
  assertBool "createTask rejeita membro inexistente"
    (isLeft (Domain.createTask "T" "D" 2 (Just 99) [] baseProject))
  assertBool "createTask rejeita dependência inexistente"
    (isLeft (Domain.createTask "T" "D" 2 Nothing [99] baseProject))

-- Edição de entidades ---------------------------------------------------------

testEdicao :: Test
testEdicao = TestCase $ do
  -- Projeto com uma tarefa ainda sem responsável.
  let proj = testProject { projectTasks = [testTaskTodo { taskAssignee = Nothing }] }

  -- Atribuir a tarefa 1 ao membro 2 tem de funcionar.
  case Domain.assignTask 1 2 proj of
    Left err -> assertFailure ("assignTask devia aceitar: " ++ err)
    Right updated -> assertEqual "assignTask atualiza o responsável" [Just 2]
      (map taskAssignee (projectTasks updated))
  assertBool "assignTask rejeita tarefa inexistente"
    (isLeft (Domain.assignTask 99 1 proj))
  assertBool "assignTask rejeita membro inexistente"
    (isLeft (Domain.assignTask 1 99 proj))

  -- Agora as mudanças de estado.
  assertEqual "setTaskStatus numa transição válida" InProgress
    (statusOf 1 (Domain.setTaskStatus 1 InProgress proj))
  assertEqual "setTaskStatus distingue transição inválida"
    (Left "Transição de estado inválida: ToDo -> Done")
    -- O fmap deita fora o projeto e deixa só o erro, que é o que se compara.
    (fmap (const ()) (Domain.setTaskStatus 1 Done proj))
  assertBool "setTaskStatus rejeita tarefa inexistente"
    (isLeft (Domain.setTaskStatus 99 InProgress proj))

  -- Cenário bloqueado: a tarefa 2 depende da 1, ainda por acabar.
  let blocking =
        testProject
          { projectTasks =
              [ Task 1 "Dependência" "D" InProgress 2 Nothing []
              , Task 2 "Bloqueada" "D" ToDo 2 Nothing [1]
              ]
          }
      -- O mesmo cenário, mas com a dependência já concluída.
      unblocked =
        blocking
          { projectTasks =
              [ Task 1 "Dependência" "D" Done 2 Nothing []
              , Task 2 "Bloqueada" "D" ToDo 2 Nothing [1]
              ]
          }
  assertEqual "setTaskStatus distingue tarefa bloqueada"
    (Left "Tarefa bloqueada por dependências por concluir: #1")
    (fmap (const ()) (Domain.setTaskStatus 2 InProgress blocking))
  assertEqual "setTaskStatus aceita depois de desbloquear" InProgress
    (statusOf 2 (Domain.setTaskStatus 2 InProgress unblocked))

  -- Os "update" também têm de recusar IDs que não existem.
  assertBool "updateProject com ID inexistente"
    (isLeft (Domain.updateProject 99 Right [testProject]))
  assertBool "updateTask com ID inexistente"
    (isLeft (Domain.updateTask 99 Right proj))

-- Pesquisa por texto ----------------------------------------------------------

testPesquisa :: Test
testPesquisa = TestCase $ do
  -- Duas tarefas com textos diferentes para se distinguirem.
  let tasks =
        [ Task 1 "Configurar Repositório" "Inicializar Git" ToDo 2 Nothing []
        , Task 2 "Escrever testes" "Cobrir o Domain" ToDo 2 Nothing []
        ]
  assertEqual "pesquisa no título" [1]
    (map taskId (Domain.searchTasks "repositório" tasks))
  assertEqual "pesquisa na descrição" [2]
    (map taskId (Domain.searchTasks "domain" tasks))
  assertEqual "pesquisa sem distinguir maiúsculas" [2]
    (map taskId (Domain.searchTasks "TESTES" tasks))
  assertEqual "pesquisa sem resultados" [] (Domain.searchTasks "inexistente" tasks)
  assertEqual "pesquisa vazia devolve todas" tasks (Domain.searchTasks "" tasks)

-- Linhas de listagem do menu --------------------------------------------------

testRelatoriosMenu :: Test
testRelatoriosMenu = TestCase $ do
  -- Gera a linha e confirma que tem as partes importantes.
  let line = Reports.formatProjectLine testProject
  assertBool "formatProjectLine contém o ID" ("#1" `isInfixOf` line)
  assertBool "formatProjectLine contém o nome" ("Projeto Teste" `isInfixOf` line)
  assertBool "formatProjectLine contém o progresso" ("progresso:" `isInfixOf` line)
  assertEqual "formatMemberLine" "#1 Alice" (Reports.formatMemberLine testMember1)

-- Integração: fluxo do README -------------------------------------------------

testIntegracao :: Test
testIntegracao = TestCase $ do
  -- Reproduz o exemplo do README: a 4 depende da 3.
  let task3 = Task 3 "Implementar Domain.hs" "Funções puras" InProgress 3 (Just 1) []
      task4 = Task 4 "Escrever testes" "Testes unitários" ToDo 2 (Just 2) [3]
      proj = testProject { projectTasks = [task3, task4] }

  -- Passo 1: a 4 está presa.
  assertBool "#4 começa bloqueada" (Domain.isBlocked 4 (projectTasks proj))
  assertEqual "#4 é recusada enquanto bloqueada"
    (Left "Tarefa bloqueada por dependências por concluir: #3")
    (fmap (const ()) (Domain.setTaskStatus 4 InProgress proj))

  -- Passo 2: a 3 avança para Review e depois para Done.
  case Domain.setTaskStatus 3 Review proj of
    Left err -> assertFailure ("#3 devia aceitar Review: " ++ err)
    Right afterReview -> case Domain.setTaskStatus 3 Done afterReview of
      Left err -> assertFailure ("#3 devia aceitar Done: " ++ err)
      Right afterDone -> do
        -- Passo 3: o progresso sobe e a 4 fica livre.
        assertEqual "progresso sobe para 50%" 50.0
          (Domain.progressProject afterDone)
        assertBool "#4 fica desbloqueada"
          (not (Domain.isBlocked 4 (projectTasks afterDone)))
        assertEqual "#4 já aceita InProgress" InProgress
          (statusOf 4 (Domain.setTaskStatus 4 InProgress afterDone))

-- Suite principal -------------------------------------------------------------

tests :: Test
-- A lista de todos os grupos de testes; um teste novo tem de entrar aqui.
tests = TestList
  [ testConsultas
  , testFiltros
  , testTransicoes
  , testValidacaoDependencias
  , testAgregacoes
  , testProgresso
  , testBloqueios
  , testFormatacao
  , testRelatorio
  , testSeedCasosNormais
  , testSeedCasosErro
  , testParsing
  , testPersistence
  , testCriacao
  , testEdicao
  , testPesquisa
  , testRelatoriosMenu
  , testIntegracao
  ]

main :: IO ()
main = do
  -- Corre tudo e guarda as contagens.
  testCounts <- runTestTT tests
  -- Se houve erros ou falhas, sai com código diferente de zero.
  if errors testCounts > 0 || failures testCounts > 0
    then exitFailure
    -- Senão, termina normalmente.
    else pure ()
