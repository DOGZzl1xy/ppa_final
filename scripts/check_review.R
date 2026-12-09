# Check internal consistency of the dashboard inputs after either build.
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
html <- paste(readLines("dashboard/index.html",encoding="UTF-8"),collapse="\n")
stopifnot(!grepl("@@(STYLE|APP|DATA)@@",html))
payload <- strsplit(strsplit(html, 'id="data">',fixed=TRUE)[[1]][2],"</script>",fixed=TRUE)[[1]][1]
d <- jsonlite::fromJSON(payload)
stopifnot(identical(d$roads$unit_id,all_units$unit_id),identical(d$test$hits,s$hits),
          length(d$districts)==10, all(nzchar(d$roads$path)), all(is.finite(d$roads$x)),
          all(is.finite(d$roads$y)), all(d$roads$predicted_score==all_units$predicted_score))
message("Verified annual picks, same-street conflicts, scenario lists, aggregate scores and embedded map data.")
