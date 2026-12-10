#' Loads selected images of a sequence object into system memory
#' 
#' The images to be loaded can be filtered by defining allowed values of record
#' parameters (single value or character).
#' 
#' 
#'
#'
#' @param seq 
#' @param position 
#' @param recordType 
#' @param detectionWavelength 
#' @param maxMeasuredT 
#' @param overwrite 
#' 
#' @param verbose
#' Whether progress messages should be printed to the terminal.
#'
#' @param print.sequence
#' Whether sequence information should be printed to the terminal (`TRUE`
#' by default).
#'
#' @examples
#' # TODO
#'
#' @export
load_images <- function(
    seq,
    position = NULL,
    recordType = NULL,
    detectionWavelength = NULL,
    maxMeasuredT = NULL,
    overwrite = FALSE,
    verbose = TRUE,
    print.sequence = TRUE
){
  
  ## Changelog:
  ## 2026-10-28, DM: First version in LumImage
  ## 2026-12-10, DM: Migrated to RLumImage and extended by print_sequence()
  
  if (verbose) cat("Load image files into system memory...")
  
  n_total <- 0
  n_loaded <- 0
  n_skipped <- 0
  n_overwritten <- 0
  memory_needed <- 0
  
  for (i in 1:length(seq)) {
    for (j in 1:length(seq[[i]])) { # --- start loop ---
      
      record <- seq[[i]][[j]]
      
      # Skip list entry if it is not a proper record object
      if (!all(c("position", "recordType", "detectionWavelength", 
                 "maxMeasuredT", "imageFiles", "imageStack")  %in% names(record))) 
        next
      
      n_total <- n_total + 1
      
      # Load the image UNLESS a filter is defined and the record parameter
      # does not match the filter requirements
      load_it <- TRUE
      
      # Apply filters
      if (!is.null(position) &! record$position %in% position) 
        load_it <- FALSE
      if (!is.null(recordType) &! record$recordType %in% recordType) 
        load_it <- FALSE
      if (!is.null(detectionWavelength) &! record$detectionWavelength %in% detectionWavelength) 
        load_it <- FALSE
      if (!is.null(maxMeasuredT) &! record$maxMeasuredT %in% maxMeasuredT) 
        load_it <- FALSE
      
      # Check if already a image stack is loaded
      if (load_it && inherits(record$imageStack, "SpatRaster")) {
        if (overwrite) {
          n_overwritten <- n_overwritten + 1
        } else {
          load_it <- FALSE
          n_skipped <- n_skipped + 1
        }
      }
      
      # Load image file using terra::rast()
      if (load_it) {
        seq[[i]][[j]]$imageStack <- as.SpatRaster(record, verbose = FALSE)
        n_loaded <- n_loaded + 1 
      }
      
      # Estimate how much RAM will be necessary to process images (in Gb)
      if (inherits(seq[[i]][[j]]$imageStack, "SpatRaster")) {
        memory_needed <- max(memory_needed, 
          terra::mem_info(seq[[i]][[j]]$imageStack, print = FALSE)[1])
      }
      
      
      # --- end loop ---
    } 
  }
  # Check RAM
  free_ram <- terra::free_RAM() / 1024^2 # Convert from kb to Gb
  if (free_ram < memory_needed * 2)
    warning("[load_images()] Available free system RAM might not be sufficient to process loaded images.")
  
  # Console output
  if (verbose) {
    cat("DONE\n")
    
    if (n_loaded == n_total) {
      cat("Loaded images of", n_loaded, "records. ")
    }else{
      cat("Loaded images of", n_loaded, "from", n_total, "records. ")
    }
    
    if (n_overwritten > 0)
      cat(n_overwritten, "already loaded image stacks were overwritten.")
    
    if (n_skipped > 0)
      cat(n_skipped, "already loaded image stacks were skipped.")
    cat("\n")
    
    cat("At least", formatC(memory_needed, digits = 2), "Gb of RAM needed to process loaded images",
        "(currently", formatC(free_ram, digits = 2), "Gb available).\n")
  }
  
  if (print.sequence) print_sequence(seq, image.numbers = TRUE, image.memory = TRUE, verbose = TRUE)
  
  return(seq)
}