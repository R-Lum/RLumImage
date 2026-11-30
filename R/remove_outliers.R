#' Remove local signal peaks (outlier) caused by cosmic rays or bremsstrahlung from images
#' 
#' @description
#' The algorithm calculates a map of local signal noise estimates. Signal deviations 
#' of single pixels which exceed 'n.sigma' times the estimated local noise, get 
#' replaced by a local median value. The algorithm is inspired by the L.A. Cosmic algorithm 
#' described in *van Dokkum (2001)* yet more simple (no Laplacian transformation) but
#' also less robust against misinterpreting very bright local signal for outliers.
#' Algorithm (applied to each layer of the input stack independently):
#'   1. Reference image: median filter (win x win) of the current image.
#'   2. Residual = image - reference.
#'   3. Noise sigma, determined once per layer (first iteration) and reused:
#'        - sigma_global = NA: local sigma = 1.4826 * MAD of the residual in an
#'          11 x 11 window (follows signal-dependent photon noise), bounded below
#'          by half the layer-wide MAD sigma. A rough layer-wide noise estimate is
#'          printed to the console (not used).
#'        - sigma_global given: constant sigma, MAD filter is skipped (faster,
#'          reproducible across datasets, but does not follow the signal level
#'          and may flag bright, real sources as outliers).
#'   4. Pixels with residual > nsigma * sigma are flagged as outliers.
#'      Flagged pixels are replaced by the median reference value.
#'   5. Steps 1-4 are repeated up to three times, so that outliers next to other outliers
#'      are also found.
#'      
#' *Note*: For low resolution images, the algorithm might take bright local luminescence
#' signals for outliers and removes them. In such cases, reduce 'window.mad' and
#' enlarge 'n.sigma'.
#' 
#'
#' @param obj 
#' @param n.sigma 
#' @param sigma.global 
#' @param window.smooth 
#' @param window.mad 
#' 
#' @param pixel.bleeding
#' Assume that overexposed pixels 'bleed' into adjacent pixels. Thus, also these adjacent 
#' pixel values are replaced with local median values. Only recommended for high-resolution
#' images (`FALSE` by default). It is ignored if `pixel.bleeding = FALSE`.
#' 
#' @param plot.process
#' Whether to plot images which display intermediate steps in the outlier correction
#' process (`FALSE` by default). It is ignored if `plot = FALSE`.
#' 
#' @param plot.result
#' Whether to plot the filtered image (or first image in a stack) with [plot_image] (`FALSE` by default).
#'
#' @param verbose
#' Whether progress messages should be printed to the terminal.
#' 
#' @references 
#' van Dokkum, P. G. (2001): Cosmic-Ray Rejection by Laplacian Edge Detection. 
#' Publications of the Astronomical Society of the Pacific, 113, 1420–1427. 
#' DOI: 10.1086/323894.
#'
#' @return
#' An image stack.
#'
#' @examples
#' # TODO
#'
#' @export
remove_outliers <- function(
    obj,
    n.sigma = 10, # clipping threshold in units of local noise standard deviation (sigma)
    sigma.global = NA, # known noise in counts/pixel; NA = estimate locally (MAD filter)
    window.smooth = 5, # median filter window size (odd); should exceed CR track width
    window.mad = 9, # Median Absolute Deviation (MAD) windows size for estimating local noise sigma
    pixel.bleeding = FALSE,
    plot = FALSE,
    verbose = TRUE
){
 
  ## Changelog
  ## 2026-11-05, DM, Claude Sonnet 5.5: Original version
  ## 2026-11-27, DM: Migrated to RLumImage; added plots and small code improvements
  ## 
  ## ToDo
  ## - Improve performance! Potential approaches:
  ##    o replace costly terra::focal() calls
  ##    o Reuse sigma map and/or median map for next image but test 
  ##      old maps for validity (maybe via a sign-test?)
  ##    o Maybe remove the 3-times iteration
  ## - Add a 'quick-and-dirty' mode where a global sigma map is used and 
  ##   with only one median image iteration
  ## - Add a progress bar to show that big data sets can take a while
  
  imgs <- as.SpatRaster(obj, verbose = verbose)
  
  nlyrs <- terra::nlyr(imgs)
  npixels <- terra::ncell(imgs)
  warn_txt <- ""
  if (nlyrs * npixels > 1e+07) 
    warn_txt <- "(might take a while)"
  
  if (verbose) cat("Remove outliers in", nlyrs, "images", paste0( warn_txt, "..."))

  # For statistics only
  average_sigma <- c()
  average_outliers <- c()
  
  # For plotting
  plot_img_raw <- NULL
  plot_img_med <- NULL
  plot_sigma_map <- NULL
  plot_img_corrected <- NULL
  plot_n_outliers <- 0
  
  # Process each layer independently
  for (i in 1:nlyrs) {  # -----------------------------
    
    img <- imgs[[i]] # current work image
    n_outliers <- 0 
    
    # Repeat search for outliers to detect outliers nearby outliers better. 
    # However, the most computing heavy operation (sigma map calculation) is
    # done only once per image
    for (j in 1:3) {
      
      # Smooth image by a running median in a w x w window
      med <- terra::focal(img,
                          w = window.smooth, 
                          fun = "median",
                          na.rm = TRUE, expand = TRUE)
      
      # Calc residual image
      resid <- img - med
      
      # The map of Local noise level is determined once per layer and then reused
      # as this the most computing heavy step and it should no change that 
      # much if only a few pixels are removed
      if (j == 1) {
        if (is.na(sigma.global)) {
          
          # Median Absolute Deviation = MAD
          # Local robust noise estimate: 1.4826 * MAD ~ sigma for Gaussian noise.
          # Local, because photon noise grows with the signal; a single global
          # sigma would flag bright grains as outliers.
          absres    <- abs(resid)
          sigma_map <- 1.4826 * terra::focal(absres, 
                                             w = window.mad, 
                                             fun = "median",
                                             na.rm = TRUE, expand = TRUE)
          
          # Use the average noise as lower boundary to prevent misinterpreting
          # too low 'n.sigma' values as sufficient just because some flat border
          # areas were successfully cleaned
          sigma_med <- median(terra::values(absres), na.rm = TRUE)
          sigma_map <- max(sigma_map, sigma_med)
          
          # Remember sigma statistics and first map for later plotting
          average_sigma <- c(average_sigma, 1.4826 * sigma_med)
          if (plot && i == 1) plot_sigma_map <- sigma_map
          
        } else {
          
          # known noise: skip the expensive MAD filter
          sigma_map <- sigma.global           
        }
      }
      
      # Now use the noise map to detect the outliers
      new_outliers <- resid > n.sigma * sigma_map
      n_new  <- terra::global(new_outliers, "sum", na.rm = TRUE)[[1]]
      if (n_new == 0) break
      
      n_outliers <- n_outliers + n_new
      
      # Grow the detection (outlier edges "bleed") and replace flagged pixels.
      # Pixels corrected in earlier iterations are kept (optional)
      if (pixel.bleeding) {
        new_outliers <- 0 < terra::focal(new_outliers, 
                                         w = 3, # 3x3 window
                                         fun = "max", 
                                         na.rm = TRUE,
                                         expand = TRUE)
      }
      
      # Replace marked outlier pixels by local median
      img <- terra::ifel(new_outliers, med, img)
      
    }
    
    average_outliers <- c(average_outliers, n_outliers)

    # Keep some work images for plotting later
    if (plot && i == 1) {
      plot_img_raw <- imgs[[i]]
      plot_img_med <- med
      plot_img_corrected <- img
      plot_n_outliers <- n_outliers
    }
    
    # Return corrected image to the stack
    imgs[[i]] <- img
    
  } # ------ end loop --------
  
    
  if (verbose) {
    cat("DONE\n")
    cat("Average signal noise:", round(mean(average_sigma), 1), "±", round(sd(average_sigma), 1), "cts/px\n")
    
    avg_out <- mean(average_outliers)
    sd_out <- sd(average_outliers)
    cat("Average outlier number:", round(avg_out, 0), "±", round(sd_out, 1), "px/img",
        paste0("(", round(100*avg_out / npixels, 2), " ± ",  round(100*sd_out / npixels, 2), " %)"),
        "\n")
  }
  
  # ---------- PLOTTING -----------------
  if (plot) {
    
    # Use same signal range for all images despite sigma map
    signal_range <- get_signal_range(plot_img_raw, 
                                     contains.outlier = TRUE,
                                     verbose = FALSE)
    # Raw image
    plot_image(plot_img_raw, 
               range = signal_range, 
               contains.outlier = TRUE,
               title = "Input image",
               label = paste("Image 1 of", nlyrs))
    
    plot_image(plot_img_med, 
               range = signal_range, 
               contains.outlier = TRUE,
               title = "Median map",
               label = paste("window.smooth =", window.smooth))
    
    if (is.na(sigma.global)) 
      plot_image(plot_sigma_map, 
                 contains.outlier = FALSE,
                 title = "Noise map",
                 label = paste("window.mad =", window.mad))


    # We could just plot the 'new_outliers' map but that might miss artefacts
    # caused by the non-MAD code. Thus, we calc a fresh difference map
    label_txt <- paste("n.sigma =", n.sigma)
    if(!is.na(sigma.global)) 
      label_txt <- paste(label_txt, "| sigma.global =", sigma.global)
    if(pixel.bleeding) 
      label_txt <- paste(label_txt, "| pixel.bleeding = TRUE")
    plot_image_difference(plot_img_raw,
                          plot_img_corrected,
                          range = c(0, signal_range[2] - signal_range[1]),
                          cor.label = FALSE,
                          contains.outlier = TRUE,
                          title = paste0("Signal outliers (n = ", plot_n_outliers, ")") ,
                          label = label_txt)
    
    
    # Output image
    plot_image(plot_img_corrected, 
               range = signal_range, 
               contains.outlier = TRUE,
               title = "Corrected image",
               label = paste("Image 1 of", nlyrs,
                             paste0("(", plot_n_outliers, " outlier pixels removed)")))
  }

  return(imgs) 
}