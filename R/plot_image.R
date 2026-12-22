#' Plot spatially resolved luminescence images
#'
#' @description
#' Displays a single- or multi-layer SpatRaster (or object coercible to one)
#' as a false-colour image with a custom wavelength-based colour ramp.
#'
#' @param obj
#' An object coercible to a `SpatRaster` (see [as.SpatRaster]) containing the
#' image stack.
#'
#' @param title
#' Plot title(s), forwarded to [terra::plot]. Accepts also vectors, in which
#' case each image in a sequence of image gets a specific title.
#'
#' @param label
#' Text label drawn in the bottom-left corner of the image (e.g. a file name).
#' Works only for single images.
#'
#' @param range
#' Numeric vector of length 2 giving the colour scale limits. If `NA` (default),
#' a range is estimated via [get_signal_range].
#'
#' @param color.scale
#' Option to add a color scale accepting named R colours and hexadecimal colour codes.
#'
#' @param wavelength
#' Wavelength (nm) used to generate the colour ramp via [wavelength_to_rgb].
#'
#' @param legend
#' Whether a colour legend should be drawn (`TRUE` by default). Only applied
#' for single-layer images.
#'
#' @param axes
#' Whether axes should be drawn (`TRUE` by default). Only applied for
#' single-layer images.
#'
#' @param margin
#' Plot margin (all sides except right, if legend is drawn).
#'
#' @param max.layer
#' Maximum number of layers to plot for multi-layer images.
#'
#' @param contains.outlier
#' Whether the estimated range accounts for outliers and out-of-range values
#' should be shown in white (`FALSE` by default).
#'
#' @param rois
#' An optional list of `RLumImage.ROI` objects as returned by [find_grains]
#' and [select_grains], storing the regions of interest to overlay on the
#' image. Only used for single-layer images; ignored (with a warning) for
#' multi-layer stacks.
#'
#' @param roi.lwd
#' Line width to be used for the regions of interest.
#'
#' @param roi.ids
#' Whether the ROI ids should be printed at the centre of each ROI overlay
#' (`FALSE` by default). Only applied together with `rois`.
#'
#' @param roi.cex
#' Scaling factor to control the font size for the ROI ids. Only applied
#' if `roi.ids = TRUE`.
#'
#' @param classes
#' Named character vector (or list) mapping mineral class labels to display
#' colours, e.g. `c(Quartz = "yellow", Other = "magenta")`. Used only together
#' with `rois`. Defaults to the same five preset mineral classes used by
#' [select_grains]. Classes present in `rois` but missing from this vector are
#' drawn in white and trigger a warning.
#'
#'#' @param log.scale
#' Logical. Whether the intensity colour scale should be logarithmic
#' (base 10). If `FALSE` (default), a linear colour scale is used.
#' 
#' @return
#' Returns `NULL` invisibly; the image is plotted as a side effect.
#'
#' @examples
#' file <- system.file("extdata/sandworm_rf_median.tif", package = "RLumImage")
#' plot_image(file)
#' 
#' plot_image(file, log.scale = TRUE, color.scale = c("steelblue","aquamarine3","orange"))
#'
#' @export
plot_image <- function(
    obj,
    title = NA,
    label = NA,
    range = NA,
    color.scale = NA,
    wavelength = NA,
    legend = TRUE, # Valid only for single layer images
    axes = TRUE, # Valid only for single layer images
    margin = 1.13,
    max.layer = 6,
    contains.outlier = FALSE,
    rois = NULL,
    roi.lwd = 1,
    roi.ids = FALSE,
    roi.cex = 1.1,
    classes = NULL,
    log.scale = FALSE,
    label.col="white"
) {
  
  ## ------ Changelog ------
  ## 2026-08-14, DM, Claude Sonnet 5: Added 'rois', 'classes' and 'show.numbers' arguments to draw
  ##   ROI circle overlays (moved over from select_grains()'s renderPlot()).
  ## 2026-09-09, DM: Updated ROI overlay plotting to support new ROI object structure and not-circular ROIs
  ## 2026-12-15, MSG, ChatGPT: Added 'log.scale' argument for logarithmic scale and 'color.scale' functionality
  
  ## ToDos:
  ## - Add 'color.scale'. Consider to remove 'wavelength' and handle color.scale
  ##   like wavelength if an integer value is set
  ## - Add 'layers' argument. Display warning if N_layers exceeds max.layer
  ## - Add zoom and shift arguments. Display zoom and shifting as small text
  ##   at the bottom of the image
  ## - If a list of pictures is provided, display N_max.layer of them but with the same
  ##   scaling and just one range
  ## - Enable label vectors or provide a better error handling
  ## - Define default ROI classes somewhere else and just load it here
  
  # Import image
  img <- as.SpatRaster(obj, warnings = FALSE, verbose = FALSE)
  
  valid.rois <- vapply(rois, inherits, "RLumImage.ROI", FUN.VALUE = logical(1))
  if (!all(valid.rois))
    stop("[plot_image()] 'rois' must be a list of 'RLumImage.ROI' objects")
  
  # If image is a single-image file, display the file name
  if (any(is.na(label))
      && inherits(obj, "character")
      && length(obj) == 1)
    label <- basename(obj)
  
  # If no range is set, calculate one
  auto.range <- any(is.na(range))
  
  if (auto.range)
    range <- get_signal_range(img, contains.outlier = contains.outlier)
  
  # Ensure a valid intensity range for logarithmic scaling
  if (log.scale) {
    
    if (length(range) != 2 || any(!is.finite(range)))
      stop("[plot_image()] Invalid intensity range for logarithmic scaling")
    
    # If the automatically estimated lower limit is non-positive,
    # determine the smallest positive intensity across all layers
    if (auto.range && range[1] <= 0) {
      
      positive_min <- terra::global(
        terra::ifel(img > 0, img, NA),
        fun = "min",
        na.rm = TRUE
      )
      
      positive_min <- unlist(positive_min)
      positive_min <- positive_min[is.finite(positive_min)]
      
      if (length(positive_min) == 0)
        stop("[plot_image()] Image contains no positive intensity values")
      
      range[1] <- min(positive_min)
    }
    
    if (range[1] <= 0 || range[2] <= range[1])
      stop("[plot_image()] Logarithmic scaling requires 0 < range[1] < range[2]")
  }
  
  # Create wavelength-based or user-defined colour ramp
  if (length(color.scale) == 1L && is.na(color.scale)) {
  col_gradient <- sapply(
    seq(0, 1, length.out = 64),
    wavelength_to_rgb,
    wl = wavelength)
  
  if (contains.outlier) col_gradient[64] <- "white"
  
  custom_cols <- grDevices::colorRampPalette(
    col_gradient,
    bias = 1.8)(64)
  
  } else {
    
    if (!is.character(color.scale) ||
        length(color.scale) < 2L || anyNA(color.scale))
      stop("[plot_image()] 'color.scale' must contain at least two valid R colours")
    
    tryCatch(
      grDevices::col2rgb(color.scale),
      error = function(e)
        stop("[plot_image()] Invalid colour in 'color.scale': ",
             conditionMessage(e), call. = FALSE)
    )
    
    # Interpolate custom colours evenly across the intensity scale
    custom_cols <- grDevices::colorRampPalette(color.scale)(64)
    
    if (contains.outlier) custom_cols[64] <- "white"
  }
  
  # Clamp the raster (cutting values outside the contrast range)
  # BUT WHY? The range value can be assigned directly. However, then all values
  # outside the range get the same background color, no matter if they are above
  # or below the scaling limits
  img <- terra::clamp(img,
                      lower = range[1],
                      upper = range[2],
                      values = TRUE)
  
  # Use the user arguments only in case of a single layer image
  # Otherwise,
  img_axes <- img_legend <- FALSE
  if (terra::nlyr(img) == 1) {
    img_axes <- axes
    img_legend <- legend}
  
  # Set plotting margins
  margin_right <- margin
  if (img_legend) margin_right <- 4 + margin
  
  # Transform intensities and plotting range if requested
  plot_range <- range
  legend_args <- list()
  
  if (log.scale) {
    
    img <- log10(img)
    plot_range <- log10(range)
    
    # Generate legend ticks at integer powers of 10
    ticks <- seq(
      floor(plot_range[1]),
      ceiling(plot_range[2]),
      by = 1
    )
    
    # Retain only ticks within the plotting range
    ticks <- ticks[
      ticks >= plot_range[1] &
        ticks <= plot_range[2]
    ]
    
    # Avoid too many legend ticks
    if (length(ticks) > 8)
      ticks <- ticks[seq(1, length(ticks), length.out = 8) |> round()]
    
    # For narrow intensity ranges, use alternative tick positions
    if (length(ticks) < 2)
      ticks <- seq(plot_range[1], plot_range[2], length.out = 5)
    
    # Display legend labels in original intensity units
    legend_args <- list(
      at = ticks,
      labels = format(
        signif(10^ticks, 4),
        scientific = FALSE,
        trim = TRUE
      )
    )
  }
  
  # Plot with stretch
  terra::plot(
    img,
    stretch = "lin",
    col = custom_cols,
    legend = img_legend,
    background = custom_cols[1], # Ensure the background is black
    axes = img_axes,
    range = plot_range,
    main = title,
    maxnl = max.layer,
    mar=c(margin, margin, margin, margin_right),
    plg = legend_args,
    fill_range = TRUE
  )
  
  # If input object was a file path, display the file name
  if (!any(is.null(label)) && !any(is.na(label))) {
    
    # Get the extent to position the text
    e <- terra::ext(img)
    x_pos <- e$xmin + (e$xmax - e$xmin) * 0.05   # 5% from left
    y_pos <- e$ymin + (e$ymax - e$ymin) * 0.05   # 5% from bottom
    
    terra::text(
      x = x_pos, y = y_pos,
      labels = label,
      col = label.col, cex = 0.8, font = 2,   # font=2 is bold
      adj = c(0, 0))                        # left-bottom aligned
  }
  
  # Leave here if no ROIs are given
  if (length(rois) < 1) return(invisible(NULL))
  
  if (terra::nlyr(img) != 1) {
    warning("'rois' overlay is only supported for single-layer images; ",
            "ignoring 'rois'.")
    return(invisible(NULL))
  }
  
  # ── ROI overlay ──────────────────────────────────────────────────────────
  
  # Default mineral classes and their display colours, matching
  # select_grains()'s defaults
  if (is.null(classes)) {
    classes <- .default_mineral_classes()
  }
  classes <- as.list(classes)
  
  # check that all classes cover the classes used in rois
  missing <- setdiff(unlist(sapply(rois, function(x) x$class)), names(classes))
  if (length(missing) > 0) {
    warning("[plot_image()] Some mineral classes (", toString(sQuote(missing)),
            ") are missing from 'classes' and will be drawn in white")
  }
  
  # Pixel size in spatial units, needed to scale pixel-radius circles
  # to the coordinate system
  xres <- terra::xres(img)
  yres <- terra::yres(img)
  
  i <- 0
  for (roi in rois) {
    i <- i + 1
    
    # Set ROI colour, falling back to white for unknown classes
    clr <- classes[[roi$class %||% ""]] %||% "white"
    
    # Decide the drawing function based on the ROI shape
    if(roi$shape == "circle"){
      
      x <- roi$overlay$x
      y <- roi$overlay$y
      r <- roi$overlay$r
      
      # Ensure the necessary data is stored in the ROI object
      if (is.null(x) || is.null(y) || is.null(r)) {
        warning("[plot_image()] ROI overlay data missing. ROI was not drawn.")
        next # Jump to next ROI
      }
      
      # Number of polygons to the draw circle
      polygon_n <- min(4 + r^2, 300)
      polygon_t <- seq(0, 2 * pi, length.out = polygon_n)
      
      # Convert pixel radius to spatial units separately for x and y,
      # because the pixel aspect ratio may differ from 1:1
      r_x <- r * xres
      r_y <- r * yres
      
      # Draw the ROI boundary as a (possibly elliptical) circle
      # (base graphics, not terra::lines/terra::text, since we're
      # drawing on top of the already-rendered terra::plot device)
      graphics::lines(x + r_x * cos(polygon_t),
                      y + r_y * sin(polygon_t),
                      col = clr,
                      lwd = roi.lwd)
      
      # Optionally print the ROI ID number at the circle centre
      if (roi.ids)
        graphics::text(x, y, labels = as.character(i),
                       col = clr, cex = roi.cex, font = 2)
      
    } else if (roi$shape == "rectangle") {
      
      dx_px <- roi$overlay$dx
      dy_px <- roi$overlay$dy
      
      if (is.null(dx_px) || is.null(dy_px)) {
        warning("[plot_image()] Rectangle ROI dimensions missing. ROI was not drawn.")
        next
      }
      
      x_min <- terra::xFromCol(img, roi$col_min)
      y_min <- terra::yFromRow(img, roi$row_min)
      x_max <- terra::xFromCol(img, roi$col_min + dx_px)
      y_max <- terra::yFromRow(img, roi$row_min + dy_px)
      
      graphics::lines(c(x_min, x_max, x_max, x_min, x_min),
                      c(y_min, y_min, y_max, y_max, y_min),
                      col = clr, lwd = roi.lwd)
      
      if (roi.ids) {
        graphics::text((x_min + x_max) / 2, (y_min + y_max) / 2,
                       labels = as.character(i),
                       col = clr, cex = roi.cex, font = 2)
      }
    }
  }
}
