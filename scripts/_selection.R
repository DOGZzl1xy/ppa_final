# Shared by the 2026 shortlist and its ordering scenarios. Supply all eligible units
# for a single year. A new call starts with no sites reserved from prior years.
street_conflicts <- function(units) {
  stopifnot(!anyDuplicated(units$unit_id), !anyNA(units$stname), sf::st_crs(units)$epsg == 2272)
  hit <- sf::st_intersects(sf::st_buffer(units, 50))
  setNames(lapply(seq_along(hit), function(i) {
    j <- hit[[i]]
    units$unit_id[j[units$stname[j] == units$stname[i]]]
  }), as.character(units$unit_id))
}

choose_sites <- function(d, value, conflicts, k = Inf, reverse_ties = FALSE) {
  stopifnot(length(value) == nrow(d), all(is.finite(value)), !anyDuplicated(d$unit_id),
            !anyNA(d$campus_id), all(d$unit_id %in% names(conflicts)))
  eligible <- rep(TRUE, nrow(d))
  keep <- integer()
  for (i in order(-value, if (reverse_ties) -d$unit_id else d$unit_id)) {
    if (!eligible[i]) next
    keep <- c(keep, i)
    if (length(keep) >= k) break
    block <- conflicts[[as.character(d$unit_id[i])]]
    eligible[d$campus_id == d$campus_id[i] | d$unit_id %in% block] <- FALSE
  }
  d[keep, , drop = FALSE]
}
