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

import Model
import qualified Domain
import Data.Char (isSpace, toLower)
import Data.List (intercalate)
import Text.Read (readMaybe)

-- Parsing de ficheiros de estado ----------------------------------------------

-- | Parsing da lista completa de projetos a partir de texto
parseProjects :: String -> Either String [Project]
parseProjects raw =
  parseProjectLines (stateLines raw)

-- | Parsing de um projeto
parseProject :: String -> Either String Project
parseProject raw =
  case parseProjectBlock (stateLines raw) of
    Left err -> Left err
    Right (project, []) -> Right project
    Right (_, _ : _) -> Left "Segundo PROJECT no mesmo bloco"

-- | Parsing de uma tarefa
parseTask :: String -> Either String Task
parseTask raw =
  case splitOnPipe raw of
    ["TASK", taskIdRaw, title, description, statusRaw, priorityRaw,
     assigneeRaw, dependenciesRaw] -> do
      identifier <- parseTaskId taskIdRaw
      status <- parseTaskStatus statusRaw
      priority <- parsePriority priorityRaw
      assignee <- parseOptionalMemberId assigneeRaw
      dependencies <- parseIdList dependenciesRaw
      Right (Task identifier title description status priority assignee dependencies)
    _ -> Left ("Formato inválido de TASK: " ++ raw)

-- | Parsing de um membro
parseMember :: String -> Either String Member
parseMember raw =
  case splitOnPipe raw of
    ["MEMBER", memberIdRaw, name] -> do
      identifier <- parseMemberId memberIdRaw
      Right (Member identifier name)
    _ -> Left ("Formato inválido de MEMBER: " ++ raw)

-- Parsing de entrada do utilizador --------------------------------------------

-- | Parsing de ProjectId a partir de String (valida > 0)
parseProjectId :: String -> Either String ProjectId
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
  case readMaybe (trim raw) of
    Just priority
      | priority >= 1 && priority <= 4 -> Right priority
    _ -> Left ("Prioridade inválida: " ++ raw)

-- | Parsing de TaskStatus a partir de String (case-insensitive)
parseTaskStatus :: String -> Either String TaskStatus
parseTaskStatus raw =
  case map toLower (trim raw) of
    "todo" -> Right ToDo
    "inprogress" -> Right InProgress
    "review" -> Right Review
    "done" -> Right Done
    _ -> Left ("Estado de tarefa inválido: " ++ raw)

-- | Parsing de uma lista de IDs de tarefas separados por vírgulas.
parseIdList :: String -> Either String [TaskId]
parseIdList raw
  | all isSpace raw = Right []
  | otherwise = parseIds (splitOnComma raw)
  where
    parseIds :: [String] -> Either String [TaskId]
    parseIds [] = Right []
    parseIds (rawId : rest) = do
      identifier <- parseTaskId rawId
      identifiers <- parseIds rest
      Right (identifier : identifiers)

-- | Parsing de um responsável opcional.
parseOptionalMemberId :: String -> Either String (Maybe MemberId)
parseOptionalMemberId raw
  | all isSpace raw = Right Nothing
  | otherwise =
      case parseMemberId raw of
        Left err -> Left err
        Right mid -> Right (Just mid)

parsePositiveId :: String -> String -> Either String Int
parsePositiveId label raw =
  case readMaybe (trim raw) of
    Just identifier
      | identifier > 0 -> Right identifier
    _ -> Left (label ++ " inválido: " ++ raw)

trim :: String -> String
trim = dropWhile isSpace . reverse . dropWhile isSpace . reverse

splitOn :: Char -> String -> [String]
splitOn separator input =
  let (part, rest) = break (== separator) input
   in part : case rest of
        [] -> []
        _ : remaining -> splitOn separator remaining

splitOnComma :: String -> [String]
splitOnComma = splitOn ','

splitOnPipe :: String -> [String]
splitOnPipe = splitOn '|'

parseProjectLines :: [String] -> Either String [Project]
parseProjectLines [] = Right []
parseProjectLines rawLines = do
  (project, remaining) <- parseProjectBlock rawLines
  projects <- parseProjectLines remaining
  Right (project : projects)

parseProjectBlock :: [String] -> Either String (Project, [String])
parseProjectBlock [] = Left "Projeto vazio"
parseProjectBlock (line : rest)
  | recordPrefix line == "PROJECT" = do
      project <- parseProjectHeader line
      let (records, remaining) = break isProjectLine rest
      updatedProject <- parseProjectRecords project records
      Right (updatedProject, remaining)
  | otherwise = Left ("Esperado PROJECT antes de: " ++ line)

parseProjectHeader :: String -> Either String Project
parseProjectHeader line =
  case splitOnPipe line of
    ["PROJECT", projectIdRaw, nameRaw, descriptionRaw] -> do
      identifier <- parseProjectId projectIdRaw
      Right (Project identifier nameRaw descriptionRaw [] [])
    _ -> Left ("Formato inválido de PROJECT: " ++ line)

parseProjectRecords :: Project -> [String] -> Either String Project
parseProjectRecords project [] = Right project
parseProjectRecords project (line : rest) = do
  updatedProject <- addProjectRecord project line
  parseProjectRecords updatedProject rest

addProjectRecord :: Project -> String -> Either String Project
addProjectRecord project line =
  case recordPrefix line of
    "MEMBER" -> do
      member <- parseMember line
      if memberId member `elem` map memberId (projectMembers project)
        then Left ("ID de membro duplicado: " ++ show (memberId member))
        else Right project
          { projectMembers = projectMembers project ++ [member]
          }
    "TASK" -> do
      task <- parseTask line
      if taskId task `elem` map taskId (projectTasks project)
        then Left ("ID de tarefa duplicado: " ++ show (taskId task))
        else Right project
          { projectTasks = projectTasks project ++ [task]
          }
    "PROJECT" ->
      Left ("Segundo PROJECT no mesmo bloco: " ++ line)
    _ ->
      Left ("Prefixo desconhecido: " ++ line)

recordPrefix :: String -> String
recordPrefix = takeWhile (/= '|')

isProjectLine :: String -> Bool
isProjectLine line = recordPrefix line == "PROJECT"

stateLines :: String -> [String]
stateLines raw =
  filter (not . all isSpace) (map stripTrailingCR (lines raw))

stripTrailingCR :: String -> String
stripTrailingCR line =
  case reverse line of
    '\r' : rest -> reverse rest
    _ -> line

-- Serialização (modelo -> texto) ----------------------------------------------

-- | Serializa a lista completa de projetos para texto
showProjects :: [Project] -> String
showProjects = intercalate "\n\n" . map showProject

-- | Serializa um projeto
showProject :: Project -> String
showProject project =
  unlines
    ( projectHeader project
        : map showMember (projectMembers project)
        ++ map showTask (projectTasks project)
    )

-- | Serializa uma tarefa
showTask :: Task -> String
showTask task =
  intercalate
    "|"
    [ "TASK"
    , show (taskId task)
    , taskTitle task
    , taskDescription task
    , Domain.showStatus (taskStatus task)
    , show (taskPriority task)
    , maybe "" show (taskAssignee task)
    , intercalate "," (map show (taskDependsOn task))
    ]

-- | Serializa um membro
showMember :: Member -> String
showMember member =
  intercalate "|" ["MEMBER", show (memberId member), memberName member]

projectHeader :: Project -> String
projectHeader project =
  intercalate
    "|"
    [ "PROJECT"
    , show (projectId project)
    , projectName project
    , projectDesc project
    ]