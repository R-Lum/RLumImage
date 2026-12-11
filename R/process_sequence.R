#' Applies an image processing function to the image stacks of a sequence object
#'
#' @description
#' Applies a function that takes an image stack and returns an image stack to
#' the image stacks stored in an `RLumImage.Sequence` object. The records to be
#' processed can be filtered by defining allowed values of record parameters
#' (single value or character), as in [load_images()].
#'
#' The input object is not modified: the processed image stacks are written to a
#' copy of it which is returned. So the result must be assigned, e.g.
#' `seq <- process_sequence(seq, remove_outliers, n.sigma = 10)`.
#'
#' Image stacks that are not loaded into system memory yet are loaded
#' automatically (see [load_images()]) and stay loaded in the returned object.
#'
#' @param obj
#' An `RLumImage.Sequence` object or a list of them, as returned by
#' [import_lexsyg_images].
#'
#' @param fun
#' The function to apply, either as a function object or by its name. It must
#' accept a `terra::SpatRaster` as first argument and return a `terra::SpatRaster`
#' of the same size, i.e. with the same number of rows and columns (the number of
#' layers may change, as for [apply_median_grouping]). Functions that return
#' something else, such as [apply_rois], cannot be used here.
#'
#' @param ...
#' Further arguments passed on to `fun`, e.g. `window.size` for
#' [apply_median_grouping] or `n.sigma` for [remove_outliers]. The arguments
#' `verbose`, `plot` and `plot.extended` are reserved: they are ignored if
#' supplied and forced to `FALSE` (provided `fun` accepts them), so that no
#' progress messages and no plots are produced for single image stacks.
#'
#' @param position
#' Allowed values of the record parameter `position`. `NULL` (default) means no
#' filtering. Records with other values are not processed.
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
#' @param verbose
#' Whether progress messages should be printed to the terminal.
#'
#' @param print.sequence
#' Whether sequence information should be printed to the terminal (`TRUE`
#' by default).
#'
#' @return
#' A copy of `obj` in which the `imageStack` element of all selected records
#' holds the processed image stack. The structure of the input object is
#' preserved, i.e. a single sequence is returned for a single sequence input and
#' a list of sequences for a list input.
#'
#' The elements `imageFiles` and `info` of a record are not updated by the
#' processing function. If the function changes the number of layers (e.g.
#' [apply_median_grouping]), `imageFiles` no longer describes the processed image
#' stack. In that case [load_images()] with `overwrite = TRUE` restores the
#' original image stacks from disc.
#'
#' @seealso
#' [load_images()], [unload_images()], [print_sequence()], [remove_outliers()],
#' [apply_median_grouping()]
#'
#' @examples
#' file <- system.file("extdata/sandworm_rf_median.tif", package = "RLumImage")
#' stack <- as.SpatRaster(file, verbose = FALSE)
#'
#' # Minimal sequence with one record holding a 2-layer image stack
#' record <- list(position = 1, recordType = "RF", detectionWavelength = 800,
#'                maxMeasuredT = 220, imageStack = c(stack, stack * 2),
#'                imageFiles = data.frame(file = file, time = Sys.time(),
#'                                        channel = 1),
#'                rlumIndices = c(1, 1), info = list())
#' class(record) <- "RLumImage.Sequence"
#' seq <- list("1" = record)
#' class(seq) <- "RLumImage.Sequence"
#'
#' # Combine every second image layer
#' processed <- process_sequence(seq, apply_median_grouping, window.size = 2,
#'                               verbose = FALSE, print.sequence = FALSE)
#' terra::nlyr(processed[[1]]$imageStack)
#'
#' @export
process_sequence <- function(
    obj,
    fun,
    ...,
    position = NULL,
    recordType = NULL,
    detectionWavelength = NULL,
    maxMeasuredT = NULL,
    verbose = TRUE,
    print.sequence = TRUE
){

  ## ToDo
  ## - Keep track of the processing steps in the record (e.g. a 'processing' list)
  ## - Offer to write processed image stacks to disc and update 'imageFiles'
  ## - Add a RAM check as in load_images() as auto-loading may be memory hungry
  ##
  ## Changelog:
  ## 2026-12-11, DM, DeepSeek 4.1: First version

  ### --------------- Input checks ------------------

  single <- inherits(obj, "RLumImage.Sequence")

  if (!single && !(is.list(obj) && length(obj) > 0 &&
                   all(vapply(obj, inherits, logical(1), what = "RLumImage.Sequence"))))
    stop("[process_sequence()] 'obj' must be an 'RLumImage.Sequence' object or a list of them")

  ## Name taken from the function call for the console output
  fun_expr <- substitute(fun)
  fun_label <- if (is.character(fun_expr)) fun_expr[1]
               else if (is.name(fun_expr)) as.character(fun_expr)
               else "fun"

  fun <- match.fun(fun)

  ### --------------- Prepare arguments for 'fun' ------------------

  args <- list(...)

  # These are controlled by process_sequence() and not passed on
  args[c("verbose", "plot", "plot.extended")] <- NULL

  fmls <- names(formals(fun))
  if ("verbose" %in% fmls) args$verbose <- FALSE
  if ("plot" %in% fmls) args$plot <- FALSE
  if ("plot.extended" %in% fmls) args$plot.extended <- FALSE

  ### --------------- Work on a copy ------------------

  seqs <- if (single) list(obj) else obj

  # Keep the position as name so print_sequence() can report it
  if (single && .is_record(obj[[1]]))
    names(seqs) <- as.character(obj[[1]]$position[1])

  out <- seqs

  ### --------------- Pass 1: count affected image stacks ------------------

  n_records <- 0
  n_selected <- 0

  for (i in seq_along(seqs)) {
    for (j in seq_along(seqs[[i]])) {

      record <- seqs[[i]][[j]]
      if (!.is_record(record)) next

      n_records <- n_records + 1

      if (.matches_filter(record, position, recordType, detectionWavelength,
                          maxMeasuredT))
        n_selected <- n_selected + 1
    }
  }

  if (n_selected == 0) {
    warning("[process_sequence()] No record matched the selection. ",
            "The input object is returned unchanged.")
    return(obj)
  }

  ### --------------- Pass 2: process image stacks ------------------

  failures <- list()
  n <- 0

  if (verbose)
    cat("Apply", paste0(fun_label, "()"), "to selected image stacks...\n")

  for (i in seq_along(out)) {
    for (j in seq_along(out[[i]])) { # --- start loop ---

      record <- out[[i]][[j]]

      # Skip list entry if it is not a proper record object
      if (!.is_record(record)) next

      # Skip record if it does not match the filter requirements
      if (!.matches_filter(record, position, recordType, detectionWavelength,
                           maxMeasuredT))
        next

      n <- n + 1
      if (verbose)
        cat(sprintf("\r  Image stack %d of %d (position %s, %s)",
                    n, n_selected, paste(record$position, collapse = "/"),
                    record$recordType))

      # Load the image stack into memory if it is not loaded yet
      stack <- if (inherits(record$imageStack, "SpatRaster")) record$imageStack
               # unclass() because as.SpatRaster() rejects sequence objects
               else as.SpatRaster(unclass(record), verbose = FALSE)

      processed <- tryCatch(
        do.call(fun, c(list(stack), args)),
        error = function(e) e
      )

      # Keep a note on the failed record and continue with the next one
      if (inherits(processed, "error")) {
        failures[[length(failures) + 1]] <- list(
          position = record$position,
          recordType = record$recordType,
          detectionWavelength = record$detectionWavelength,
          message = conditionMessage(processed)
        )
        next
      }

      if (!inherits(processed, "SpatRaster"))
        stop("[process_sequence()] 'fun' must return a 'terra::SpatRaster' object")

      if (terra::nrow(processed) != terra::nrow(stack) ||
          terra::ncol(processed) != terra::ncol(stack))
        stop("[process_sequence()] 'fun' must not change the image dimensions")

      # Write the result into the copy, the input object stays untouched
      out[[i]][[j]]$imageStack <- processed

      # --- end loop ---
    }
  }

  ### --------------- Console output ------------------

  if (verbose) {
    cat("\rDONE\n")
    cat(sprintf("  Processed %d of %d selected image stacks (%d records in total, %d not selected).\n",
                n - length(failures), n_selected, n_records,
                n_records - n_selected))
  }

  if (length(failures) > 0) {
    faulty <- vapply(failures, function(f) {
      sprintf("position %s, %s at %s nm: %s",
              paste(f$position, collapse = "/"), f$recordType,
              f$detectionWavelength, f$message)
    }, character(1))

    warning("[process_sequence()] ", length(failures), " of ", n_selected,
            " selected records could not be processed and were left unchanged: ",
            paste(faulty, collapse = "; "))
  }

  if (print.sequence)
    print_sequence(out, image.numbers = TRUE, verbose = TRUE)

  return(if (single) out[[1]] else out)
}
