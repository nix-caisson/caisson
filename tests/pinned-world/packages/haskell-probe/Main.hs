import qualified Codec.Compression.Zlib as Zlib
import qualified Data.ByteString.Lazy.Char8 as L

main :: IO ()
main = L.putStrLn (Zlib.decompress (Zlib.compress (L.pack "probe")))
