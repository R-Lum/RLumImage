#' Erases selected images of a sequence object from system memory
#' 
#' The images to be unloaded can be filtered by defining allowed values of record
#' parameters (single value or character).
#' 
#'
#' @param seq 
#' @param position 
#' @param recordType 
#' @param detectionWavelength 
#' @param maxMeasuredT 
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
unload_images <- function(
    seq,
    position = NULL,
    recordType = NULL,
    detectionWavelength = NULL,
    maxMeasuredT = NULL,
    verbose = TRUE,
    print.sequence = TRUE
){
  
  ## ToDo
  ## - It is not clear if this approach (set handles NULL and call garbage collector)
  ##   actually works. This need to be tested! Maybe some other approach is necessary
  ## - Unload should (optionally) write the images to disc and update &imageFiles
  ##
  ##
  ## Changelog:
  ## 2026-12-10, DM: First version
  
  if (verbose) cat("Unload image stacks from system memory...")
  
  n_total <- 0
  n_loaded <- 0
  n_unloaded <- 0
  memory_needed <- 0
  
  for (i in 1:length(seq)) {
    for (j in 1:length(seq[[i]])) { # --- start loop ---
      
      record <- seq[[i]][[j]]
      
      # Skip list entry if it is not a proper record object
      if (!all(c("position", "recordType", "detectionWavelength", 
                 "maxMeasuredT", "imageFiles", "imageStack")  %in% names(record))) 
        next
      
      n_total <- n_total + 1
      
      # Skip list entry if imageStack is already NULL
      if (is.null(record$imageStack)) next
      
      # Unload the image UNLESS a filter is defined and the record parameter
      # does not match the filter requirements
      unload_it <- TRUE
      
      # Apply filters
      if (!is.null(position) &! record$position %in% position) 
        unload_it <- FALSE
      if (!is.null(recordType) &! record$recordType %in% recordType) 
        unload_it <- FALSE
      if (!is.null(detectionWavelength) &! record$detectionWavelength %in% detectionWavelength) 
        unload_it <- FALSE
      if (!is.null(maxMeasuredT) &! record$maxMeasuredT %in% maxMeasuredT) 
        unload_it <- FALSE

      # Load image file using terra::rast()
      if (unload_it) {
        
        # Overwrite the current list entry with an empty one
        seq[[i]][[j]]["imageStack"] <- list(NULL)
        n_unloaded <- n_unloaded + 1 
      }else{
        
        memory_needed <- max(memory_needed, 
                             terra::mem_info(record$imageStack, print = FALSE)[1])
        n_loaded <- n_loaded + 1 
      }
      # --- end loop ---
    } 
  }
  
  # Call garbage collector: As the unloaded images lost their handle, they
  # should be removed now
  nirvana <- gc(verbose = FALSE)
  
  # Check RAM
  free_ram <- terra::free_RAM() / 1024^2 # Convert from kb to Gb
  if (free_ram < memory_needed * 2)
    warning("[unload_images()] Available free system RAM might not be sufficient to process still loaded images.")
  
  # Console output
  if (verbose) {
    cat("DONE\n")
    
    if (n_unloaded == n_total) {
      cat("Unloaded images of", n_unloaded, "records. ")
    }else{
      cat("Unloaded images of", n_unloaded, "from", n_total, "records. ")
    }
    
    if (n_loaded > 0)
      cat(n_loaded, "image stacks remain in the system memory. At least", 
          formatC(memory_needed, digits = 2), "Gb of RAM needed to process these images. ")

    cat("Currently", formatC(free_ram, digits = 2), "Gb of RAM available.\n")
  }
  
  if (print.sequence) print_sequence(seq, image.numbers = TRUE, image.memory = TRUE, verbose = TRUE)
  
  return(seq)
}