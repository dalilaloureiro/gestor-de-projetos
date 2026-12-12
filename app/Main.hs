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

import Domain
import Model
import Parsing
import qualified Persistence as P
import Reports
import Seed (estadoInicial)
import System.Exit (exitFailure)
import System.IO (hFlush, stdout)
import System.IO.Error (tryIOError)

-- Arranque --------------------------------------------------------------------

-- | Ponto de entrada: prepara o diretório, carrega o estado e entra no menu.
main :: IO ()
main = do
  P.ensureDataDir
  exists <- P.stateFileExists
  projects <-
    if exists
      then loadExistingState
      else do
        putStrLn
          "Ficheiro de estado inexistente: a usar os dados de demonstração."
        pure estadoInicial
  menuLoop projects

-- | Carrega o estado existente ou termina com erro se o ficheiro for inválido.
loadExistingState :: IO [Project]
loadExistingState = do
  result <- P.loadState
  case result of
    Left err -> do
      putStrLn ("Erro ao carregar o estado: " ++ err)
      putStrLn "Corrige ou remove data/state.txt e volta a arrancar."
      exitFailure
    Right projects -> pure projects

-- | Ciclo principal do menu.
menuLoop :: [Project] -> IO ()
menuLoop projects = do
  printMenu
  option <- readOption
  case option of
    "0" -> do
      saveAndReport projects
      putStrLn "Até à próxima."
    "1" -> runOp projects projectsOp
    "2" -> runOp projects createProjectOp
    "3" -> runOp projects addMemberOp
    "4" -> runOp projects createTaskOp
    "5" -> runOp projects assignTaskOp
    "6" -> runOp projects setStatusOp
    "7" -> runOp projects filterTasksOp
    "8" -> runOp projects searchTasksOp
    "9" -> runOp projects reportOp
    other -> do
      putStrLn ("Opção inválida: " ++ other)
      menuLoop projects

-- | Imprime o menu.
printMenu :: IO ()
printMenu = do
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
  result <- action projects
  next <- case result of
    Left err -> do
      putStrLn ("Erro: " ++ err)
      pure projects
    Right updated -> pure updated
  menuLoop next

-- Operações do menu -----------------------------------------------------------

-- | Opção 1: lista os projetos e permite consultar um deles.
projectsOp :: [Project] -> IO (Either String [Project])
projectsOp projects = do
  mapM_ (putStrLn . formatProjectLine) projects
  raw <- prompt "ID do projeto a consultar (vazio = voltar): "
  if null raw
    then pure (Right projects)
    else case resolveProject raw projects of
      Left err -> pure (Left err)
      Right project -> do
        putStrLn (formatProjectLine project)
        putStrLn (projectDesc project)
        putStrLn "Membros:"
        mapM_ (putStrLn . formatMemberLine) (projectMembers project)
        putStrLn "Tarefas:"
        mapM_ (putStrLn . formatTaskLine) (projectTasks project)
        pure (Right projects)

-- | Opção 2: cria um projeto.
createProjectOp :: [Project] -> IO (Either String [Project])
createProjectOp projects = do
  name <- prompt "Nome do projeto: "
  description <- prompt "Descrição: "
  pure $ do
    validName <- checkText "Nome do projeto" name
    validDescription <- checkText "Descrição" description
    createProject validName validDescription projects

-- | Opção 3: acrescenta um membro a um projeto.
addMemberOp :: [Project] -> IO (Either String [Project])
addMemberOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      name <- prompt "Nome do membro: "
      pure $ do
        validName <- checkText "Nome do membro" name
        updateProject (projectId project) (createMember validName) projects

-- | Opção 4: cria uma tarefa num projeto.
createTaskOp :: [Project] -> IO (Either String [Project])
createTaskOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      putStrLn "Membros do projeto:"
      mapM_ (putStrLn . formatMemberLine) (projectMembers project)
      title <- prompt "Título da tarefa: "
      description <- prompt "Descrição da tarefa: "
      priorityRaw <- prompt "Prioridade (1-4): "
      assigneeRaw <- prompt "Responsável (ID do membro, vazio = nenhum): "
      dependenciesRaw <- prompt "Dependências (IDs separados por vírgulas, vazio = nenhuma): "
      pure $ do
        validTitle <- checkText "Título da tarefa" title
        validDescription <- checkText "Descrição da tarefa" description
        priority <- parsePriority priorityRaw
        assignee <- parseOptionalMemberId assigneeRaw
        dependencies <- parseIdList dependenciesRaw
        updateProject
          (projectId project)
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
      putStrLn "Tarefas do projeto:"
      mapM_ (putStrLn . formatTaskLine) (projectTasks project)
      putStrLn "Membros do projeto:"
      mapM_ (putStrLn . formatMemberLine) (projectMembers project)
      taskIdRaw <- prompt "ID da tarefa: "
      memberIdRaw <- prompt "ID do membro: "
      pure $ do
        tid <- parseTaskId taskIdRaw
        mid <- parseMemberId memberIdRaw
        updateProject (projectId project) (assignTask tid mid) projects

-- | Opção 6: muda o estado de uma tarefa.
setStatusOp :: [Project] -> IO (Either String [Project])
setStatusOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      putStrLn "Tarefas do projeto:"
      mapM_ (putStrLn . formatTaskLine) (projectTasks project)
      taskIdRaw <- prompt "ID da tarefa: "
      statusRaw <- prompt "Novo estado (ToDo/InProgress/Review/Done): "
      pure $ do
        tid <- parseTaskId taskIdRaw
        status <- parseTaskStatus statusRaw
        updateProject (projectId project) (setTaskStatus tid status) projects

-- | Opção 7: filtra as tarefas de um projeto.
filterTasksOp :: [Project] -> IO (Either String [Project])
filterTasksOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      putStrLn "1. Por estado"
      putStrLn "2. Por prioridade"
      putStrLn "3. Por responsável"
      choice <- prompt "Critério: "
      case choice of
        "1" -> do
          raw <- prompt "Estado: "
          case parseTaskStatus raw of
            Left err -> pure (Left err)
            Right status ->
              printTasks projects (filterByStatus status (projectTasks project))
        "2" -> do
          raw <- prompt "Prioridade (1-4): "
          case parsePriority raw of
            Left err -> pure (Left err)
            Right priority ->
              printTasks projects (filterByPriority priority (projectTasks project))
        "3" -> do
          raw <- prompt "ID do membro: "
          case parseMemberId raw of
            Left err -> pure (Left err)
            Right mid ->
              printTasks projects (filterByAssignee mid (projectTasks project))
        _ -> pure (Left ("Critério inválido: " ++ choice))

-- | Opção 8: pesquisa tarefas por texto.
searchTasksOp :: [Project] -> IO (Either String [Project])
searchTasksOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      query <- prompt "Texto a pesquisar: "
      mapM_ (putStrLn . formatTaskLine) (searchTasks query (projectTasks project))
      pure (Right projects)

-- | Opção 9: imprime o relatório de um projeto.
reportOp :: [Project] -> IO (Either String [Project])
reportOp projects = do
  picked <- pickProject projects
  case picked of
    Left err -> pure (Left err)
    Right project -> do
      putStrLn (projectReport project)
      pure (Right projects)

-- Auxiliares de IO ------------------------------------------------------------

-- | Imprime a lista de tarefas já validada.
printTasks :: [Project] -> [Task] -> IO (Either String [Project])
printTasks projects tasks = do
  mapM_ (putStrLn . formatTaskLine) tasks
  pure (Right projects)

-- | Rejeita o separador do formato do ficheiro.
checkText :: String -> String -> Either String String
checkText label value
  | '|' `elem` value =
      Left ("Campo inválido (" ++ label ++ "): não pode conter '|'.")
  | otherwise = Right value

-- | Pede o ID de um projeto e devolve-o validado.
pickProject :: [Project] -> IO (Either String Project)
pickProject projects = do
  mapM_ (putStrLn . formatProjectLine) projects
  raw <- prompt "ID do projeto: "
  pure (resolveProject raw projects)

-- | Valida um ID de projeto já lido e resolve-o para o projeto.
resolveProject :: String -> [Project] -> Either String Project
resolveProject raw projects = do
  pid <- parseProjectId raw
  case findProject pid projects of
    Nothing -> Left ("Projeto inexistente: " ++ show pid)
    Just project -> Right project

-- | Escreve o prompt e lê uma linha, já sem espaços nas pontas.
prompt :: String -> IO String
prompt label = do
  putStr label
  hFlush stdout
  line <- getLine
  pure (trim line)

-- | Lê a opção do menu; o fim de 'stdin' equivale a sair.
readOption :: IO String
readOption = do
  outcome <- tryIOError (prompt "Opção: ")
  pure $ case outcome of
    Left _ -> "0"
    Right value -> value

-- | Guarda o estado ao sair e informa o resultado.
saveAndReport :: [Project] -> IO ()
saveAndReport projects = do
  result <- P.saveState projects
  case result of
    Left err -> putStrLn ("Erro ao guardar o estado: " ++ err)
    Right () -> putStrLn "Estado guardado."
