{-|
Module      : Parsing
Description : Parsing e validação de dados externos (ficheiros, entrada do utilizador)
Copyright   : (c) 2024 Francisco, Dalila, Duarte
License     : MIT
Maintainer  : exemplo@universidade.pt

Responsável por:
- Parsing de ficheiros de persistência (formato próprio simples)
- Parsing e validação de entrada do utilizador (menu textual)
- Conversão entre representações externas e tipos do modelo
- Uso de 'Either' para reportar erros de parsing/validação de forma explícita

A separação entre 'Parsing' (dados externos -> modelo) e 'Domain'
(modelo -> modelo) mantém o núcleo funcional puro.
-}
module Parsing
  -- Funções que este módulo disponibiliza aos outros.
  ( -- * Parsing de ficheiros de estado
    parseProjects
  , parseProject
  , parseTask
  , parseMember
    -- * Parsing de entrada do utilizador
  , parseProjectId
  , parseTaskId
  , parseMemberId
  , parsePriority
  , parseTaskStatus
  , parseIdList
  , parseOptionalMemberId
    -- * Serialização (modelo -> texto)
  , showProjects
  , showProject
  , showTask
  , showMember
    -- * Utilitários
  , trim
  ) where

-- Os tipos que vamos construir a partir do texto.
import Model
-- O Domain é importado "qualified": usa-se sempre como Domain.qualquerCoisa.
import qualified Domain
-- isSpace para os espaços, toLower para aceitar maiúsculas e minúsculas.
import Data.Char (isSpace, toLower)
-- intercalate junta uma lista de textos com um separador pelo meio.
import Data.List (intercalate)
-- readMaybe converte texto em número sem rebentar: se falhar dá Nothing.
import Text.Read (readMaybe)

-- Parsing de ficheiros de estado ----------------------------------------------

-- | Parsing da lista completa de projetos a partir de texto
parseProjects :: String -> Either String [Project]
parseProjects raw =
  -- Parte o texto em linhas úteis e lê projeto a projeto.
  parseProjectLines (stateLines raw)

-- | Parsing de um projeto
parseProject :: String -> Either String Project
parseProject raw =
  -- Lê um bloco e vê o que sobrou.
  case parseProjectBlock (stateLines raw) of
    -- Se deu erro, passamo-lo para cima.
    Left err -> Left err
    -- Não sobrou nada: era mesmo um só projeto.
    Right (project, []) -> Right project
    -- Sobraram linhas, ou seja, apareceu outro PROJECT.
    Right (_, _ : _) -> Left "Segundo PROJECT no mesmo bloco"

-- | Parsing de uma tarefa
parseTask :: String -> Either String Task
parseTask raw =
  -- Cada campo da linha vem separado por "|".
  case splitOnPipe raw of
    -- Esperamos exatamente oito campos, o primeiro dos quais é "TASK".
    -- Sintaxe: o padrão é uma lista com exatamente oito elementos. O primeiro tem
    -- de ser o texto "TASK"; os outros ficam guardados com os nomes indicados.
    -- O "-> do" abre uma sequência de passos que podem falhar.
    ["TASK", taskIdRaw, title, description, statusRaw, priorityRaw,
     assigneeRaw, dependenciesRaw] -> do
      -- Cada campo é validado; ao primeiro erro, a leitura para.
      identifier <- parseTaskId taskIdRaw
      status <- parseTaskStatus statusRaw
      priority <- parsePriority priorityRaw
      assignee <- parseOptionalMemberId assigneeRaw
      dependencies <- parseIdList dependenciesRaw
      -- Tudo válido: montamos a tarefa pela ordem dos campos do record.
      -- Sintaxe: "Task" usado como função: recebe os sete campos pela ordem em que
      -- foram declarados no record.
      Right (Task identifier title description status priority assignee dependencies)
    -- Número de campos errado ou prefixo diferente.
    _ -> Left ("Formato inválido de TASK: " ++ raw)

-- | Parsing de um membro
parseMember :: String -> Either String Member
parseMember raw =
  -- Mesma técnica, mas a linha de um membro só tem três campos.
  case splitOnPipe raw of
    ["MEMBER", memberIdRaw, name] -> do
      -- O ID tem de ser um inteiro positivo.
      identifier <- parseMemberId memberIdRaw
      Right (Member identifier name)
    -- Qualquer outro formato é recusado.
    _ -> Left ("Formato inválido de MEMBER: " ++ raw)

-- Parsing de entrada do utilizador --------------------------------------------

-- | Parsing de ProjectId a partir de String (valida > 0)
parseProjectId :: String -> Either String ProjectId
-- Reaproveita a validação genérica, só muda o nome usado no erro.
-- Sintaxe: não aparece o argumento. "parsePositiveId" com um só argumento já
-- devolve a função "String -> Either String ProjectId".
parseProjectId = parsePositiveId "ID de projeto"

-- | Parsing de TaskId a partir de String (valida > 0)
parseTaskId :: String -> Either String TaskId
parseTaskId = parsePositiveId "ID de tarefa"

-- | Parsing de MemberId a partir de String (valida > 0)
parseMemberId :: String -> Either String MemberId
parseMemberId = parsePositiveId "ID de membro"

-- | Parsing de prioridade a partir de String: aceita "1" a "4" e valida o intervalo.
parsePriority :: String -> Either String Priority
parsePriority raw =
  -- Tira os espaços e tenta ler como número.
  case readMaybe (trim raw) of
    -- Sintaxe: um ramo do case pode ter guarda ("| condição"). Se a condição
    -- falhar, passa ao ramo seguinte, neste caso o "_", que apanha tudo.
    Just priority
      -- Só aceitamos se estiver entre 1 e 4.
      | priority >= 1 && priority <= 4 -> Right priority
    -- Não é número ou está fora do intervalo.
    _ -> Left ("Prioridade inválida: " ++ raw)

-- | Parsing de TaskStatus a partir de String (case-insensitive)
parseTaskStatus :: String -> Either String TaskStatus
parseTaskStatus raw =
  -- Passa para minúsculas, para "Done" e "done" serem a mesma coisa.
  case map toLower (trim raw) of
    "todo" -> Right ToDo
    "inprogress" -> Right InProgress
    "review" -> Right Review
    "done" -> Right Done
    -- Qualquer outra palavra não é um estado.
    _ -> Left ("Estado de tarefa inválido: " ++ raw)

-- | Parsing de uma lista de IDs de tarefas separados por vírgulas.
parseIdList :: String -> Either String [TaskId]
parseIdList raw
  -- Campo vazio significa que não há dependências.
  | all isSpace raw = Right []
  -- Senão, parte pelas vírgulas e valida um ID de cada vez.
  | otherwise = parseIds (splitOnComma raw)
  where
    parseIds :: [String] -> Either String [TaskId]
    -- Fim da lista.
    parseIds [] = Right []
    parseIds (rawId : rest) = do
      -- Valida o primeiro...
      identifier <- parseTaskId rawId
      -- ... depois os restantes (recursivamente)...
      identifiers <- parseIds rest
      -- ... e junta tudo pela ordem original.
      Right (identifier : identifiers)

-- | Parsing de um responsável opcional.
parseOptionalMemberId :: String -> Either String (Maybe MemberId)
parseOptionalMemberId raw
  -- Vazio: a tarefa não tem responsável.
  | all isSpace raw = Right Nothing
  | otherwise =
      -- Há texto, por isso tem de ser um ID válido.
      case parseMemberId raw of
        Left err -> Left err
        -- Embrulha o ID em Just.
        Right mid -> Right (Just mid)

parsePositiveId :: String -> String -> Either String Int
parsePositiveId label raw =
  -- Serve para os três tipos de ID. "label" é o que aparece na mensagem de erro.
  case readMaybe (trim raw) of
    Just identifier
      -- Zero e negativos não são IDs válidos.
      | identifier > 0 -> Right identifier
    -- Não é um inteiro positivo.
    _ -> Left (label ++ " inválido: " ++ raw)

trim :: String -> String
-- Lê-se da direita para a esquerda: inverte, corta os espaços, volta a
-- inverter e corta outra vez. Ficam limpas as duas pontas.
-- Sintaxe: "." compõe funções, "(f . g) x" é "f (g x)". Lê-se da direita
-- para a esquerda, e o texto de entrada nem precisa de nome.
trim = dropWhile isSpace . reverse . dropWhile isSpace . reverse

splitOn :: Char -> String -> [String]
splitOn separator input =
  -- "break" separa tudo o que vem antes do primeiro separador.
  -- Sintaxe: "break" devolve um par e "(part, rest)" separa-o.
  -- "(== separator)" é uma função que compara com o separador.
  let (part, rest) = break (== separator) input
   -- Guarda esse pedaço e vê se ainda há texto por tratar.
   -- Sintaxe: "x : lista" acrescenta x ao início. O "case" a seguir ao ":"
   -- calcula essa lista.
   in part : case rest of
        -- Acabou.
        [] -> []
        -- Salta o separador e repete para o que resta. Campos vazios são mantidos.
        _ : remaining -> splitOn separator remaining

splitOnComma :: String -> [String]
-- Para listas de dependências.
splitOnComma = splitOn ','

splitOnPipe :: String -> [String]
-- Para os campos de cada linha do ficheiro.
splitOnPipe = splitOn '|'

parseProjectLines :: [String] -> Either String [Project]
-- Sem linhas, sem projetos (ficheiro vazio é válido).
parseProjectLines [] = Right []
parseProjectLines rawLines = do
  -- Lê um projeto e fica com as linhas que sobram...
  (project, remaining) <- parseProjectBlock rawLines
  -- ... lê os seguintes a partir daí...
  projects <- parseProjectLines remaining
  -- ... e junta o primeiro à frente.
  Right (project : projects)

parseProjectBlock :: [String] -> Either String (Project, [String])
-- Não há nada para ler.
parseProjectBlock [] = Left "Projeto vazio"
parseProjectBlock (line : rest)
  -- Um bloco tem de começar obrigatoriamente por uma linha PROJECT.
  | recordPrefix line == "PROJECT" = do
      -- Lê o cabeçalho.
      project <- parseProjectHeader line
      -- As linhas até ao próximo PROJECT pertencem a este projeto.
      -- Sintaxe: dentro de um "do", o "let" não leva "in".
      let (records, remaining) = break isProjectLine rest
      -- Acrescenta os membros e as tarefas.
      updatedProject <- parseProjectRecords project records
      -- Devolve o projeto completo e o que ainda falta ler.
      Right (updatedProject, remaining)
  | otherwise = Left ("Esperado PROJECT antes de: " ++ line)

parseProjectHeader :: String -> Either String Project
parseProjectHeader line =
  -- O cabeçalho tem quatro campos: PROJECT, ID, nome e descrição.
  case splitOnPipe line of
    ["PROJECT", projectIdRaw, nameRaw, descriptionRaw] -> do
      -- Só o ID precisa de validação; o resto é texto.
      identifier <- parseProjectId projectIdRaw
      -- Começa sem membros nem tarefas, que são acrescentados a seguir.
      Right (Project identifier nameRaw descriptionRaw [] [])
    _ -> Left ("Formato inválido de PROJECT: " ++ line)

parseProjectRecords :: Project -> [String] -> Either String Project
-- Já não há linhas: o projeto está pronto.
parseProjectRecords project [] = Right project
parseProjectRecords project (line : rest) = do
  -- Junta o registo desta linha ao projeto...
  updatedProject <- addProjectRecord project line
  -- ... e continua com as restantes.
  parseProjectRecords updatedProject rest

addProjectRecord :: Project -> String -> Either String Project
addProjectRecord project line =
  -- O início da linha diz-nos de que tipo de registo se trata.
  case recordPrefix line of
    "MEMBER" -> do
      -- Lê o membro.
      member <- parseMember line
      -- Não pode haver dois membros com o mesmo ID.
      -- Sintaxe: "map memberId membros" dá a lista dos IDs já usados; o "elem"
      -- (entre crases) verifica se o novo ID está lá.
      if memberId member `elem` map memberId (projectMembers project)
        then Left ("ID de membro duplicado: " ++ show (memberId member))
        -- Entra no fim da lista, para manter a ordem do ficheiro.
        else Right project
          { projectMembers = projectMembers project ++ [member]
          }
    "TASK" -> do
      -- Lê a tarefa.
      task <- parseTask line
      -- Também não pode haver tarefas com ID repetido.
      if taskId task `elem` map taskId (projectTasks project)
        then Left ("ID de tarefa duplicado: " ++ show (taskId task))
        -- Acrescenta a tarefa.
        else Right project
          { projectTasks = projectTasks project ++ [task]
          }
    -- Na prática não chega aqui, porque o bloco é cortado antes do próximo PROJECT.
    "PROJECT" ->
      Left ("Segundo PROJECT no mesmo bloco: " ++ line)
    -- Linha que não sabemos interpretar.
    _ ->
      Left ("Prefixo desconhecido: " ++ line)

recordPrefix :: String -> String
-- Tudo o que aparece antes do primeiro "|".
-- Sintaxe: "(/= '|')" é a condição "diferente de |"; "takeWhile" vai tirando
-- caracteres enquanto ela for verdadeira. Aspas simples são um Char.
recordPrefix = takeWhile (/= '|')

isProjectLine :: String -> Bool
-- Serve para saber onde começa o projeto seguinte.
isProjectLine line = recordPrefix line == "PROJECT"

stateLines :: String -> [String]
stateLines raw =
  -- Divide em linhas, limpa o "\r" do Windows e deita fora as linhas em branco.
  filter (not . all isSpace) (map stripTrailingCR (lines raw))

stripTrailingCR :: String -> String
stripTrailingCR line =
  -- Espreita o fim da linha (o início, depois de invertida).
  case reverse line of
    -- Acabava em "\r": removemos esse carácter.
    -- Sintaxe: o padrão "'\r' : rest" só encaixa se o primeiro carácter for '\r'.
    '\r' : rest -> reverse rest
    -- Não acabava: fica como estava.
    _ -> line

-- Serialização (modelo -> texto) ----------------------------------------------

-- | Serializa a lista completa de projetos para texto
showProjects :: [Project] -> String
-- Serializa cada projeto e deixa uma linha em branco entre eles.
showProjects = intercalate "\n\n" . map showProject

-- | Serializa um projeto
showProject :: Project -> String
showProject project =
  -- "unlines" mete uma mudança de linha no fim de cada elemento.
  -- Sintaxe: "a : map f xs ++ map g ys" lê-se como "a : (map f xs ++ map g ys)".
  unlines
    -- Primeiro o cabeçalho do projeto...
    ( projectHeader project
        -- ... depois os membros...
        : map showMember (projectMembers project)
        -- ... e por fim as tarefas.
        ++ map showTask (projectTasks project)
    )

-- | Serializa uma tarefa
showTask :: Task -> String
showTask task =
  -- Os campos são colados com "|", pela mesma ordem em que o parseTask os lê.
  intercalate
    "|"
    [ "TASK"
    , show (taskId task)
    , taskTitle task
    , taskDescription task
    , Domain.showStatus (taskStatus task)
    , show (taskPriority task)
    -- Sem responsável fica o campo vazio.
    -- Sintaxe: "maybe valorSeNothing funcao x": sem valor dá "", e com
    -- "Just n" dá "show n".
    , maybe "" show (taskAssignee task)
    -- Dependências separadas por vírgulas.
    , intercalate "," (map show (taskDependsOn task))
    ]

-- | Serializa um membro
showMember :: Member -> String
showMember member =
  -- Linha MEMBER: o formato que o parseMember espera.
  intercalate "|" ["MEMBER", show (memberId member), memberName member]

projectHeader :: Project -> String
projectHeader project =
  -- Linha PROJECT, com os quatro campos.
  -- Nota: se um texto tiver "|", o formato parte-se. O Main impede isso na entrada.
  intercalate
    "|"
    [ "PROJECT"
    , show (projectId project)
    , projectName project
    , projectDesc project
    ]