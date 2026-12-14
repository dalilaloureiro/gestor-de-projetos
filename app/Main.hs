{-|
Module      : Main
Description : Ponto de entrada da aplicação - interface de terminal

Módulo principal que:
- Inicializa o estado (carrega de ficheiro ou usa o seed)
- Apresenta o menu textual
- Lê e valida a entrada do utilizador
- Delega a lógica de domínio em 'Domain' e 'Reports'
- Usa 'Persistence' para ler e guardar o estado
- Mantém o IO isolado do núcleo funcional

O 'Main' não contém regras de domínio: lê entrada, chama funções puras e
imprime resultados. Um 'Left' imprime a mensagem de erro e mantém o estado.
-}
module Main (main) where

-- Regras do negócio (criar, atribuir, mudar estado...).
import Domain
-- Os tipos.
import Model
-- Para validar o que o utilizador escreve.
import Parsing
-- Leitura e gravação em ficheiro; o "P" é só uma alcunha mais curta.
import qualified Persistence as P
-- Formatação do que mostramos no ecrã.
import Reports
-- Dados de demonstração para o primeiro arranque.
import Seed (estadoInicial)
-- Para terminar o programa com código de erro.
import System.Exit (exitFailure)
-- hFlush força o texto a aparecer antes de ficarmos à espera da resposta.
import System.IO (hFlush, stdout)
-- Para apanhar o fim da entrada sem o programa rebentar.
import System.IO.Error (tryIOError)

-- Arranque --------------------------------------------------------------------

-- | Ponto de entrada: prepara o diretório, carrega o estado e entra no menu.
main :: IO ()
main = do
  -- Garante que a pasta "data" existe.
  P.ensureDataDir
  -- Já há estado guardado de uma execução anterior?
  exists <- P.stateFileExists
  -- A origem dos projetos depende disso.
  projects <-
    -- Há ficheiro: carrega-o.
    if exists
      then loadExistingState
      -- Não há: avisa e usa o seed.
      else do
        putStrLn
          "Ficheiro de estado inexistente: a usar os dados de demonstração."
        pure estadoInicial
  -- Com os dados na mão, entra no menu.
  -- Sintaxe: "projects <- if ... " guarda o resultado do ramo escolhido. Os dois
  -- ramos têm de ter o mesmo tipo (IO [Project]).
  menuLoop projects

-- | Carrega o estado existente ou termina com erro se o ficheiro for inválido.
loadExistingState :: IO [Project]
loadExistingState = do
  -- Tenta ler o ficheiro.
  result <- P.loadState
  case result of
    -- Ficheiro estragado: explicamos o problema e saímos. Assim não corremos o
    -- risco de gravar por cima e perder dados.
    Left err -> do
      putStrLn ("Erro ao carregar o estado: " ++ err)
      putStrLn "Corrige ou remove data/state.txt e volta a arrancar."
      exitFailure
    -- Tudo certo, devolve os projetos.
    Right projects -> pure projects

-- | Ciclo principal do menu.
menuLoop :: [Project] -> IO ()
menuLoop projects = do
  -- Mostra as opções...
  printMenu
  -- ... lê a escolha...
  option <- readOption
  -- ... e decide o que fazer.
  case option of
    -- Sair: grava, despede-se e não volta a chamar o menu (o ciclo acaba aqui).
    "0" -> do
      saveAndReport projects
      putStrLn "Até à próxima."
    -- Cada número corresponde a uma operação.
    "1" -> runOp projects projectsOp
    "2" -> runOp projects createProjectOp
    "3" -> runOp projects addMemberOp
    "4" -> runOp projects createTaskOp
    "5" -> runOp projects assignTaskOp
    "6" -> runOp projects setStatusOp
    "7" -> runOp projects filterTasksOp
    "8" -> runOp projects searchTasksOp
    "9" -> runOp projects reportOp
    -- Qualquer outra coisa: avisa e mostra o menu outra vez.
    other -> do
      putStrLn ("Opção inválida: " ++ other)
      menuLoop projects

-- | Imprime o menu.
printMenu :: IO ()
printMenu = do
  -- Linha em branco para separar da operação anterior.
  putStrLn ""
  putStrLn "=== Gestor de Projetos - Fase 3 ==="
  putStrLn " 1. Projetos: listar/consultar"
  putStrLn " 2. Projetos: criar"
  putStrLn " 3. Projetos: adicionar membro"
  putStrLn " 4. Tarefas: criar"
  putStrLn " 5. Tarefas: atribuir a membro"
  putStrLn " 6. Tarefas: mudar estado"
  putStrLn " 7. Consultas: filtrar tarefas"
  putStrLn " 8. Consultas: pesquisar tarefas"
  putStrLn " 9. Relatórios: relatório de projeto"
  putStrLn " 0. Sair (guarda)"

-- | Executa uma operação do menu e volta ao ciclo, preservando o estado em erro.
runOp :: [Project] -> ([Project] -> IO (Either String [Project])) -> IO ()
runOp projects action = do
  -- Executa a operação escolhida.
  -- Sintaxe: "action" é uma função recebida como argumento; aqui é chamada.
  result <- action projects
  -- "next" é o estado com que o menu vai continuar.
  -- Sintaxe: "next <- case ..." executa o ramo certo e guarda o que ele devolver.
  next <- case result of
    -- Correu mal: mostra o erro e mantém os dados como estavam.
    Left err -> do
      putStrLn ("Erro: " ++ err)
      pure projects
    -- Correu bem: passa a usar os dados novos.
    Right updated -> pure updated
  -- Volta ao menu. Não há variáveis a mudar, o estado vai como argumento.
  menuLoop next

-- Operações do menu -----------------------------------------------------------

-- | Opção 1: lista os projetos e permite consultar um deles.
projectsOp :: [Project] -> IO (Either String [Project])
projectsOp projects = do
  -- Uma linha de resumo por cada projeto.
  -- Sintaxe: "mapM_" executa uma ação para cada elemento e ignora os resultados.
  -- "f . g" junta as duas funções: primeiro formata, depois imprime.
  mapM_ (putStrLn . formatProjectLine) projects
  -- Pergunta se quer ver algum em detalhe.
  raw <- prompt "ID do projeto a consultar (vazio = voltar): "
  -- Enter sem escrever nada volta ao menu.
  if null raw
    then pure (Right projects)
    -- Senão, tenta encontrar o projeto indicado.
    else case resolveProject raw projects of
      Left err -> pure (Left err)
      Right project -> do
        -- Resumo, descrição, membros e tarefas, por esta ordem.
        putStrLn (formatProjectLine project)
        putStrLn (projectDesc project)
        putStrLn "Membros:"
        mapM_ (putStrLn . formatMemberLine) (projectMembers project)
        putStrLn "Tarefas:"
        mapM_ (putStrLn . formatTaskLine) (projectTasks project)
        -- É só consulta, os dados não mudam.
        pure (Right projects)

-- | Opção 2: cria um projeto.
createProjectOp :: [Project] -> IO (Either String [Project])
createProjectOp projects = do
  -- Pede os dois dados do projeto.
  name <- prompt "Nome do projeto: "
  description <- prompt "Descrição: "
  -- Este bloco "do" é sobre Either: se algo falhar, o resto já não corre.
  -- Sintaxe: "$" evita parênteses: "pure $ do ..." é "pure (do ...)".
  -- Este "do" de dentro é de Either, enquanto o de fora é de IO.
  pure $ do
    -- Nenhum dos textos pode ter "|".
    validName <- checkText "Nome do projeto" name
    validDescription <- checkText "Descrição" description
    -- Cria o projeto (o Domain ainda recusa nomes vazios).
    createProject validName validDescription projects

-- | Opção 3: acrescenta um membro a um projeto.
addMemberOp :: [Project] -> IO (Either String [Project])
addMemberOp projects = do
  -- Primeiro, escolher o projeto.
  picked <- pickProject projects
  case picked of
    -- Projeto inválido: não vale a pena perguntar mais nada.
    Left err -> pure (Left err)
    Right project -> do
      name <- prompt "Nome do membro: "
      pure $ do
        -- Valida o nome...
        validName <- checkText "Nome do membro" name
        -- ... e acrescenta o membro ao projeto escolhido.
        updateProject (projectId project) (createMember validName) projects

-- | Opção 4: cria uma tarefa num projeto.
createTaskOp :: [Project] -> IO (Either String [Project])
createTaskOp projects = do
  -- Em que projeto vai ficar a tarefa?
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      -- Mostra os membros, para se saber que IDs se podem usar.
      putStrLn "Membros do projeto:"
      mapM_ (putStrLn . formatMemberLine) (projectMembers project)
      -- Recolhe todos os campos antes de validar.
      title <- prompt "Título da tarefa: "
      description <- prompt "Descrição da tarefa: "
      priorityRaw <- prompt "Prioridade (1-4): "
      assigneeRaw <- prompt "Responsável (ID do membro, vazio = nenhum): "
      dependenciesRaw <- prompt "Dependências (IDs separados por vírgulas, vazio = nenhuma): "
      pure $ do
        -- Os textos não podem ter o separador do ficheiro.
        validTitle <- checkText "Título da tarefa" title
        validDescription <- checkText "Descrição da tarefa" description
        -- Converte o que foi escrito para os tipos certos.
        priority <- parsePriority priorityRaw
        assignee <- parseOptionalMemberId assigneeRaw
        dependencies <- parseIdList dependenciesRaw
        -- Aplica a criação da tarefa só ao projeto escolhido.
        updateProject
          (projectId project)
          -- O createTask fica à espera do projeto, que o updateProject lhe entrega.
          -- Sintaxe: "createTask" pede seis argumentos e aqui só leva cinco. O que
          -- sobra é uma função "Project -> Either String Project", precisamente o que
          -- o updateProject quer receber.
          ( createTask
              validTitle
              validDescription
              priority
              assignee
              dependencies
          )
          projects

-- | Opção 5: atribui uma tarefa a um membro.
assignTaskOp :: [Project] -> IO (Either String [Project])
assignTaskOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      -- Lista tarefas e membros para o utilizador escolher.
      putStrLn "Tarefas do projeto:"
      mapM_ (putStrLn . formatTaskLine) (projectTasks project)
      putStrLn "Membros do projeto:"
      mapM_ (putStrLn . formatMemberLine) (projectMembers project)
      -- Pede os dois IDs.
      taskIdRaw <- prompt "ID da tarefa: "
      memberIdRaw <- prompt "ID do membro: "
      pure $ do
        -- Confirma que são números válidos...
        tid <- parseTaskId taskIdRaw
        mid <- parseMemberId memberIdRaw
        -- ... e faz a atribuição (o Domain verifica se existem).
        updateProject (projectId project) (assignTask tid mid) projects

-- | Opção 6: muda o estado de uma tarefa.
setStatusOp :: [Project] -> IO (Either String [Project])
setStatusOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      -- Mostra as tarefas e o estado em que cada uma está.
      putStrLn "Tarefas do projeto:"
      mapM_ (putStrLn . formatTaskLine) (projectTasks project)
      -- Qual é a tarefa e para onde vai.
      taskIdRaw <- prompt "ID da tarefa: "
      statusRaw <- prompt "Novo estado (ToDo/InProgress/Review/Done): "
      pure $ do
        -- Valida o ID e o nome do estado.
        tid <- parseTaskId taskIdRaw
        status <- parseTaskStatus statusRaw
        -- As regras de transição e de bloqueio são tratadas no Domain.
        updateProject (projectId project) (setTaskStatus tid status) projects

-- | Opção 7: filtra as tarefas de um projeto.
filterTasksOp :: [Project] -> IO (Either String [Project])
filterTasksOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      -- Submenu com os três critérios possíveis.
      putStrLn "1. Por estado"
      putStrLn "2. Por prioridade"
      putStrLn "3. Por responsável"
      choice <- prompt "Critério: "
      -- Segue o ramo do critério escolhido.
      case choice of
        -- Por estado.
        "1" -> do
          raw <- prompt "Estado: "
          case parseTaskStatus raw of
            Left err -> pure (Left err)
            Right status ->
              -- Sintaxe: os "case" podem estar uns dentro dos outros; é a indentação que diz
              -- a que bloco pertence cada ramo.
              printTasks projects (filterByStatus status (projectTasks project))
        -- Por prioridade.
        "2" -> do
          raw <- prompt "Prioridade (1-4): "
          case parsePriority raw of
            Left err -> pure (Left err)
            Right priority ->
              printTasks projects (filterByPriority priority (projectTasks project))
        -- Por responsável.
        "3" -> do
          raw <- prompt "ID do membro: "
          case parseMemberId raw of
            Left err -> pure (Left err)
            Right mid ->
              printTasks projects (filterByAssignee mid (projectTasks project))
        -- Qualquer outra escolha é um erro.
        _ -> pure (Left ("Critério inválido: " ++ choice))

-- | Opção 8: pesquisa tarefas por texto.
searchTasksOp :: [Project] -> IO (Either String [Project])
searchTasksOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      -- Pede o texto a procurar.
      query <- prompt "Texto a pesquisar: "
      -- Mostra as tarefas em que ele aparece.
      mapM_ (putStrLn . formatTaskLine) (searchTasks query (projectTasks project))
      pure (Right projects)

-- | Opção 9: imprime o relatório de um projeto.
reportOp :: [Project] -> IO (Either String [Project])
reportOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      -- O relatório vem já pronto do Reports; aqui só se imprime.
      putStrLn (projectReport project)
      pure (Right projects)

-- Auxiliares de IO ------------------------------------------------------------

-- | Imprime a lista de tarefas já validada.
printTasks :: [Project] -> [Task] -> IO (Either String [Project])
printTasks projects tasks = do
  -- Uma linha por tarefa.
  mapM_ (putStrLn . formatTaskLine) tasks
  -- Filtrar não altera nada, devolve os projetos tal como estavam.
  pure (Right projects)

-- | Rejeita o separador do formato do ficheiro.
checkText :: String -> String -> Either String String
checkText label value
  -- O "|" separa os campos no ficheiro, por isso é proibido nos textos.
  | '|' `elem` value =
      Left ("Campo inválido (" ++ label ++ "): não pode conter '|'.")
  -- Sem problemas, aceita o valor.
  | otherwise = Right value

-- | Pede o ID de um projeto e devolve-o validado.
pickProject :: [Project] -> IO (Either String Project)
pickProject projects = do
  -- Mostra os projetos para o utilizador saber os números.
  mapM_ (putStrLn . formatProjectLine) projects
  raw <- prompt "ID do projeto: "
  -- Devolve o projeto escolhido, ou o erro.
  pure (resolveProject raw projects)

-- | Valida um ID de projeto já lido e resolve-o para o projeto.
resolveProject :: String -> [Project] -> Either String Project
-- Sintaxe: "do" sobre Either, sem IO nenhum: se o parse falhar, o resto é saltado.
resolveProject raw projects = do
  -- O texto tem de ser um ID válido...
  pid <- parseProjectId raw
  -- ... e o projeto tem de existir.
  case findProject pid projects of
    Nothing -> Left ("Projeto inexistente: " ++ show pid)
    Just project -> Right project

-- | Escreve o prompt e lê uma linha, já sem espaços nas pontas.
prompt :: String -> IO String
prompt label = do
  -- putStr não muda de linha, a resposta fica à frente da pergunta.
  putStr label
  -- Sem isto, a pergunta podia só aparecer depois de responder.
  hFlush stdout
  -- Lê o que o utilizador escreveu.
  line <- getLine
  pure (trim line)

-- | Lê a opção do menu; o fim de 'stdin' equivale a sair.
readOption :: IO String
readOption = do
  -- Se o getLine falhar (por exemplo, fim da entrada)...
  outcome <- tryIOError (prompt "Opção: ")
  -- Sintaxe: "pure $ case ..." embrulha o resultado do case numa ação IO.
  pure $ case outcome of
    -- ... fazemos de conta que escolheu sair, para ainda gravar.
    Left _ -> "0"
    -- Caso normal: a opção escrita.
    Right value -> value

-- | Guarda o estado ao sair e informa o resultado.
saveAndReport :: [Project] -> IO ()
saveAndReport projects = do
  -- Grava o estado atual.
  result <- P.saveState projects
  case result of
    -- Não deu para gravar, o utilizador tem de saber.
    Left err -> putStrLn ("Erro ao guardar o estado: " ++ err)
    -- Gravado.
    Right () -> putStrLn "Estado guardado."
