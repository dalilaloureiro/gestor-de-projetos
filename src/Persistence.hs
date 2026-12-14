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
-- Este é o único módulo da biblioteca que mexe no disco.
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

-- Precisamos do tipo Project.
import Model
-- O Parsing converte entre texto e modelo.
import qualified Parsing
-- Funções para criar pastas e ver se um ficheiro existe.
import System.Directory (createDirectoryIfMissing, doesFileExist)
-- tryIOError apanha erros de IO e devolve-os num Either.
import System.IO.Error (tryIOError)

-- | Caminho padrão do ficheiro de estado
defaultStateFile :: FilePath
-- Caminho relativo: depende da pasta de onde o programa é executado.
defaultStateFile = "data/state.txt"

-- | Verifica se o ficheiro de estado padrão existe
stateFileExists :: IO Bool
-- Só responde se o ficheiro está lá ou não.
stateFileExists = doesFileExist defaultStateFile

-- | Carrega a lista de projetos a partir do ficheiro padrão
loadState :: IO (Either String [Project])
-- Atalho para ler o ficheiro habitual.
loadState = loadStateFrom defaultStateFile

-- | Carrega a lista de projetos a partir de um ficheiro indicado
loadStateFrom :: FilePath -> IO (Either String [Project])
-- Sintaxe: "IO a" é uma ação que, quando executada, produz um "a". No "do"
-- de IO, "x <- acao" executa a ação e guarda o resultado.
loadStateFrom path = do
  -- Antes de tudo, confirmar que o ficheiro existe.
  exists <- doesFileExist path
  -- Se não existir, devolve um erro claro em vez de rebentar.
  if not exists
    -- Sintaxe: "pure v" transforma um valor normal numa ação IO que o devolve.
    -- O "else do" abre um novo bloco de passos.
    then pure (Left ("Ficheiro inexistente: " ++ path))
    -- Existe, vamos tentar ler.
    else do
      -- O tryIOError evita que um erro na abertura deite o programa abaixo.
      -- (Atenção: o readFile é preguiçoso, por isso um erro a meio da leitura
      -- já não seria apanhado aqui.)
      readResult <- tryIOError (readFile path)
      -- Dois desfechos possíveis:
      -- Sintaxe: os parênteses em "pure (case ... )" fazem do case inteiro o
      -- argumento do pure.
      pure (case readResult of
        -- não se conseguiu ler;
        Left err -> Left ("Erro ao ler " ++ path ++ ": " ++ show err)
        -- leu-se o texto, falta interpretá-lo.
        Right raw -> parseState path raw)
  where
    -- Função auxiliar que acrescenta o nome do ficheiro à mensagem de erro.
    parseState file raw =
      case Parsing.parseProjects raw of
        -- Conteúdo mal formado.
        Left err -> Left ("Erro de parsing em " ++ file ++ ": " ++ err)
        -- Correu tudo bem.
        Right projects -> Right projects

-- | Guarda o estado da aplicação no ficheiro padrão
saveState :: [Project] -> IO (Either String ())
saveState projects = do
  -- Cria a pasta "data" se ainda não existir.
  ensureDataDir
  -- E só depois grava.
  saveStateTo defaultStateFile projects

-- | Guarda a lista de projetos num ficheiro indicado
saveStateTo :: FilePath -> [Project] -> IO (Either String ())
saveStateTo path projects = do
  -- Converte os projetos em texto e escreve, substituindo o que lá estava.
  writeResult <- tryIOError (writeFile path (Parsing.showProjects projects))
  -- Traduz o resultado para uma mensagem que se perceba.
  -- Sintaxe: "()" é o valor vazio, parecido com o "void" de outras linguagens.
  pure (case writeResult of
    -- Falhou a escrita (permissões, pasta inexistente, etc.).
    Left err -> Left ("Erro ao escrever " ++ path ++ ": " ++ show err)
    -- Gravado com sucesso; "()" quer dizer que não há nada para devolver.
    Right () -> Right ())

-- | Garante que o diretório de dados existe
ensureDataDir :: IO ()
-- O True indica para criar também as pastas acima, se faltarem.
ensureDataDir = createDirectoryIfMissing True "data"