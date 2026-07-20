# Replication package: Environmental Enforcement and Abnormal Stock Returns

This repository reproduces the revised empirical results in Victor Rangel's paper, *Environmental Enforcement and Abnormal Stock Returns: Causal Evidence from Brazil* (*Fiscalização Ambiental e Retornos Acionários Anormais: Evidência Causal do Brasil*).

The package is intentionally small. It contains one self-contained R runner and two frozen analytical event stacks. No network collection is required.

## Run the replication

Install R 4.5 or later and the required packages:

```r
install.packages(c("arrow", "dplyr", "ggplot2", "readr", "sandwich", "stringr", "tidyr"))
```

`renv.lock` records the exact R 4.5.2 environment used for the verified release. Users who prefer an isolated environment may install `renv` and restore that lockfile before running the script:

```r
install.packages("renv")
renv::restore()
```

From the repository root, run:

```sh
Rscript run_replication.R
```

This executes the published specification with 9,999 event-level bootstrap replications and seed `20260430`. Results are written to `output/`.

Two validation modes are available:

```sh
Rscript run_replication.R --dry-run
Rscript run_replication.R --smoke --output=output-smoke
```

The dry run validates dependencies, schemas, and frozen row counts without writing anything. The smoke run executes the complete workflow with 199 bootstrap replications. Coefficients and event counts are checked against deterministic `[0,+5]` checkpoints in both modes; only bootstrap inference changes in smoke mode.

## Generated artifacts

The runner creates:

- `output/tables/att_car_current.csv`: ATT-CAR estimates for `[0,+1]`, `[0,+3]`, and `[0,+5]`;
- `output/tables/dynamic_current.csv`: daily event-time estimates;
- `output/tables/event_effects_current.csv.gz`: event-level contrasts underlying the summaries;
- `output/tables/tab_*.tex`: four LaTeX table bodies used by the revised manuscript;
- `output/figures/*.pdf`: the eight panels used in Figures 1 and 2;
- `output/qa/`: session information, run summary, and output manifest.

The PDF and TeX filenames match the revised manuscript inputs.

## Revised manuscript source

`manuscript/` contains the self-contained revised LaTeX project supplied with this release: `main.tex`, the bibliography, eight table fragments, eight figure panels, the journal logo, and the available class/bibliography-style files. The four estimation tables and eight event-study panels produced by `run_replication.R` match their manuscript counterparts.

To compile the article after installing a standard TeX distribution:

```sh
cd manuscript
latexmk -pdf -interaction=nonstopmode -halt-on-error main.tex
```

See `manuscript/TEMPLATE_PROVENANCE.md` for the provenance and any limitations of the recovered journal template files.

## Frozen analytical data

`data/analysis/official_event_stack.parquet` contains the IBAMA event stacks and `data/analysis/news_event_stack.parquet` contains the strict-news event stacks. They are derived analytical data, not raw source archives. See [`data/README.md`](data/README.md) for the data dictionary and provenance.

The news stack contains no article body, headline, URL, domain, RSS/XML payload, or copyrighted full text. Only the event date, treated firm, outlet-visibility class, analytical returns, controls, and identifiers needed for estimation remain.

## Revised current-vintage results

All values below are percentage points for `[0,+5]`.

| Comparison | Events | ATT-CAR | Bootstrap SE | Bootstrap p |
|---|---:|---:|---:|---:|
| Any IBAMA notice | 148 | 1.98 | 1.90 | 0.293 |
| Other material IBAMA notices | 132 | 3.29 | 2.04 | 0.101 |
| Significant-impact IBAMA notices | 16 | -8.88 | 3.64 | 0.0165 |
| Strict environmental news | 22 | -6.07 | 2.21 | 0.0069 |
| Major-outlet strict news | 15 | -6.60 | 3.06 | 0.0321 |
| Local/specialized strict news | 7 | -4.93 | 2.50 | 0.0449 |

The revised package uses the data vintage obtainable during reconstruction in July 2026. Compared with the accepted-paper vintage, 13 official events and two strict-news events lack complete current market support. No missing market observations were imputed. The revised estimates preserve the economic conclusion and are close to the accepted estimates, but they should not be represented as byte-for-byte regeneration of the lost original data files.

## Integrity

`SHA256SUMS` records the SHA-256 checksum of every release file other than the checksum and machine-generated manifest files themselves. `MANIFEST.json` also records file sizes and data categories.

On Linux or macOS:

```sh
sha256sum -c SHA256SUMS
```

On Windows PowerShell, compare each entry with `Get-FileHash -Algorithm SHA256`.

## License and citation

The replication code is distributed under the MIT License. The analytical data contain derived observations from third-party public sources and are governed by the qualifications in [`NOTICE.md`](NOTICE.md). Please cite the article once its final journal citation is available, as well as the original public data providers described in the notice.

Questions about the research package may be directed to Victor Rangel (`victorrsr@al.insper.edu.br`; ORCID `0000-0002-4520-2795`).
