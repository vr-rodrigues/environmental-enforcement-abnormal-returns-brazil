#!/usr/bin/env Rscript

# Replication runner for "Environmental Enforcement and Abnormal Stock Returns"
# Victor Rangel, 2026. The code license is in LICENSE; data notices are in NOTICE.md.

required_packages <- c("arrow", "dplyr", "ggplot2", "readr", "sandwich", "stringr", "tidyr")
missing_packages <- required_packages[
  !vapply(required_packages, requireNamespace, logical(1), quietly = TRUE)
]
if (length(missing_packages)) {
  stop(
    "Missing R packages: ", paste(missing_packages, collapse = ", "),
    ". Install them with install.packages(c(",
    paste(sprintf("'%s'", missing_packages), collapse = ", "), ")).",
    call. = FALSE
  )
}

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(ggplot2)
  library(readr)
  library(sandwich)
  library(stringr)
  library(tidyr)
})

all_args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", all_args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1]]) else "run_replication.R"
package_root <- normalizePath(dirname(script_path), winslash = "/", mustWork = TRUE)
args <- commandArgs(trailingOnly = TRUE)

dry_run <- "--dry-run" %in% args
smoke_run <- "--smoke" %in% args
unknown <- args[!args %in% c("--dry-run", "--smoke") & !startsWith(args, "--output=")]
if (length(unknown)) stop("Unknown argument(s): ", paste(unknown, collapse = ", "), call. = FALSE)

output_arg <- grep("^--output=", args, value = TRUE)
if (length(output_arg) > 1L) stop("Use --output only once.", call. = FALSE)
output_arg <- if (length(output_arg)) sub("^--output=", "", output_arg[[1]]) else
  if (smoke_run) "output-smoke" else "output"
output_root <- if (grepl("^([A-Za-z]:|/)", output_arg)) output_arg else file.path(package_root, output_arg)
output_root <- normalizePath(output_root, winslash = "/", mustWork = FALSE)
data_root <- normalizePath(file.path(package_root, "data"), winslash = "/", mustWork = TRUE)
if (identical(output_root, package_root) || startsWith(output_root, paste0(data_root, "/"))) {
  stop("Refusing to write output over the package root or frozen data.", call. = FALSE)
}

input_paths <- c(
  official = file.path(package_root, "data", "analysis", "official_event_stack.parquet"),
  news = file.path(package_root, "data", "analysis", "news_event_stack.parquet")
)
missing_inputs <- input_paths[!file.exists(input_paths)]
if (length(missing_inputs)) stop("Missing frozen input(s): ", paste(missing_inputs, collapse = ", "))

official_stack <- read_parquet(input_paths[["official"]])
news_stack <- read_parquet(input_paths[["news"]])
common_columns <- c(
  "stack_id", "event_date", "event_time", "firm_id", "ticker", "tcc_sector",
  "treated_event", "ar_mkt_adj_w", "size_l1", "roa_l1", "leverage_l1"
)
specific_columns <- list(
  official = c("impact_label", "severity_label"),
  news = "salience_label"
)
for (nm in names(input_paths)) {
  dat <- if (nm == "official") official_stack else news_stack
  absent <- setdiff(c(common_columns, specific_columns[[nm]]), names(dat))
  if (length(absent)) stop(nm, " stack lacks required columns: ", paste(absent, collapse = ", "))
}
expected_rows <- c(official = 104190L, news = 16048L)
actual_rows <- c(official = nrow(official_stack), news = nrow(news_stack))
if (!identical(unname(actual_rows), unname(expected_rows))) {
  stop(
    "Frozen input row-count check failed. Expected ", paste(expected_rows, collapse = "/"),
    "; found ", paste(actual_rows, collapse = "/"), "."
  )
}

cat("Frozen analytical bases validated.\n")
cat(sprintf("  official stack: %s rows\n", format(actual_rows[["official"]], big.mark = ",")))
cat(sprintf("  news stack:     %s rows\n", format(actual_rows[["news"]], big.mark = ",")))
cat("  article text, headlines, URLs, domains, and RSS/XML files: not included\n")
if (dry_run) {
  cat("Dry run passed; no output was written.\n")
  quit(save = "no", status = 0L)
}

table_root <- file.path(output_root, "tables")
figure_root <- file.path(output_root, "figures")
qa_root <- file.path(output_root, "qa")
dir.create(table_root, recursive = TRUE, showWarnings = FALSE)
dir.create(figure_root, recursive = TRUE, showWarnings = FALSE)
dir.create(qa_root, recursive = TRUE, showWarnings = FALSE)

event_left <- -5L
event_right <- 5L
base_event_time <- -1L
bootstrap_replications <- if (smoke_run) 199L else 9999L
bootstrap_seed <- 20260430L
windows <- tibble::tribble(
  ~window, ~window_left, ~window_right,
  "[0,+1]", 0L, 1L,
  "[0,+3]", 0L, 3L,
  "[0,+5]", 0L, 5L
)

num_or_median <- function(x) {
  x <- as.numeric(x)
  med <- median(x, na.rm = TRUE)
  if (is.nan(med)) med <- 0
  x[is.na(x)] <- med
  x
}

prepare_stack <- function(stacked) {
  out <- stacked %>%
    mutate(
      event_time = as.integer(event_time),
      firm_id = as.character(firm_id),
      stack_id = as.character(stack_id),
      treated_event = as.integer(treated_event),
      tcc_sector = ifelse(is.na(tcc_sector) | tcc_sector == "", "Unclassified", as.character(tcc_sector)),
      ar_mkt_adj_w = as.numeric(ar_mkt_adj_w)
    ) %>%
    filter(
      !is.na(ar_mkt_adj_w), !is.na(firm_id), !is.na(stack_id),
      between(event_time, event_left, event_right),
      !(treated_event == 0 & tcc_sector == "Financeiro e Outros")
    )
  controls <- intersect(c("size_l1", "roa_l1", "leverage_l1"), names(out))
  for (col in controls) out[[col]] <- num_or_median(out[[col]])
  list(data = out, controls = controls)
}

counterfactual_delta <- function(ct, treated_base, covariates = character()) {
  ct <- ct %>% mutate(delta = ar_mkt_adj_w - base_ar)
  fallback <- mean(ct$delta, na.rm = TRUE)
  if (length(covariates) == 0L || nrow(ct) <= 2L) return(fallback)
  usable <- covariates[
    covariates %in% names(ct) &
      covariates %in% names(treated_base) &
      vapply(covariates, function(z) sd(ct[[z]], na.rm = TRUE) > 0, logical(1)) &
      vapply(covariates, function(z) is.finite(treated_base[[z]][1]), logical(1))
  ]
  if (length(usable) == 0L || nrow(ct) <= length(usable) + 2L) return(fallback)
  fit <- tryCatch(lm(reformulate(usable, response = "delta"), data = ct), error = function(e) NULL)
  if (is.null(fit)) return(fallback)
  pred <- tryCatch(
    as.numeric(predict(fit, newdata = treated_base[1, , drop = FALSE]))[1],
    error = function(e) NA_real_
  )
  ifelse(is.finite(pred), pred, fallback)
}

cluster_mean <- function(df, value_col, cluster_col = "firm_id") {
  df <- df %>% filter(!is.na(.data[[value_col]]), !is.na(.data[[cluster_col]]))
  n <- nrow(df)
  n_clusters <- n_distinct(df[[cluster_col]])
  out <- tibble(coef = mean(df[[value_col]], na.rm = TRUE), n = n, n_clusters = n_clusters)
  if (n > 1L && n_clusters > 1L) {
    fit <- lm(df[[value_col]] ~ 1)
    vc <- sandwich::vcovCL(fit, cluster = df[[cluster_col]])
    se <- sqrt(diag(vc))[1]
    t_stat <- coef(fit)[1] / se
    out$se_cluster <- se
    out$t_cluster <- t_stat
    out$p_value <- 2 * pnorm(-abs(t_stat))
  } else {
    out$se_cluster <- NA_real_
    out$t_cluster <- NA_real_
    out$p_value <- NA_real_
  }
  out
}

event_bootstrap <- function(x, b = bootstrap_replications, seed = bootstrap_seed) {
  x <- as.numeric(x)
  x <- x[is.finite(x)]
  n <- length(x)
  if (n <= 1L) {
    return(tibble(
      boot_se = NA_real_, boot_p = NA_real_,
      boot_ci_low = NA_real_, boot_ci_high = NA_real_
    ))
  }
  obs <- mean(x)
  set.seed(seed + n)
  boot <- replicate(b, mean(sample(x, size = n, replace = TRUE)))
  centered <- boot - obs
  tibble(
    boot_se = sd(boot, na.rm = TRUE),
    boot_p = mean(abs(centered) >= abs(obs)),
    boot_ci_low = as.numeric(quantile(boot, 0.025, na.rm = TRUE)),
    boot_ci_high = as.numeric(quantile(boot, 0.975, na.rm = TRUE))
  )
}

estimate_event_effects <- function(stacked, sample_key, sample_label) {
  prep <- prepare_stack(stacked)
  md <- prep$data
  covariates <- prep$controls
  effects <- list()

  for (sid in unique(md$stack_id)) {
    st <- md %>% filter(stack_id == sid)
    treated <- st %>% filter(treated_event == 1)
    controls <- st %>% filter(treated_event == 0)
    if (nrow(treated) == 0L || nrow(controls) == 0L) next
    base_treated <- treated %>% filter(event_time == base_event_time) %>% slice(1)
    base_controls <- controls %>%
      filter(event_time == base_event_time) %>%
      select(firm_id, base_ar = ar_mkt_adj_w, all_of(covariates))
    if (nrow(base_treated) == 0L || nrow(base_controls) == 0L) next

    for (tt in setdiff(event_left:event_right, base_event_time)) {
      tr <- treated %>% filter(event_time == tt) %>% slice(1)
      ct <- controls %>%
        filter(event_time == tt) %>%
        select(firm_id, ar_mkt_adj_w) %>%
        inner_join(base_controls, by = "firm_id")
      if (nrow(tr) == 0L || nrow(ct) == 0L) next
      effect <- (tr$ar_mkt_adj_w[1] - base_treated$ar_mkt_adj_w[1]) -
        counterfactual_delta(ct, base_treated, covariates)
      effects[[length(effects) + 1L]] <- tibble(
        sample_key = sample_key,
        sample = sample_label,
        estimator = "dCdH nonabsorbing with covariates",
        control_mode = "with covariates",
        effect_group = "main",
        effect_label = sample_label,
        stack_id = sid,
        firm_id = as.character(tr$firm_id[1]),
        ticker = as.character(tr$ticker[1]),
        event_date = as.Date(tr$event_date[1]),
        event_time = tt,
        event_effect = effect,
        n_control_firms = n_distinct(ct$firm_id)
      )
    }
  }
  bind_rows(effects)
}

split_effects <- function(effects, stacked, new_sample_key, sample_label, group_col) {
  mapping <- stacked %>%
    filter(treated_event == 1, !is.na(.data[[group_col]])) %>%
    transmute(stack_id = as.character(stack_id), effect_group = as.character(.data[[group_col]])) %>%
    distinct(stack_id, .keep_all = TRUE)
  effects %>%
    select(-sample_key, -sample, -effect_group, -effect_label) %>%
    inner_join(mapping, by = "stack_id") %>%
    mutate(
      sample_key = new_sample_key,
      sample = sample_label,
      effect_label = effect_group,
      .before = estimator
    )
}

summarize_effects <- function(effects) {
  group_cols <- c(
    "sample_key", "sample", "estimator", "control_mode",
    "effect_group", "effect_label", "event_time"
  )
  dynamic_cluster <- effects %>%
    group_by(across(all_of(group_cols))) %>%
    group_modify(~ cluster_mean(.x, "event_effect", "firm_id")) %>%
    ungroup()
  dynamic_boot <- effects %>%
    group_by(across(all_of(group_cols))) %>%
    group_modify(~ event_bootstrap(.x$event_effect)) %>%
    ungroup()
  dynamic <- dynamic_cluster %>%
    left_join(dynamic_boot, by = group_cols) %>%
    mutate(
      base_event_time = base_event_time,
      coef_pp = coef * 100,
      se_pp = se_cluster * 100,
      boot_se_pp = boot_se * 100,
      boot_ci_low_pp = boot_ci_low * 100,
      boot_ci_high_pp = boot_ci_high * 100
    ) %>%
    group_by(sample_key, effect_group) %>%
    mutate(
      p_fdr_bh = p.adjust(p_value, method = "BH"),
      p_boot_fdr_bh = p.adjust(boot_p, method = "BH")
    ) %>%
    ungroup() %>%
    rename(p_bootstrap = boot_p)

  rows <- list()
  for (i in seq_len(nrow(windows))) {
    w <- windows[i, ]
    times <- seq(w$window_left, w$window_right)
    grouped <- effects %>%
      filter(event_time %in% times) %>%
      group_by(
        sample_key, sample, estimator, control_mode,
        effect_group, effect_label, stack_id, firm_id
      ) %>%
      summarise(car_effect = sum(event_effect), n_terms = n_distinct(event_time), .groups = "drop") %>%
      filter(n_terms == length(times))
    if (nrow(grouped) == 0L) next
    keys <- grouped %>% distinct(sample_key, sample, estimator, control_mode, effect_group, effect_label)
    for (j in seq_len(nrow(keys))) {
      key <- keys[j, ]
      tmp <- grouped %>% filter(sample_key == key$sample_key, effect_group == key$effect_group)
      cm <- cluster_mean(tmp, "car_effect", "firm_id")
      boot <- event_bootstrap(tmp$car_effect)
      rows[[length(rows) + 1L]] <- tibble(
        sample_key = key$sample_key,
        sample = key$sample,
        estimator = key$estimator,
        control_mode = key$control_mode,
        effect_group = key$effect_group,
        effect_label = key$effect_label,
        window = w$window,
        window_left = w$window_left,
        window_right = w$window_right,
        estimand = "ATT-CAR",
        n_events = n_distinct(tmp$stack_id),
        n_clusters = cm$n_clusters,
        coef = cm$coef,
        se_cluster = cm$se_cluster,
        t_cluster = cm$t_cluster,
        p_value = cm$p_value,
        boot_se = boot$boot_se,
        p_bootstrap = boot$boot_p,
        boot_ci_low = boot$boot_ci_low,
        boot_ci_high = boot$boot_ci_high
      )
    }
  }
  att <- bind_rows(rows) %>%
    mutate(
      coef_pp = coef * 100,
      se_pp = se_cluster * 100,
      boot_se_pp = boot_se * 100,
      boot_ci_low_pp = boot_ci_low * 100,
      boot_ci_high_pp = boot_ci_high * 100
    ) %>%
    group_by(sample_key, effect_group) %>%
    mutate(
      p_fdr_bh = p.adjust(p_value, method = "BH"),
      p_boot_fdr_bh = p.adjust(p_bootstrap, method = "BH")
    ) %>%
    ungroup()
  list(dynamic = dynamic, att = att)
}

complete_event_ids <- function(effects, times) {
  effects %>%
    filter(event_time %in% times) %>%
    group_by(stack_id, firm_id) %>%
    summarise(n_terms = n_distinct(event_time), .groups = "drop") %>%
    filter(n_terms == length(times)) %>%
    select(stack_id, firm_id)
}

plot_data_from_effects <- function(effects, cumulative = FALSE) {
  groups <- effects %>% distinct(effect_group, effect_label)
  rows <- list()
  for (i in seq_len(nrow(groups))) {
    grp <- groups$effect_group[i]
    label <- groups$effect_label[i]
    ge <- effects %>% filter(effect_group == grp)
    pre_ids <- complete_event_ids(ge, seq(event_left, -2L))
    post_ids <- complete_event_ids(ge, seq(0L, event_right))
    for (tt in seq(event_left, event_right)) {
      if (tt == base_event_time) {
        rows[[length(rows) + 1L]] <- tibble(
          effect_group = grp, series = label, event_time = tt,
          coef_pp = 0, boot_ci_low_pp = 0, boot_ci_high_pp = 0,
          n_events = nrow(if (tt < base_event_time) pre_ids else post_ids), is_ref = TRUE
        )
        next
      }
      ids <- if (tt < base_event_time) pre_ids else post_ids
      times <- if (!cumulative) tt else if (tt < base_event_time) seq(tt, -2L) else seq(0L, tt)
      tmp <- ge %>%
        semi_join(ids, by = c("stack_id", "firm_id")) %>%
        filter(event_time %in% times) %>%
        group_by(stack_id, firm_id) %>%
        summarise(value = sum(event_effect), n_terms = n_distinct(event_time), .groups = "drop") %>%
        filter(n_terms == length(times))
      if (nrow(tmp) == 0L) next
      boot <- event_bootstrap(tmp$value)
      rows[[length(rows) + 1L]] <- tibble(
        effect_group = grp, series = label, event_time = tt,
        coef_pp = mean(tmp$value) * 100,
        boot_ci_low_pp = boot$boot_ci_low * 100,
        boot_ci_high_pp = boot$boot_ci_high * 100,
        n_events = nrow(tmp), is_ref = FALSE
      )
    }
  }
  bind_rows(rows)
}

save_effect_plot <- function(data, path, y_label, connect = FALSE) {
  data <- data %>%
    mutate(series = recode(
      as.character(series),
      "Local/specialized outlet coverage" = "Local/specialized outlet",
      "Major-outlet coverage" = "Major outlet"
    ))
  labels <- unique(data$series)
  data <- data %>% mutate(series = factor(series, levels = labels))
  palette <- setNames(c("#1F4E79", "#B65D26", "#5B7F3A", "#7A5195")[seq_along(labels)], labels)
  pos <- if (length(labels) > 1L) position_dodge(width = 0.28) else position_identity()
  p <- ggplot(data, aes(x = event_time, y = coef_pp, color = series, group = series)) +
    geom_hline(yintercept = 0, color = "grey55", linewidth = 0.35) +
    geom_vline(xintercept = -0.5, color = "grey70", linetype = "dotted", linewidth = 0.35)
  if (connect) p <- p + geom_line(linewidth = 0.4, alpha = 0.75, position = pos)
  p <- p +
    geom_errorbar(
      data = data %>% filter(!is_ref),
      aes(ymin = boot_ci_low_pp, ymax = boot_ci_high_pp),
      width = 0.08, linewidth = 0.55, position = pos
    ) +
    geom_point(data = data %>% filter(!is_ref), size = 2.4, position = pos) +
    geom_point(data = data %>% filter(is_ref), size = 2.4, shape = 21, fill = "white", position = pos) +
    scale_color_manual(values = palette, drop = FALSE) +
    scale_x_continuous(breaks = c(-5, -3, -1, 0, 1, 3, 5)) +
    labs(x = "Trading days relative to event", y = y_label, color = NULL) +
    theme_classic(base_size = 11.5) +
    theme(
      legend.position = if (length(labels) > 1L) "bottom" else "none",
      legend.text = element_text(size = 9.5),
      axis.text = element_text(size = 9.5),
      plot.margin = margin(4, 5, 3, 4, unit = "pt")
    )
  device <- if (capabilities("cairo")) cairo_pdf else "pdf"
  ggsave(path, p, width = 4.25, height = 2.85, device = device)
}

stars <- function(p) {
  ifelse(is.na(p), "", ifelse(p < 0.01, "***", ifelse(p < 0.05, "**", ifelse(p < 0.10, "*", ""))))
}
fmt <- function(x, digits = 2L) ifelse(is.na(x), "", formatC(x, format = "f", digits = digits))

write_att_tex <- function(data, path, note, include_events = TRUE, first_header = "Comparison") {
  label_order <- c(
    "Official IBAMA notice", "Below-median severity", "Above-median severity",
    "Other material notices", "Significant impact", "Strict environmental news",
    "Local/specialized outlet coverage", "Major-outlet coverage"
  )
  data <- data %>%
    mutate(
      label_order = match(effect_label, label_order),
      display_label = paste0(
        recode(effect_label, "Official IBAMA notice" = "Any IBAMA notice"),
        " vs Control Group"
      ),
      att_cell = paste0(
        "\\begin{tabular}[t]{@{}r@{}}", fmt(coef_pp), stars(p_bootstrap),
        "\\\\(", fmt(boot_se_pp), ")\\end{tabular}"
      )
    ) %>%
    arrange(label_order, factor(window, levels = windows$window))
  rows <- if (include_events) {
    paste0(
      data$display_label, " & ", data$window, " & ", data$att_cell, " & ",
      fmt(data$p_boot_fdr_bh, 3), " & ", data$n_events, " \\\\"
    )
  } else {
    paste0(
      data$display_label, " & ", data$window, " & ", data$att_cell, " & ",
      fmt(data$p_boot_fdr_bh, 3), " \\\\"
    )
  }
  column_spec <- if (include_events) "@{}llcrr@{}" else "@{}llcr@{}"
  header <- paste0(
    first_header, " & Window & ATT-CAR & FDR",
    if (include_events) " & Events" else "", " \\\\"
  )
  lines <- c(
    "\\begin{threeparttable}",
    "\\footnotesize",
    "\\setlength{\\tabcolsep}{3pt}",
    paste0("\\begin{tabular}{", column_spec, "}"),
    "\\toprule",
    header,
    "\\midrule",
    rows,
    "\\bottomrule",
    "\\end{tabular}",
    paste0("\\tabnotes{\\textit{Notes:} ", note, "}"),
    "\\end{threeparttable}"
  )
  writeLines(lines, path, useBytes = TRUE)
}

started <- Sys.time()
cat(sprintf("Running covariate-adjusted event DiD with %s bootstrap replications...\n", bootstrap_replications))

official_main <- estimate_event_effects(official_stack, "official_any", "Official IBAMA notice")
official_severity <- split_effects(
  official_main, official_stack, "official_severity", "IBAMA severity", "severity_label"
)
official_impact <- split_effects(
  official_main, official_stack, "official_impact", "IBAMA impact", "impact_label"
)
news_main <- estimate_event_effects(news_stack, "news_strict", "Strict environmental news")
news_salience <- split_effects(
  news_main, news_stack, "news_salience", "News outlet visibility", "salience_label"
)
all_effects <- bind_rows(official_main, official_severity, official_impact, news_main, news_salience)
summary_out <- summarize_effects(all_effects)
att_current <- summary_out$att
dynamic_current <- summary_out$dynamic

checkpoints <- tibble::tribble(
  ~sample_key, ~effect_group, ~expected_n, ~expected_coef_pp,
  "official_any", "main", 148L, 1.9758874357389549,
  "official_impact", "Other material notices", 132L, 3.2912880866187660,
  "official_impact", "Significant impact", 16L, -8.8761679340194920,
  "official_severity", "Above-median severity", 74L, 0.8028444323095716,
  "official_severity", "Below-median severity", 74L, 3.1489304391683377,
  "news_strict", "main", 22L, -6.0696621888392760,
  "news_salience", "Major-outlet coverage", 15L, -6.6006330347521760,
  "news_salience", "Local/specialized outlet coverage", 7L, -4.9318675190259150
)
checkpoint_result <- att_current %>%
  filter(window == "[0,+5]") %>%
  select(sample_key, effect_group, n_events, coef_pp) %>%
  inner_join(checkpoints, by = c("sample_key", "effect_group"))
if (
  nrow(checkpoint_result) != nrow(checkpoints) ||
    any(checkpoint_result$n_events != checkpoint_result$expected_n) ||
    any(abs(checkpoint_result$coef_pp - checkpoint_result$expected_coef_pp) > 1e-10)
) {
  stop("Deterministic [0,+5] checkpoint failed; outputs were not validated.")
}

write_csv(att_current, file.path(table_root, "att_car_current.csv"), na = "")
write_csv(dynamic_current, file.path(table_root, "dynamic_current.csv"), na = "")
write_csv(all_effects, file.path(table_root, "event_effects_current.csv.gz"), na = "")

note_common <- paste0(
  "The estimator is the covariate-adjusted nonabsorbing de Chaisemartin--D'Haultf\\oe{}uille ",
  "(dCdH)-style event difference-in-differences (DiD). Covariates are firm size, profitability ",
  "(return on assets), and leverage, measured before the event. ATT-CAR and event-level bootstrap ",
  "standard errors (in parentheses) are in percentage points. Stars use ",
  format(bootstrap_replications, big.mark = ","),
  "-replication event-level bootstrap p-values: * $p<0.10$, ** $p<0.05$, *** $p<0.01$. ",
  "FDR is the Benjamini--Hochberg-adjusted bootstrap p-value within each comparison family. ",
  "Events counts treated firm-date clusters with complete support. The Control Group excludes ",
  "financial-sector firms."
)
write_att_tex(
  att_current %>% filter(sample_key %in% c("official_any", "official_severity")),
  file.path(table_root, "tab_official_att.tex"),
  note_common
)
write_att_tex(
  att_current %>% filter(sample_key == "official_impact"),
  file.path(table_root, "tab_ibama_impact.tex"),
  paste0(
    "Definitions and inference follow Table~\\ref{tab:official_att}. Significant impact is the ",
    "official administrative classification of material environmental effect. Other material ",
    "notices have a positive $[0,+5]$ point estimate, but it is not statistically significant ",
    "after false-discovery-rate adjustment. The significant-impact subgroup is small and should ",
    "be interpreted cautiously."
  )
)
write_att_tex(
  att_current %>% filter(sample_key == "news_strict"),
  file.path(table_root, "tab_news_att.tex"),
  paste0(
    "The estimator, covariates, and inference follow Table~\\ref{tab:official_att}. Strict ",
    "environmental news reports an environmental accident or damage and identifies the listed ",
    "firm or corporate group. Events counts the complete-support observations from the recovered ",
    "24-event roster; two CASN3 events lack usable current market support."
  )
)
write_att_tex(
  att_current %>% filter(sample_key == "news_salience"),
  file.path(table_root, "tab_news_salience.tex"),
  paste0(
    "Definitions and inference follow Table~\\ref{tab:official_att}. Major-outlet coverage denotes ",
    "a predefined high-visibility general-interest or finance outlet; local/specialized coverage ",
    "includes other curated sources. Visibility can proxy investor attention, latent severity, ",
    "and editorial selection, so this split is exploratory."
  ),
  first_header = "Group"
)

figure_sets <- list(
  fig_event_study_ibama_a_daily_average = list(official_main, FALSE, "Daily ATT (p.p.)"),
  fig_event_study_ibama_b_daily_severity = list(official_severity, FALSE, "Daily ATT (p.p.)"),
  fig_event_study_ibama_c_car_average = list(official_main, TRUE, "Cumulative ATT-CAR (p.p.)"),
  fig_event_study_ibama_d_car_severity = list(official_severity, TRUE, "Cumulative ATT-CAR (p.p.)"),
  fig_event_study_news_a_daily_average = list(news_main, FALSE, "Daily ATT (p.p.)"),
  fig_event_study_news_b_daily_visibility = list(news_salience, FALSE, "Daily ATT (p.p.)"),
  fig_event_study_news_c_car_average = list(news_main, TRUE, "Cumulative ATT-CAR (p.p.)"),
  fig_event_study_news_d_car_visibility = list(news_salience, TRUE, "Cumulative ATT-CAR (p.p.)")
)
figure_data <- list()
for (nm in names(figure_sets)) {
  spec <- figure_sets[[nm]]
  dat <- plot_data_from_effects(spec[[1]], cumulative = spec[[2]])
  figure_data[[nm]] <- dat %>% mutate(figure = nm, .before = 1)
  save_effect_plot(dat, file.path(figure_root, paste0(nm, ".pdf")), spec[[3]], connect = spec[[2]])
}
write_csv(bind_rows(figure_data), file.path(table_root, "figure_data_current.csv"), na = "")

writeLines(capture.output(sessionInfo()), file.path(qa_root, "session_info.txt"))
elapsed <- as.numeric(difftime(Sys.time(), started, units = "secs"))
run_summary <- c(
  paste0("mode=", if (smoke_run) "smoke" else "full"),
  paste0("bootstrap_replications=", bootstrap_replications),
  paste0("bootstrap_seed=", bootstrap_seed),
  paste0("official_complete_events_0_5=148"),
  paste0("news_complete_events_0_5=22"),
  paste0("deterministic_checkpoint=passed"),
  paste0("elapsed_seconds=", format(elapsed, digits = 8))
)
writeLines(run_summary, file.path(qa_root, "run_summary.txt"))

generated <- list.files(output_root, recursive = TRUE, full.names = TRUE)
generated <- generated[file.info(generated)$isdir %in% FALSE]
manifest <- data.frame(
  path = substring(normalizePath(generated, winslash = "/"), nchar(output_root) + 2L),
  bytes = file.info(generated)$size,
  md5 = unname(tools::md5sum(generated)),
  stringsAsFactors = FALSE
)
write_csv(manifest %>% arrange(path), file.path(qa_root, "output_manifest.csv"))

cat(sprintf("Replication completed in %.1f seconds.\n", elapsed))
cat(sprintf("Outputs: %s\n", output_root))
print(
  att_current %>%
    filter(window == "[0,+5]") %>%
    select(sample_key, effect_group, n_events, coef_pp, boot_se_pp, p_bootstrap, p_boot_fdr_bh)
)
