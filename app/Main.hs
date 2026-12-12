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

import Data.Char (isSpace)
import Data.List (dropWhileEnd)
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
    "1" -> runOp projects listProjectsOp
    "2" -> runOp projects consultProjectOp
    "3" -> runOp projects createProjectOp
    "4" -> runOp projects addMemberOp
    "5" -> runOp projects createTaskOp
    "6" -> runOp projects assignTaskOp
    "7" -> runOp projects setStatusOp
    "8" -> runOp projects filterTasksOp
    "9" -> runOp projects searchTasksOp
    "10" -> runOp projects reportOp
    "11" -> runOp projects saveOp
    other -> do
      putStrLn ("Opção inválida: " ++ other)
      menuLoop projects

-- | Imprime o menu.
printMenu :: IO ()
printMenu = do
  putStrLn ""
  putStrLn "=== Gestor de Projetos - Fase 3 ==="
  putStrLn " 1. Projetos: listar"
  putStrLn " 2. Projetos: consultar"
  putStrLn " 3. Projetos: criar"
  putStrLn " 4. Projetos: adicionar membro"
  putStrLn " 5. Tarefas: criar"
  putStrLn " 6. Tarefas: atribuir a membro"
  putStrLn " 7. Tarefas: mudar estado"
  putStrLn " 8. Consultas: filtrar tarefas"
  putStrLn " 9. Consultas: pesquisar tarefas"
  putStrLn "10. Relatórios: relatório de projeto"
  putStrLn "11. Estado: guardar"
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

-- | Opção 1: lista os projetos.
listProjectsOp :: [Project] -> IO (Either String [Project])
listProjectsOp projects = do
  mapM_ (putStrLn . formatProjectLine) projects
  pure (Right projects)

-- | Opção 2: mostra os detalhes de um projeto.
consultProjectOp :: [Project] -> IO (Either String [Project])
consultProjectOp projects =
  pickProject projects `andThen` \project -> do
    putStrLn (formatProjectLine project)
    putStrLn (projectDesc project)
    putStrLn "Membros:"
    mapM_ (putStrLn . formatMemberLine) (projectMembers project)
    putStrLn "Tarefas:"
    mapM_ (putStrLn . formatTaskLine) (projectTasks project)
    pure (Right projects)

-- | Opção 3: cria um projeto.
createProjectOp :: [Project] -> IO (Either String [Project])
createProjectOp projects =
  askText "Nome do projeto: " `andThen` \name ->
    askText "Descrição: " `andThen` \description ->
      pure (createProject name description projects)

-- | Opção 4: acrescenta um membro a um projeto.
addMemberOp :: [Project] -> IO (Either String [Project])
addMemberOp projects =
  pickProject projects `andThen` \project ->
    askText "Nome do membro: " `andThen` \name ->
      pure (updateProject (projectId project) (createMember name) projects)

-- | Opção 5: cria uma tarefa num projeto.
createTaskOp :: [Project] -> IO (Either String [Project])
createTaskOp projects =
  pickProject projects `andThen` \project -> do
    putStrLn "Membros do projeto:"
    mapM_ (putStrLn . formatMemberLine) (projectMembers project)
    askText "Título da tarefa: " `andThen` \title ->
      askText "Descrição da tarefa: " `andThen` \description ->
        askPriority `andThen` \priority ->
          askOptionalMember `andThen` \assignee ->
            askDependencies `andThen` \dependencies ->
              pure
                ( updateProject
                    (projectId project)
                    (createTask title description priority assignee dependencies)
                    projects
                )

-- | Opção 6: atribui uma tarefa a um membro.
assignTaskOp :: [Project] -> IO (Either String [Project])
assignTaskOp projects =
  pickProject projects `andThen` \project -> do
    putStrLn "Tarefas do projeto:"
    mapM_ (putStrLn . formatTaskLine) (projectTasks project)
    putStrLn "Membros do projeto:"
    mapM_ (putStrLn . formatMemberLine) (projectMembers project)
    askTaskId `andThen` \tid ->
      askMemberId `andThen` \mid ->
        pure (updateProject (projectId project) (assignTask tid mid) projects)

-- | Opção 7: muda o estado de uma tarefa.
setStatusOp :: [Project] -> IO (Either String [Project])
setStatusOp projects =
  pickProject projects `andThen` \project -> do
    putStrLn "Tarefas do projeto:"
    mapM_ (putStrLn . formatTaskLine) (projectTasks project)
    askTaskId `andThen` \tid ->
      askStatus `andThen` \status ->
        pure (updateProject (projectId project) (setTaskStatus tid status) projects)

-- | Opção 8: filtra as tarefas de um projeto.
filterTasksOp :: [Project] -> IO (Either String [Project])
filterTasksOp projects =
  pickProject projects `andThen` \project -> do
    putStrLn "1. Por estado"
    putStrLn "2. Por prioridade"
    putStrLn "3. Por responsável"
    choice <- prompt "Critério: "
    case choice of
      "1" -> do
        raw <- prompt "Estado: "
        printTasks projects
          (fmap (\status -> filterByStatus status (projectTasks project)) (parseTaskStatus raw))
      "2" -> do
        raw <- prompt "Prioridade (1-4): "
        printTasks projects
          (fmap (\priority -> filterByPriority priority (projectTasks project)) (parsePriority raw))
      "3" -> do
        raw <- prompt "ID do membro: "
        printTasks projects
          (fmap (\mid -> filterByAssignee mid (projectTasks project)) (parseMemberId raw))
      _ -> pure (Left ("Critério inválido: " ++ choice))

-- | Opção 9: pesquisa tarefas por texto.
searchTasksOp :: [Project] -> IO (Either String [Project])
searchTasksOp projects =
  pickProject projects `andThen` \project -> do
    query <- prompt "Texto a pesquisar: "
    mapM_ (putStrLn . formatTaskLine) (searchTasks query (projectTasks project))
    pure (Right projects)

-- | Opção 10: imprime o relatório de um projeto.
reportOp :: [Project] -> IO (Either String [Project])
reportOp projects =
  pickProject projects `andThen` \project -> do
    putStrLn (projectReport project)
    pure (Right projects)

-- | Opção 11: guarda o estado.
saveOp :: [Project] -> IO (Either String [Project])
saveOp projects = do
  result <- P.saveState projects
  case result of
    Left err -> pure (Left err)
    Right () -> do
      putStrLn "Estado guardado."
      pure (Right projects)

-- Auxiliares de IO ------------------------------------------------------------

-- | Imprime a lista de tarefas de um resultado já validado.
printTasks :: [Project] -> Either String [Task] -> IO (Either String [Project])
printTasks projects result = case result of
  Left err -> pure (Left err)
  Right tasks -> do
    mapM_ (putStrLn . formatTaskLine) tasks
    pure (Right projects)

-- | Pede o ID de um projeto e devolve-o validado.
pickProject :: [Project] -> IO (Either String Project)
pickProject projects = do
  mapM_ (putStrLn . formatProjectLine) projects
  raw <- prompt "ID do projeto: "
  pure $ do
    pid <- parseProjectId raw
    maybe
      (Left ("Projeto inexistente: " ++ show pid))
      Right
      (findProject pid projects)

-- | Sequencia um passo de IO que pode falhar; só continua em caso de sucesso.
andThen :: IO (Either String a) -> (a -> IO (Either String b)) -> IO (Either String b)
andThen first next = do
  result <- first
  case result of
    Left err -> pure (Left err)
    Right value -> next value

-- | Pede um campo de texto e rejeita o separador do formato do ficheiro.
askText :: String -> IO (Either String String)
askText label = do
  raw <- prompt label
  pure
    ( if '|' `elem` raw
        then Left ("Campo inválido (" ++ label ++ "): não pode conter '|'.")
        else Right raw
    )

-- | Pede uma prioridade.
askPriority :: IO (Either String Priority)
askPriority = do
  raw <- prompt "Prioridade (1-4): "
  pure (parsePriority raw)

-- | Pede um responsável opcional.
askOptionalMember :: IO (Either String (Maybe MemberId))
askOptionalMember = do
  raw <- prompt "Responsável (ID do membro, vazio = nenhum): "
  pure (parseOptionalMemberId raw)

-- | Pede a lista de dependências.
askDependencies :: IO (Either String [TaskId])
askDependencies = do
  raw <- prompt "Dependências (IDs separados por vírgulas, vazio = nenhuma): "
  pure (parseIdList raw)

-- | Pede um ID de tarefa.
askTaskId :: IO (Either String TaskId)
askTaskId = do
  raw <- prompt "ID da tarefa: "
  pure (parseTaskId raw)

-- | Pede um ID de membro.
askMemberId :: IO (Either String MemberId)
askMemberId = do
  raw <- prompt "ID do membro: "
  pure (parseMemberId raw)

-- | Pede o novo estado de uma tarefa.
askStatus :: IO (Either String TaskStatus)
askStatus = do
  raw <- prompt "Novo estado (ToDo/InProgress/Review/Done): "
  pure (parseTaskStatus raw)

-- | Escreve o prompt e lê uma linha, já sem espaços nas pontas.
prompt :: String -> IO String
prompt label = do
  putStr label
  hFlush stdout
  line <- getLine
  pure (trim line)

-- | Remove espaços em branco no início e no fim.
trim :: String -> String
trim = dropWhileEnd isSpace . dropWhile isSpace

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
