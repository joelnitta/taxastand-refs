# taxastand-refs

Genus-sorted copies of the [taxadb](https://docs.ropensci.org/taxadb/) Darwin Core
snapshots and of the [World Flora Online](https://wfoplantlist.org/) Plant List, for the in-browser name resolver on the
[taxastand](https://joelnitta.github.io/taxastand/) website.

The data are published as a Hugging Face dataset:
<https://huggingface.co/datasets/joelnitta/taxastand-refs>. This repo holds only the code
that builds them.

## Layout

`<provider>/<L>.parquet` holds every name whose genus (the first word of
`scientificName`) starts with letter `L` (`_` for anything else), plus the
accepted-name rows that those names' synonyms point to. The column
`shard_genus` gives the genus each row was kept for; files are sorted by it in
row groups of 2,000 rows, so a reader can fetch just the row groups for one genus
with HTTP range requests (about 1 MB for a GBIF genus). A taxonID can appear
under several `shard_genus` values; readers should drop rows that are identical apart from `shard_genus`.

`<provider>/<L>.genera.txt` lists the genera in each file, and
`<provider>/genera.txt.gz` lists all of them (for fuzzy matching of a genus
that is not in the source, as taxastand does), and `manifest.json` gives each provider's version, license and source.

Columns: `taxonID`, `scientificName`, `scientificNameAuthorship`, `taxonRank`,
`taxonomicStatus`, `acceptedNameUsageID`, `shard_genus`.

## Licenses

Each source keeps its own license (see `manifest.json`): ITIS and NCBI are public
domain, OTT and WFO are CC0, COL and GBIF are CC BY 4.0, FishBase and SeaLifeBase are
CC BY-NC 4.0. Cite the original source and, for the taxadb sources, taxadb (Norman, Chamberlain &
Boettiger 2020, <https://doi.org/10.1111/2041-210X.13440>).

## Building

```sh
Rscript scripts/build-shards.R itis dwc_itis_part_0.parquet out
Rscript scripts/build-manifest.R 2026 out
```

WFO is read with taxastand's own loader (`scripts/wfo-to-parquet.R`, which needs
taxastand installed) before sharding.

The `build` workflow checks weekly for a new taxadb snapshot or WFO version and, if there is one,
rebuilds every source and uploads it to Hugging Face (needs the `HF_TOKEN` secret).
