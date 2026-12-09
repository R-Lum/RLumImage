#' Searches for TIFF files and assigns them to XSYG sequence data
#'
#' @description
#' Imports TIFF files recorded from lexsyg research readers using LexStudio 2.
#' TIFF files that fall outside the XSYG recording time range (i.e. cannot be
#' matched to any record) are always reported via `warning()` and excluded
#' from the result.
#'
#' File matching happens according to the date stored in the TIFF file metadata
#' for files produced by LexStudio 2 version 2.34.2 and above. Files produced
#' with older versions resort to using the file modification time: however,
#' this is unreliable as file attributes may be reset in different ways
#' depending on the operating system when files are copied or moved.
#'
#' **Important note**: This function is complicated and might break if the
#' data structure of lexsyg image recording is changed. Thus, this function
#' needs to be reworked once LexStudio is updated for better image recording.
#' Also, this structure should be switched to XLUM format.
#'
#' @param xsyg_file
#' Path to the lexsyg XSYG file of the measured sequence.
#'
#' @param folder
#' Path to the folder where the TIFF files are stored. By default, the
#' directory of the XSYG file is used.
#'
#' @param detector
#' Short name of the detector in LexStudio 2 ("EMCCD" by default).
#'
#' @param timezone.correction
#' Whether time-zone mismatches between XSYG file and TIFF files should be
#' corrected (`FALSE` by default). If set to `TRUE`, it compares the creation
#' date of the XSYG file and the last TIFF file to work out a correction so
#' that the matching of TIFF files to XSYG records can occur despite possible
#' time-zone differences between measurement location and analysis location.
#' This is necessary for importing image data of some lexsyg research systems.
#' However, since it relies on the file timestamps, this is fragile and may
#' not work as expected.
#'
#' @param verbose
#' Whether progress messages should be printed to the terminal.
#'
#' @param print_sequence
#' Whether sequence information should be printed to the terminal (`TRUE`
#' by default).
#'
#' @return
#' Returns a list of `RLumImage.Sequence` objects, structured as:
#'
#' - `[[aliquot position]]`
#' 	- `[[1]]`  (RLumImage.Sequence)
#' 	   - position
#' 	   - recordType
#' 	   - detectionWavelength
#' 	   - maxMeasuredT
#' 	   - imageStack (terra::SpatRaster, by default `NULL`)
#' 	   - imageFiles (data.frame)
#' 	       + file
#' 	       + time
#' 	       + channel
#' 	   - rlumIndices (2-element vector)
#' 	   - info (list)
#' ...	...
#'
#'
#' @examples
#' # TODO
#'
#' @export
import_lexsyg_images <- function(
  xsyg_file,
  folder = NA,
  detector = "EMCCD",
  timezone.correction = FALSE,
  verbose = TRUE,
  print_sequence = TRUE
) {

  ## ToDo
  ## - Add console output of XSYG basename and list of aliquot positions if verbose = TRUE
  ## - Revise 'ImageData' list structure and maybe add an empty 'Processing' list
  ## - Missing or unexpected meta data values in the XSYG have no error handling.
  ##   Put meta data readout in a sub-function which provides error handling and default "NA" return.
  ## - Remove timezone_difference clutter when current code is successfully tested
  ##
  ## Changelog:
  ## 2026-08-10, DM, MSG: Check for 'recordType' location in the RLum data
  ## 2026-08-10, DM, Claude Sonnet 5: Fix issue of fake aliquots and too long imageFile lists
  ##  if folder contains TIFF files which are not covered by the XSYG file
  ## 2026-08-10, DM: Saves detectionInterval now as numeric
  ## 2026-10-11, MSG: added merge if >1 xsyg in folder
  ## 2026-11-05, MC: At first, try to take image file time stamps from TIFF meta data
  ## 2026-11-17, DM: Correct TIFF meta data file stamps for their offset before record start
  ## 2026-12-03, MSG: Changing final boundary from info$startDate + last_duration to info$endDate kept last few TIFFs from being excluded;
  ##                  updated time zone offset to allow for positive and negative corrections
  ## 2026-12-07, DM: Made time-zone correction optional, removed 'city' and 'country' arguments
  ## 2026-12-09, DM: Revised structure of output objects and assign class 'RLumImage.Sequences' to them 


  ### --------------- Input checks ------------------

  if (verbose)
    cat(xsyg_file, "\n")
  if (!all(file.exists(xsyg_file)))
    stop("[import_lexsyg_images()] XSYG file does not exist.")

  if (is.na(folder)) folder <- dirname(xsyg_file)

  # Find all .tif or .tiff files
  tif_files <- list.files(folder, pattern = "\\.tif(f)?$", full.names = TRUE)
  if (length(tif_files) < 1)
    stop("[import_lexsyg_images()] Folder does not contain any TIFF images.")

  if (verbose) cat("Folder contains", length(tif_files), "TIFF files.\n\n")

  ### --------------- Step 1 ------------------

  if (verbose)
    cat("#1 Find creation time of the TIFF files and sort them ...")

  # Read the TIFF files creation time
  file.times <- sapply(tif_files, function(file) {

    # Get creation time: first try to extract the ModifyTime field present
    # in the EXIF metadata
    info <- tiff::readTIFF(file, info = TRUE, payload = FALSE)
    recorded_at <- as.POSIXct(info$date.time, format = "%Y:%m:%d %H:%M:%S")

    # Alternatively, fall back to use the file properties
    if (length(recorded_at) == 0) {
      info <- file.info(file)
      recorded_at <- min(info$ctime, info$mtime)
    }

    recorded_at
  }, USE.NAMES = FALSE)

  # Create file table with placeholders
  files <- data.frame(file = tif_files,
                      time = as.POSIXct(file.times),
                      position = 0,
                      type = "unknown",
                      channel = 0,
                      recordNumber = -1,
                      interval = 0,
                      wavelength = NA,
                      maxMeasuredT = NA)

  # Sort files
  files <- files[order(files$time),]


  if (verbose) cat("DONE\n   Images were recorded between",
                   strftime(files$time[1]), "and", strftime(files$time[nrow(files)]), "\n\n")

  ### --------------- Step 2 ------------------

  if (verbose) cat("#2 Read XSYG file and get sequence data ...")

  # Read lexsyg data
  if (length(xsyg_file) > 1) {
    #sort by time
    xsyg_file <- xsyg_file[order(file.info(xsyg_file)$mtime)]
  }

  lex <- unlist(lapply(xsyg_file, Luminescence::read_XSYG2R,
                       fastForward = TRUE,
                       verbose = FALSE,
                       txtProgressBar = FALSE))

  if (length(xsyg_file) > 1) {
    lex <- list(merge_RLum(lex))
  }


  # Get sequence information
  warning.shown <- FALSE
  record_table <- data.frame(NULL)
  for (aliquot_no in seq_along(lex)) {

    no <- 1
    for(record in lex[[aliquot_no]]@records)
    {
      info <- record@info

      if (isTRUE(info$detector == detector)) {

        start_time <- as.POSIXct(info$startDate, format = "%Y%m%d%H%M%S")

        # In LexStudio 2, TIFF file initialization happens BEFORE start of the record,
        # thus, we need to set the start to an earlier data.
        start_time <- start_time - as.numeric(info$offset)

        # We subtract an extra second in case there are small synchronisation errors
        start_time <- start_time - 1

        # Extract the central emission wavelength from the filter, if available
        wavelength <- suppressWarnings(as.numeric(sub(".*?(\\d+)\\s*nm.*", "\\1",
                                     info$detectionWindow,
                                     ignore.case = TRUE)))
        if (length(wavelength) != 1) wavelength <- NA

        # get recordType for different LexStudio version
        if (is.null(info$recordType) && "recordType" %in% slotNames(record)) {
          record_type <- record@recordType
          warning("XSYG meta data parsed to RLum object misses 'recordType' in info list. ",
                  "Please check versions of the Luminescence R package and LexStudio.")
        } else if (is.character(info$recordType)){
          record_type <- info$recordType
        } else {
          stop("[import_lexsyg_images()] XSYG file does not contain any recordType information. ",
               "Please check versions of the Luminescence R package and LexStudio.") # nocov
        }

        #to get measurement temperature
        stepID <- info[["parentID"]]

        #get heating record of the same step
        vals <- sapply(lex[[aliquot_no]]@records,
                       function(x) x@info[["parentID"]] == stepID &&
                                   isTRUE(x@info[["stimulator"]] == "heating element") &&
                                   isTRUE(x@curveType == "measured"))
        Heating_record <- which(vals)
        if (length(Heating_record) > 1) {
          if (!warning.shown) {
            warning("Multiple heating records found, keeping only the first. This can happen if the same XSYG file is provided twice.")
            warning.shown <- TRUE
          }
          Heating_record <- Heating_record[1]
        }

        #get maximum measured T of the same step
        maxMeasuredT <- ifelse(length(Heating_record)==0, NA, round(max(lex[[aliquot_no]]@records[[Heating_record]]@data[,2])))


        # Build a overview of the records for this aliquot
        record_table <- rbind(record_table,
                              data.frame(recordNumber = no,
                                         aliquotNumber = aliquot_no,
                                         time = start_time,
                                         end = as.POSIXct(info$endDate, format = "%Y%m%d%H%M%S"),
                                         type = record_type,
                                         position = info$position,
                                         duration = info$duration,
                                         offset = info$offset,
                                         interval = info$interval,
                                         wavelength = wavelength,
                                         maxMeasuredT = maxMeasuredT))
      }
      no <- no + 1
    }
  }

  if (verbose) cat("DONE\n   Found", nrow(record_table),"records in", length(lex), "aliquots, using a",
                   detector, "as detector.\n\n")

  ### --------------- Step 3 ------------------

  if (verbose) cat("#3 Assign image files to sequence steps according to their time stamp ...")

  # correct for time difference between measurement location and analysis location
  # (difference between xsyg and tiff "change time", rounded to quarter of an
  # hour (time zone))
  timezone_offset <- 0
  if (timezone.correction) {

    # we consider the last record of the last xsyg file so that we get the
    # timestamp corresponding to when the xsyg file is saved for the last time
    last_lex <- lex[[length(lex)]]
    endDate <- strptime(last_lex@records[[length(last_lex@records)]]@info[["endDate"]],
                        format = "%Y%m%d%H%M%S")
    xsyg_SaveTime <- file.info(xsyg_file[length(xsyg_file)])$mtime

    # rounded to unit "quarter of an hour" to account for regions with time zone offsets different from full hours
    timezone_offset <- 900 * round((as.numeric(endDate) - as.numeric(xsyg_SaveTime)) / 900)

    files$time <- files$time + timezone_offset
  }

  # Determine a sensible upper time bound for the *last* record, instead of
  # using Inf (which would greedily assign every later TIFF file to it).
  last_record_end <- record_table$end[nrow(record_table)]

  # Now assign the xsyg infos to the file table
  file_i <- 1
  for (i in seq_len(nrow(record_table))) {

    # Time limits of the current record
    start_time <- record_table$time[i]

    end_time <- if (i < nrow(record_table)) record_table$time[i + 1]
                else last_record_end

    rec_i <- 1
    while (isTRUE(files$time[file_i] < end_time)) {

      if (files$time[file_i] >= start_time) {
        files$position[file_i] <- record_table$position[i]
        files$type[file_i] <- record_table$type[i]
        files$channel[file_i] <- rec_i
        files$wavelength[file_i] <- record_table$wavelength[i]
        files$interval[file_i] <- record_table$interval[i]
        files$recordNumber[file_i] <- record_table$recordNumber[i]
        files$aliquotNumber[file_i] <- record_table$aliquotNumber[i]
        files$maxMeasuredT[file_i] <- record_table$maxMeasuredT[i]
      }

      file_i <- file_i + 1
      rec_i <- rec_i + 1
    }
  }

  if (verbose) cat("DONE\n")
  if (verbose && timezone_offset != 0)
    cat("   Corrected for time-zone offset of", timezone_offset / 3600, "h.\n")

  # Files that never got matched to any record (either older than the first
  # record, or younger than the estimated end of the last one) still carry
  # their initial placeholder values (type == "unknown", position == 0).
  # Drop them rather than letting them form a bogus aliquot '0' or being
  # mis-assigned to the last record.
  unmatched <- files$type == "unknown"
  if (verbose) cat("   Assigned", sum(!unmatched),"TIFF files to specific sequence steps. ")

  if (any(unmatched)) {
    if (verbose) cat(sum(unmatched), "TIFFs fall outside the XSYG time range and were excluded.")

    files <- files[!unmatched, , drop = FALSE]
    if (nrow(files) < 1)
      stop("[import_lexsyg_images()] No TIFF file could be matched to any XSYG record.")
  }

  if(verbose) cat("\n\n")

  ### --------------- Step 4 ------------------

  if (verbose) cat("#4 Build R list object ...")

  # Now split the long table into aliquots ...
  image_seq <- split(files, files$position, drop = TRUE)

  # ... and structure further
  image_seq <- lapply(image_seq, function(objA) {

    # split by recordNumber
    records <- split(objA, objA$recordNumber, drop = TRUE)


    # convert to unnamed list of structured elements
    unname(lapply(records, function(objB) {
      
      # Index position in the related RLum.Analysis object
      rlum_indices <- c(as.numeric(objB$aliquotNumber), as.numeric(objB$recordNumber))
      
      list(
        position = unique(objB$position),
        recordType = unique(objB$type),
        detectionWavelength = unique(objB$wavelength),
        maxMeasuredT = unique(objB$maxMeasuredT),
        
        # Slot for the terra::spatRaster objects
        imageStack = NULL,
        
        # Table of TIFF files associated to this record
        imageFiles  = objB[ , names(objB) %in% c("file",
                                                 "time",
                                                 "channel"), drop = FALSE],
        rlumIndices = rlum_indices,
        info = lex[[rlum_indices[1]]][[rlum_indices[2]]]@info)
    }))
  })
  
  # Give all list elements a specific class
  for (i in 1:length(image_seq))
    class(image_seq[[i]]) <- "RLumImage.Sequence"

  if (verbose) {
    # in megabyte
    image_seq_size <- round(object.size(image_seq) / 1014^2, 2)
    cat("DONE\n   Created image sequence object which is",
                   image_seq_size, "MB large.\n\n")
  }
  if (print_sequence)
    print_sequence(image_seq, print.friendly = TRUE, verbose = verbose)

  return(image_seq)
}
