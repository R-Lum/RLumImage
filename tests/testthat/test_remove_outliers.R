file <- system.file("extdata/cw_osl_test_data/2026-10-27_MiniOSL-SAR-FB2A-pos68_2.tif",
                    package = "RLumImage")

test_that("input validation", {
  testthat::skip_on_cran()

  SW({
  expect_error(remove_outliers(iris),
               "Image argument invalid")
  expect_error(remove_outliers(sandworm.file, n.sigma = "error"),
               "'n.sigma' must be a single positive numeric")
  expect_error(remove_outliers(sandworm.file, n.sigma = -0.1),
               "'n.sigma' must be a single positive numeric")
  expect_error(remove_outliers(sandworm.file, n.sigma = 1:3),
               "'n.sigma' must be a single positive numeric")
  expect_error(remove_outliers(sandworm.file, window.smooth = "error"),
               "'window.smooth' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.smooth = -1),
               "'window.smooth' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.smooth = 3.5),
               "'window.smooth' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.smooth = 4),
               "'window.smooth' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.smooth = 1:3),
               "'window.smooth' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.mad = "error"),
               "'window.mad' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.mad = -1),
               "'window.mad' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.mad = 3.5),
               "'window.mad' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.mad = 4),
               "'window.mad' must be a single positive odd integer")
  expect_error(remove_outliers(sandworm.file, window.mad = 1:3),
               "'window.mad' must be a single positive odd integer")
  })
})

test_that("check functionality", {
  testthat::skip_on_cran()

  SW({
  res <- remove_outliers(file, n.sigma = 20, window.mad = 5)
  })
  expect_s4_class(res, "SpatRaster")
})

test_that("snapshot tests", {
  testthat::skip_on_cran()

  SW({
  expect_snapshot(remove_outliers(file, n.sigma = 20, window.mad = 5,
                                  plot = FALSE))
  })
})

test_that("graphical snapshot tests", {
  testthat::skip_on_cran()
  testthat::skip_if_not_installed("vdiffr")

  set.seed(1)
  SW({
  vdiffr::expect_doppelganger("default",
                              remove_outliers(file, plot = TRUE))
  })
})
