# Test whether a sequence record matches the given selection filters. A NULL
# filter argument matches everything.
.matches_filter <- function(record, position, recordType, detectionWavelength,
                            maxMeasuredT) {
  if (!is.null(position) &! record$position %in% position) return(FALSE)
  if (!is.null(recordType) &! record$recordType %in% recordType) return(FALSE)
  if (!is.null(detectionWavelength) &!
      record$detectionWavelength %in% detectionWavelength) return(FALSE)
  if (!is.null(maxMeasuredT) &! record$maxMeasuredT %in% maxMeasuredT) return(FALSE)
  TRUE
}

# Test whether a list element is a proper sequence record
.is_record <- function(record) {
  is.list(record) &&
    all(c("position", "recordType", "detectionWavelength", "maxMeasuredT",
          "imageFiles", "imageStack") %in% names(record))
}

.default_mineral_classes <- function() {
  c("Unclassified" = "red",
    "Quartz"       = "yellow",
    "K-feldspar"   = "cyan",
    "Plagioclase"  = "green",
    "Other"        = "magenta")
}
