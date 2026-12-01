# Download World Flora Online with taxastand's own loader (so it is read and
# formatted exactly as ts_load_ref(source = "wfo") does), and write it as a
# Parquet file for build-shards.R, plus its metadata for build-manifest.R.
#
# Usage: Rscript scripts/wfo-to-parquet.R <out.parquet> <meta.csv>
suppressMessages({library(taxastand); library(DBI); library(duckdb)})
args <- commandArgs(TRUE)
out <- args[1]; meta_out <- args[2]

ref <- ts_load_ref(source = "wfo", cache_dir = tempfile("wfo"))
src <- attr(ref, "ts_source")
ref <- as.data.frame(ref)
attr(ref, "ts_source") <- NULL

con <- dbConnect(duckdb())
duckdb_register(con, "ref", ref)
dbExecute(con, paste0(
  "COPY ref TO ", dbQuoteString(con, out), " (FORMAT parquet)"
))
dbDisconnect(con, shutdown = TRUE)

utils::write.csv(data.frame(
  provider = "wfo", title = src$name, license = src$license,
  upstream_version = src$version, source = src$url
), meta_out, row.names = FALSE)
cat("wfo", src$version, nrow(ref), "names\n")
