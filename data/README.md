# Frozen analytical data

The two Parquet files in `analysis/` are the minimum final data needed to run the revised estimators. They are derived event-stack panels rather than raw downloads.

| File | Rows | Role |
|---|---:|---|
| `official_event_stack.parquet` | 104,190 | IBAMA official-enforcement event stacks |
| `news_event_stack.parquet` | 16,048 | Curated strict environmental-news event stacks |

Each row is one firm-trading-day observation within one local event stack. A stack contains one treated firm and contemporaneous candidate controls over trading days `[-5,+5]`, with `-1` as the base.

## Core variables

| Variable | Definition |
|---|---|
| `sample` | `official` or `news` |
| `stack_id` | Event-level analytical identifier |
| `event_date` | Frozen calendar event date |
| `anchor_date` | First supported own-ticker trading date on or after the event |
| `anchor_lag_days` | Calendar-day difference between event and anchor |
| `date` | Trading date of the row |
| `event_time` | Trading days relative to the anchor |
| `firm_id`, `cnpj_root`, `ticker` | Firm/security identifiers |
| `tcc_sector` | Sector classification used to exclude financial controls |
| `treated_event` | One for the treated firm in its event stack; zero for controls |
| `control_group` | Frozen control-group rule label |
| `ar_mkt_adj_w` | Daily market-adjusted log return used in estimation; the legacy suffix is retained although the main outcome is not winsorized |
| `size_l1` | Lagged log assets, derived from CVM DFP statements |
| `roa_l1` | Lagged return on assets, derived from CVM DFP statements |
| `leverage_l1` | Lagged leverage, derived from CVM DFP statements |
| `accounting_year` | Fiscal year underlying the lagged controls |
| `price_source` | Market-data vintage/source label |
| `impact_label` | Official event's significant-impact grouping (official stack only) |
| `severity_label`, `severity_rank` | Official event's rank-based severity grouping (official stack only) |
| `salience_label` | Frozen outlet-visibility grouping (news stack only) |

## Provenance and exclusions

- Enforcement-event information derives from public IBAMA administrative records and the frozen event appendix used in the accepted manuscript.
- Accounting controls derive from public CVM DFP financial statements and are measured before treatment.
- Market-adjusted returns derive from historical security and Ibovespa observations obtained from Yahoo Finance snapshots, with official B3 COTAHIST checks used during reconstruction. Raw prices are not redistributed here.
- News dates and visibility labels derive from the manually curated event roster. Article bodies, headlines, URLs, domains, query results, and RSS/XML files are deliberately excluded.
- The event stacks were frozen on 2026-07-19. Missing historical support was not imputed.

These files are suitable for reproducing the paper's revised estimates, not for reconstructing the underlying source databases or republishing third-party content.
