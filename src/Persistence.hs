{-|
Module      : Persistence
Description : Persistência do estado da aplicação em ficheiros

Responsável por:
- Leitura do estado a partir de ficheiro no arranque
- Escrita do estado em ficheiro após alterações
- Uso de 'Either' para tratamento explícito de erros de IO

A camada de persistência usa 'Parsing' para converter entre
texto e modelo, mantendo o IO isolado do núcleo funcional.
-}
module Persistence
  ( -- * Ficheiro de estado principal
    defaultStateFile
  , stateFileExists
  , loadState
  , loadStateFrom
  , saveState
  , saveStateTo
    -- * Utilitários
  , ensureDataDir
  ) where

import Model
import qualified Parsing
import Control.Exception (evaluate)
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.IO.Error (tryIOError)

-- | Caminho padrão do ficheiro de estado
defaultStateFile :: FilePath
defaultStateFile = "data/state.txt"

-- | Verifica se o ficheiro de estado padrão existe
stateFileExists :: IO Bool
stateFileExists = doesFileExist defaultStateFile

-- | Carrega a lista de projetos a partir do ficheiro padrão
loadState :: IO (Either String [Project])
loadState = loadStateFrom defaultStateFile

-- | Carrega a lista de projetos a partir de um ficheiro indicado
loadStateFrom :: FilePath -> IO (Either String [Project])
loadStateFrom path = do
  exists <- doesFileExist path
  if not exists
    then return (Left ("Ficheiro inexistente: " ++ path))
    else do
      readResult <- tryIOError (readFile path >>= forceRead)
      return (case readResult of
        Left err -> Left ("Erro ao ler " ++ path ++ ": " ++ show err)
        Right raw -> parseState path raw)
  where
    parseState file raw =
      case Parsing.parseProjects raw of
        Left err -> Left ("Erro de parsing em " ++ file ++ ": " ++ err)
        Right projects -> Right projects

forceRead :: String -> IO String
forceRead raw = do
  _ <- evaluate (length raw)
  return raw

-- | Guarda o estado da aplicação no ficheiro padrão
saveState :: [Project] -> IO (Either String ())
saveState projects = do
  ensureDataDir
  saveStateTo defaultStateFile projects

-- | Guarda a lista de projetos num ficheiro indicado
saveStateTo :: FilePath -> [Project] -> IO (Either String ())
saveStateTo path projects = do
  writeResult <- tryIOError (writeFile path (Parsing.showProjects projects))
  return (case writeResult of
    Left err -> Left ("Erro ao escrever " ++ path ++ ": " ++ show err)
    Right () -> Right ())

-- | Garante que o diretório de dados existe
ensureDataDir :: IO ()
ensureDataDir = createDirectoryIfMissing True "data"