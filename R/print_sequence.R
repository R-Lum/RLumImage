#' Extracts the sequence table of an imported imaging measurement
#'
#' @param obj
#' A `RLumImage.Sequence` object or a list of `RLumImage.Sequence` objects as 
#' returned by [import_lexsyg_images].
#'
#' @param print.friendly
#' Whether a nicely formatted output should be produced (`FALSE` by default).
#'
#' @param digits
#' Number of digits used when rounding. It is ignored if `print.friendly` is
#' `FALSE`.
#'
#' @param verbose
#' Whether progress messages should be printed to the terminal.
#'
#' @return
#' A data frame with one row per measurement record and columns `files`,
#' `recordType`, `wavelength`, `interval`, and `maxMeasuredT`. With
#' `print.friendly = TRUE`, values are rounded and the columns are given
#' readable names.
#'
#' @examples
#' # TODO
#'
#' @export
print_sequence <- function(
  obj,
  print.friendly = FALSE,
  digits = 2,
  verbose = TRUE
) {

  ## ToDo
  ## - Add dose data and revise other information
  ## - Check for 'Processing' list entry and add to table
  ## - Check for 'ImageData' list entry and add to table
  ##
  ## Changelog:
  ## 2026-12-09, DM: Revised output table and input checks

  # Is input object a list of lists (multiple aliquots) or just a list (one aliquot selected)?
  if (is.list(obj) && inherits(obj[[1]], "RLumImage.Sequence")) {
    is_list_of_sequences <- TRUE
    seq <- obj[[1]]
    
  }else if(inherits(obj, "RLumImage.Sequence")){
    is_list_of_sequences <- FALSE
    seq <- obj
    
  }else{
    stop("[print_sequence()] Input object must be of type RLumImage.Sequence or a list of type RLumImage.Sequence.")
  }

  # Extract sequence data
  tab <- NULL
  for (rec in seq) {
    
    # Build table
    row <- data.frame(files = nrow(rec$imageFiles),
                      recordType = rec$recordType,
                      wavelength = rec$detectionWavelength,
                      maxMeasuredT = rec$maxMeasuredT)

    tab <- rbind(tab, row)
  }

  if (!print.friendly) return(tab)

  # Make nice columns
  tab$wavelength[is.na(tab$wavelength)] <- ""
  tab$maxMeasuredT[is.na(tab$maxMeasuredT)] <- ""

  # Provide a nice header
  colnames(tab) <- c("Files", "Type", "Emission [nm]",  "Max. temperature [\u2103]") # \u2103 is ℃


  if (verbose) {
    print(tab, right = FALSE)
    cat("Measurement sequence of position",  paste0(names(obj)[1], "."))

    if (is_list_of_sequences)
      cat(" It is assumed that the sequences for the other", length(obj) - 1, "positions are identical.")
    
    cat("\n")
  }

  return(tab)
}
