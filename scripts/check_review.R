# Check the rankings and backtest tables after either build.
suppressPackageStartupMessages({library(sf); library(dplyr)})
source("scripts/_selection.R")
get_table <- function(name) read.csv(file.path("outputs", "tables", paste0(name, ".csv")))
p <- get_table("top5_selected")
s <- get_table("top5_summary")
v <- get_table("forecast_scenarios")
o <- get_table("forecast_overlap")
all_units <- read.csv("outputs/ranking_2026_all_streets.csv")
short <- read.csv("outputs/ranking_2026_shortlist.csv")
stopifnot(nrow(p) == 75, nrow(s) == 20, nrow(v) == 100, nrow(o) == 15,
          identical(head(short$unit_id,20), v$unit_id[v$scenario=="main"]),
          !anyDuplicated(short$campus_id), !anyDuplicated(all_units$unit_id),
          identical(short$unit_id, all_units$unit_id[short$rank_all_streets]))
conflicts <- street_conflicts(readRDS("data/processed/street_units.rds"))
check_sites <- function(x, k) {
  stopifnot(nrow(x)==k, !anyDuplicated(x$campus_id), all(x$unit_id %in% all_units$unit_id))
  for (id in x$unit_id) stopifnot(sum(x$unit_id %in% conflicts[[as.character(id)]])==1)
}
check_sites(short,nrow(short))
for (x in split(p, list(p$year,p$method))) check_sites(x,5)
for (x in split(v, v$scenario)) check_sites(x,20)
for (i in seq_len(nrow(s))) {
  a <- p[p$method == s$method[i] & (s$year[i]=="2023-2025" | p$year==s$year[i]),]
  stopifnot(nrow(a)==s$n[i], sum(a$actual_score>=8)==s$hits[i],
            sum(a$school_score>0)==s$school_nonzero[i],
            abs(mean(a$actual_score)-s$mean_score[i]) < 1e-8)
}
for (i in seq_len(nrow(o))) {
  k <- o$top_k[i]
  a <- v[v$scenario == o$scenario[i] & v$position <= k, ]
  stopifnot(nrow(a) == k,
            sum(a$unit_id %in% head(short$unit_id, k)) == o$shared_streets[i],
            sum(a$campus_id %in% head(short$campus_id, k)) == o$shared_campuses[i])
}
message("Verified annual picks, same-street conflicts, scenario overlap and aggregate scores.")
