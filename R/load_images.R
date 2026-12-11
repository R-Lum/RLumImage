#' Loads selected images of a sequence object into system memory
#'
#' @description
#' Reads the image files of the selected records of an `RLumImage.Sequence`
#' object and stores them as `terra::SpatRaster` objects in the `imageStack`
#' element of the respective record. Importing a sequence with
#' [import_lexsyg_images] only collects the file names, so this step is required
#' before the image data can be viewed or processed.
#'
#' Processing large image sequences can exceed the available system memory.
#' Therefore, only the records needed for the next analysis step should be
#' loaded, and their image stacks should be released again with [unload_images]
#' as soon as they are no longer needed.
#'
#' @param seq
#' A list of `RLumImage.Sequence` objects as returned by
#' [import_lexsyg_images].
#'
#' @param position
#' Allowed values of the record parameter `position`. `NULL` (default) means no
#' filtering. Records with other values are not loaded.
#'
#' @param recordType
#' Allowed values of the record parameter `recordType`. `NULL` (default) means
#' no filtering.
#'
#' @param detectionWavelength
#' Allowed values of the record parameter `detectionWavelength`. `NULL`
#' (default) means no filtering.
#'
#' @param maxMeasuredT
#' Allowed values of the record parameter `maxMeasuredT`. `NULL` (default) means
#' no filtering.
#'
#' @param overwrite
#' Whether image stacks that are already loaded should be read from disc again
#' (`FALSE` by default). If `FALSE`, such records are skipped, which makes it
#' possible to resume a partly loaded sequence without reading the same files
#' twice.
#'
#' @param verbose
#' Whether progress messages should be printed to the terminal.
#'
#' @param print.sequence
#' Whether sequence information should be printed to the terminal (`TRUE`
#' by default).
#'
#' @return
#' A copy of `seq` in which the `imageStack` element of all selected records
#' holds a `terra::SpatRaster` object with one layer per image file. Records that
#' were not selected, or that already contained an image stack and were skipped,
#' are returned unchanged.
#'
#' @seealso
#' [unload_images()], [process_sequence()], [print_sequence()],
#' [as.SpatRaster()]
#'
#' @examples
#' \dontrun{
#' xsyg <- system.file("extdata/cw_osl_test_data/2026-10-27_MiniOSL-SAR-FB2A-pos68.xsyg",
#'                     package = "RLumImage")
#' seq <- import_lexsyg_images(xsyg, print.sequence = FALSE)
#'
#' # Load only the OSL records of aliquot position 68
#' seq <- load_images(seq, position = 68, recordType = "OSL")
#' }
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
      if (!.is_record(record)) 
        next
      
      n_total <- n_total + 1
      
      # Load the image UNLESS a filter is defined and the record parameter
      # does not match the filter requirements
      load_it <- .matches_filter(record, position, recordType, detectionWavelength,
                                 maxMeasuredT)
      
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