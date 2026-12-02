# Re-pack one taxadb Darwin Core Parquet file into genus-sorted shards that a
# browser can read with HTTP range requests.
#
# Usage: Rscript scripts/build-shards.R <provider> <input.parquet> <out_dir>
#
# Shards are keyed by the first word of scientificName, NOT the `genus` column:
# for synonyms taxadb fills `genus` from the accepted name, but taxastand
# matches on the genus in the name itself. Non-letters at either end of that
# word are dropped (hybrid signs, and the quotes NCBI puts around invalid names).
#
# For each first letter L of that genus, out_dir/<provider>/<L>.parquet holds, for
# every genus G starting with L, G's rows plus the accepted-name rows its
# synonyms point to (these may be in other genera). `shard_genus` says which
# genus G a row was kept for; rows are sorted by it, so the row-group
# min/max statistics let a reader fetch only the row groups for G. Rows
# can occur under several shard_genus values; readers drop rows that are
# identical apart from shard_genus.
suppressMessages({library(DBI); library(duckdb)})
args <- commandArgs(TRUE)
provider <- args[1]; input <- args[2]; out_dir <- args[3]

# Only what matching and resolving need: this keeps the shards small enough to
# host (higher ranks and parent IDs are dropped).
keep <- c(
  "taxonID", "scientificName", "scientificNameAuthorship", "taxonRank",
  "taxonomicStatus", "acceptedNameUsageID"
)
con <- dbConnect(duckdb())
dbExecute(con, "SET memory_limit = '4GB'")
q <- function(x) as.character(dbQuoteIdentifier(con, x))
src <- paste0("read_parquet(", dbQuoteString(con, input), ")")
have <- dbGetQuery(con, paste("DESCRIBE SELECT * FROM", src))$column_name
sel <- toString(vapply(intersect(keep, have), q, ""))

dbExecute(con, paste0(
  "CREATE TEMP TABLE base AS SELECT ", sel, ", coalesce(regexp_replace(split_part(trim(replace(scientificName, '× ', '×')), ' ', 1), '^[^[:alpha:]]+|[^[:alpha:]]+$', '', 'g'), '') AS g FROM ", src,
  # NCBI name classes that are not scientific names: "authority" repeats each
  # name with its author in scientificName (the accepted and synonym rows already
  # carry the author in scientificNameAuthorship, so it only duplicates results);
  # the rest are common names, acronyms, BLAST names, type material, etc.
  # Keep this list the same as .ts_ncbi_drop_status in taxastand (R/ts_sources.R),
  # which ts_load_ref(source = "ncbi") removes, so the page and R agree.
  " WHERE coalesce(taxonomicStatus, '') NOT IN ('authority', 'type material', ",
  "'includes', 'in-part', 'common name', 'genbank common name', 'acronym', ",
  "'blast name')"
))
dbExecute(con, "
CREATE TEMP TABLE shard AS
  SELECT *, g AS shard_genus FROM base
  UNION ALL
  SELECT t.*, s.g AS shard_genus
  FROM base s JOIN base t ON s.acceptedNameUsageID = t.taxonID
  WHERE s.taxonID IS DISTINCT FROM t.taxonID AND t.g <> s.g")
dbExecute(con, "ALTER TABLE shard DROP COLUMN g")
dbExecute(con, "
CREATE TEMP TABLE shard2 AS
  WITH d AS (
    -- whole-row DISTINCT: some sources (ITIS) give one taxonID several rows
    -- with different accepted names, and all of them must be kept
    SELECT DISTINCT * FROM shard
      WHERE taxonID IS NOT NULL
    UNION ALL
    -- some sources (FishBase, SeaLifeBase) give synonyms no taxonID; keep
    -- them all (ts_format_ref() handles a missing taxonID)
    SELECT * FROM shard WHERE taxonID IS NULL
  )
  SELECT *,
    CASE WHEN regexp_matches(upper(left(shard_genus, 1)), '^[A-Z]$')
         THEN upper(left(shard_genus, 1)) ELSE '_' END AS letter
  FROM d")

dir.create(file.path(out_dir, provider), recursive = TRUE, showWarnings = FALSE)
letters_used <- dbGetQuery(con, "SELECT DISTINCT letter FROM shard2 ORDER BY 1")$letter
for (l in letters_used) {
  f <- file.path(out_dir, provider, paste0(l, ".parquet"))
  dbExecute(con, paste0(
    "COPY (SELECT * EXCLUDE (letter) FROM shard2 WHERE letter = '", l, "' ",
    "ORDER BY shard_genus, scientificName) TO ", dbQuoteString(con, f),
    " (FORMAT parquet, COMPRESSION snappy, ROW_GROUP_SIZE 2000)"
  ))
  g <- dbGetQuery(con, paste0(
    "SELECT DISTINCT shard_genus FROM shard2 WHERE letter = '", l,
    "' AND shard_genus <> '' ORDER BY 1"
  ))$shard_genus
  writeLines(g, file.path(out_dir, provider, paste0(l, ".genera.txt")), useBytes = TRUE)
}
# All genera in one gzipped file, for fuzzy genus matching across letters (a
# reader fetches it only when a query genus is not in the source)
all_genera <- dbGetQuery(con,
  "SELECT DISTINCT shard_genus FROM shard2 WHERE shard_genus <> '' ORDER BY 1"
)$shard_genus
gz <- gzfile(file.path(out_dir, provider, "genera.txt.gz"), "w")
writeLines(all_genera, gz, useBytes = TRUE)
close(gz)
cat(provider, ": ", length(letters_used), " files, ",
    dbGetQuery(con, "SELECT count(*) n FROM shard2")$n, " rows\n", sep = "")
dbDisconnect(con, shutdown = TRUE)
