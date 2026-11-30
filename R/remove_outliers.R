#' Remove local signal peaks (cosmic-ray hits) from images
#'
#' @description
#' Detects single-pixel signal peaks caused by cosmic rays or bremsstrahlung
#' and replaces them by a local median value. The detection threshold is based
#' on a map of the *local* noise level, so the method adapts to
#' signal-dependent photon noise. The algorithm is inspired by the L.A. Cosmic
#' algorithm of *van Dokkum (2001)*, but simpler (no Laplacian edge detection
#' for example) and therefore less robust against mistaking very bright local 
#' signals for outliers.
#'
#' @details
#' Each layer of the input stack is processed independently:
#' 1. Reference image: running median filter (`window.smooth` x `window.smooth`)
#'    of the current image.
#' 2. Residual = image - reference.
#' 3. Local noise standard deviation (*sigma*) based on the Median Absolute 
#'    Deviation (MAD) in a `window.mad` x `window.mad` window 
#'    (for Gaussian noise, `1.4826 * MAD` approximates the standard deviation).
#'    Bounded below by the layer-wide median absolute deviation.
#' 4. Pixels with residual > `n.sigma` * *sigma* are flagged as outliers and
#'    replaced by the median reference value. Only positive deviations are
#'    flagged.
#' 5. Steps 1-4 are repeated up to three times, so that outliers next to other
#'    outliers are also detected. However, the MAD map is re-used in all
#'    iterations to save computing time-
#'
#' *Note*: For low-resolution images, bright local luminescence signals may be
#' mistaken for outliers. In such cases, increase `n.sigma` as first choice.
#' Reduce `window.mad` as second choice. 
#' 
#' Do not apply this function on already smoothed images at this would 
#' underestimate local signal noise and thus increase the likelihood of 
#'
#' @param obj
#' An object coercible to a `SpatRaster` (see [as.SpatRaster]) containing the
#' image stack.
#'
#' @param n.sigma
#' Single positive number: clipping threshold in units of the local noise
#' standard deviation (sigma).
#'
#' @param window.smooth
#' Single positive odd integer: window size in pixels of the median filter;
#' should exceed the width of cosmic-ray tracks.
#'
#' @param window.mad
#' Single positive odd integer: window size in pixels for estimating the local
#' noise sigma via MAD.
#'
#' @param plot
#' Whether to plot the input image, median map, noise map, detected outliers
#' and corrected image of the first layer (`FALSE` by default).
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
#' A `terra::SpatRaster` with the same dimensions, number of layers and
#' extent as the input.
#'
#' @examples
#' file <- system.file("extdata/cw_osl_test_data/2026-10-27_MiniOSL-SAR-FB2A-pos68_2.tif", package = "RLumImage")
#' cleaned <- remove_outliers(file, n.sigma = 20, window.mad = 5, plot = TRUE)
#'
#' @export
remove_outliers <- function(
    obj,
    n.sigma = 10,
    window.smooth = 5,
    window.mad = 7,
    plot = FALSE,
    verbose = TRUE
){

  
  ## Changelog
  ## 2026-11-05, DM, Claude Sonnet 5.5: Original version
  ## 2026-11-27, DM: Migrated to RLumImage; added plots and small code improvements
  ## 2026-11-30, DM: Removed 'sigma.global' and 'pixel.bleeding' options as these might cause more problems than help
  ## 
  ## ToDo
  ## - Add an option to remove signal streaks caused by pixel well overflow
  ## - Improve performance! Potential approaches:
  ##    o replace costly terra::focal() calls
  ##    o Reuse sigma map and/or median map for next image but test 
  ##      old maps for validity (maybe via a sign-test?)
  ##    o Maybe remove the 3-times iteration
  ##    o Circumvent nasty sigma_med calculation via stats::median(terra::values(...))
  ## - Add a 'quick-and-dirty' mode where a global sigma map is used and 
  ##   with only one median image iteration
  ## - Add a progress bar to show that big data sets can take a while
  
  # Input checks
  if (length(n.sigma) != 1 || !is.numeric(n.sigma) ||  n.sigma <= 0 )
    stop("[remove_outliers()]: 'n.sigma' must be a single positive numeric.")
  if (length(window.smooth) != 1 || !is.numeric(window.smooth) ||
      window.smooth < 1 || window.smooth != round(window.smooth) || window.smooth %% 2 == 0)
    stop("[remove_outliers()]: 'window.smooth' must be a single positive odd integer (in pixels).")
  if (length(window.mad) != 1 || !is.numeric(window.mad) ||
      window.mad < 1 || window.mad != round(window.mad) || window.mad %% 2 == 0)
    stop("[remove_outliers()]: 'window.mad' must be a single positive odd integer (in pixels).")
  
  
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
        sigma_med <- stats::median(terra::values(absres), na.rm = TRUE)
        sigma_map <- terra::ifel(sigma_map < sigma_med, sigma_med, sigma_map)
        
        # Remember sigma statistics and first map for later plotting
        average_sigma <- c(average_sigma, 1.4826 * sigma_med)
        if (plot && i == 1) plot_sigma_map <- sigma_map
      }
      
      # Now use the noise map to detect the outliers
      new_outliers <- resid > n.sigma * sigma_map
      n_new  <- terra::global(new_outliers, "sum", na.rm = TRUE)[[1]]
      if (n_new == 0) break
      
      n_outliers <- n_outliers + n_new
      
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
    cat("Average signal noise:", round(mean(average_sigma), 1), "+-", 
        round(stats::sd(average_sigma), 1), "cts/px\n")
    
    avg_out <- mean(average_outliers)
    sd_out <- stats::sd(average_outliers)
    cat("Average outlier number:", round(avg_out, 0), "+-", round(sd_out, 1), "px/img",
        paste0("(", round(100*avg_out / npixels, 2), " +- ",  round(100*sd_out / npixels, 2), " %)"),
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
    
    plot_image(plot_sigma_map, 
               contains.outlier = FALSE,
               title = "Noise map",
               label = paste("window.mad =", window.mad))

    # We could just plot the 'new_outliers' map but that might miss artefacts
    # caused by the non-MAD code. Thus, we calc a fresh difference map
    plot_image_difference(plot_img_raw,
                          plot_img_corrected,
                          range = c(0, signal_range[2] - signal_range[1]),
                          cor.label = FALSE,
                          contains.outlier = TRUE,
                          title = "Signal outliers",
                          label = paste0("n.sigma = ", n.sigma, " (n = ", plot_n_outliers, ")"))
    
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