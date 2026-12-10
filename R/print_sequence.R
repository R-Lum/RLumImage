#' Extracts the sequence table of an imported imaging measurement
#'
#' @param obj
#' A `RLumImage.Sequence` object or a list of `RLumImage.Sequence` objects as 
#' returned by [import_lexsyg_images].
#'
#' @param verbose
#' Whether a formatted table should be printed to the terminal (`TRUE` 
#' by default).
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
  tiff.numbers = FALSE,
  image.numbers = FALSE,
  image.memory = FALSE,
  verbose = TRUE
) {

  ## ToDo
  ## - Add dose data and revise other information
  ## - Check for 'Processing' list entry and add to table
  ## - Add argument to print user-defined @info values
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
    
    # Build table with default columns
    row <- data.frame(recordType = rec$recordType,
                      wavelength = rec$detectionWavelength,
                      maxMeasuredT = rec$maxMeasuredT)
    
    # Optional columns
    if (tiff.numbers) 
      row$files <- nrow(rec$imageFiles)
    
    if (image.numbers)
      row$layers <- ifelse(is.null(rec$imageStack), NA, terra::nlyr(rec$imageStack))
    
    if (image.memory)
      row$size <- ifelse(is.null(rec$imageStack), NA, terra::mem_info(rec$imageStack, print = FALSE)[1] * 1024)

    tab <- rbind(tab, row)
  }

  if (is.null(tab)) {
    ifelse(verbose, cat("No records found.\n"), warning("[print_sequence] No records found."))
    return(NULL)
  }
  
  if (!verbose) return(tab)

  ### Prepare table for console output
  nice_tab <- tab
  
  # Make nice columns
  nice_tab$wavelength[is.na(tab$wavelength)] <- "-"
  nice_tab$maxMeasuredT[is.na(tab$maxMeasuredT)] <- "-"
  if (image.numbers) nice_tab$layers[is.na(tab$layers)] <- "-"
  if (image.memory) nice_tab$size[is.na(tab$size)] <- "-"

  # Build a nice header
  header <- c("Type", "Emission [nm]",  "Temperature max. [°C]") # \u2103 is ℃
  if (tiff.numbers) header <- c(header, "TIFF files")
  if (image.numbers) header <- c(header, "Image layers")
  if (image.memory) header <- c(header, "Memory needed [Mb]")
  colnames(nice_tab) <- header
  
  print(nice_tab, right = FALSE)

  cat("Measurement sequence of position",  paste0(names(obj)[1], "."))
  if (is_list_of_sequences)
    cat(" It is assumed that the sequences for the other", length(obj) - 1, "positions are identical.")
  cat("\n")

  invisible(tab)
}
