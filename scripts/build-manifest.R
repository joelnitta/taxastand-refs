# Write out_dir/manifest.json describing the shards built by build-shards.R.
# Usage: Rscript scripts/build-manifest.R <taxadb_version> <out_dir> [meta.csv ...]
# Each meta.csv (such as the one wfo-to-parquet.R writes) describes a source that
# is not a taxadb snapshot, with the columns provider, title, license,
# upstream_version and source.
args <- commandArgs(TRUE)
version <- args[1]; out_dir <- args[2]; extra <- args[-(1:2)]
tdb <- utils::read.csv(
  paste0("https://data.source.coop/cboettig/taxadb/", version, "/manifest.csv"),
  stringsAsFactors = FALSE, na.strings = ""
)
tdb <- tdb[tdb$schema == "dwc", c("provider", "title", "license", "upstream_version", "source")]
for (f in extra) tdb <- rbind(tdb, utils::read.csv(f, stringsAsFactors = FALSE))
esc <- function(x) paste0('"', gsub('"', '\\\\"', gsub("\\\\", "\\\\\\\\", x)), '"')
# a provider is a folder of shards (skip others, such as an uploader's .cache)
providers <- sort(list.dirs(out_dir, full.names = FALSE, recursive = FALSE))
providers <- providers[vapply(providers, function(p) {
  length(list.files(file.path(out_dir, p), pattern = "\\.parquet$")) > 0
}, logical(1))]
entries <- vapply(providers, function(p) {
  m <- tdb[tdb$provider == p, ][1, ]
  pq <- list.files(file.path(out_dir, p), pattern = "\\.parquet$")
  letters_ <- sub("\\.parquet$", "", pq)
  bytes <- sum(file.size(file.path(out_dir, p, pq)))
  paste0(
    esc(p), ": {",
    '"title": ', esc(m$title), ", ",
    '"license": ', esc(m$license), ", ",
    '"upstream_version": ', esc(m$upstream_version), ", ",
    '"source": ', esc(m$source), ", ",
    '"bytes": ', format(bytes, scientific = FALSE), ", ",
    '"letters": [', paste(esc(letters_), collapse = ", "), "]}"
  )
}, "")
json <- paste0(
  '{"taxadb_version": ', esc(version), ", ",
  '"built": ', esc(format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")), ", ",
  '"providers": {\n  ', paste(entries, collapse = ",\n  "), "\n}}\n"
)
writeLines(json, file.path(out_dir, "manifest.json"))
